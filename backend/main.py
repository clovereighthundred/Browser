from threading import Lock
from typing import Annotated, Literal
from uuid import UUID, uuid4

from fastapi import FastAPI, HTTPException
from pydantic import AnyHttpUrl, BaseModel, Field

from .history import VisitRequest, router as history_router, save_visit


class NavigateRequest(BaseModel):
    url: AnyHttpUrl


class TabLifecycleCommand(BaseModel):
    action: Literal["open_tab", "close_tab"]
    tab_id: str = Field(serialization_alias="tabId")


class TabCommand(BaseModel):
    navigation_id: UUID = Field(serialization_alias="navigationId")
    tab_id: str = Field(serialization_alias="tabId")


class NavigateCommand(TabCommand):
    action: Literal["navigate"] = "navigate"
    url: AnyHttpUrl


TabNavigationAction = Literal["back", "forward", "reload"]


class TabNavigationCommand(TabCommand):
    action: TabNavigationAction


NavigationCommand = Annotated[
    NavigateCommand | TabNavigationCommand,
    Field(discriminator="action"),
]


class NavigationFinished(BaseModel):
    event: Literal["navigation.finished"]
    url: AnyHttpUrl
    title: str | None = None


class NavigationFailed(BaseModel):
    event: Literal["navigation.failed"]
    error: str = Field(min_length=1)


NavigationResult = Annotated[
    NavigationFinished | NavigationFailed,
    Field(discriminator="event"),
]


class Navigation(BaseModel):
    command: NavigationCommand
    result: NavigationResult | None = None


app = FastAPI(title="Browser API")
app.include_router(history_router)
navigations: dict[UUID, Navigation] = {}
navigation_results_lock = Lock()


def save_navigation(command: NavigationCommand) -> None:
    navigations[command.navigation_id] = Navigation(command=command)


def start_tab_navigation(tab_id: str, action: TabNavigationAction) -> TabNavigationCommand:
    command = TabNavigationCommand(
        navigation_id=uuid4(),
        tab_id=tab_id,
        action=action,
    )
    save_navigation(command)
    return command


@app.post("/tabs", status_code=202)
async def open_tab() -> TabLifecycleCommand:
    return TabLifecycleCommand(tab_id=str(uuid4()), action="open_tab")


@app.delete("/tabs/{tab_id}", status_code=202)
async def close_tab(tab_id: str) -> TabLifecycleCommand:
    return TabLifecycleCommand(tab_id=tab_id, action="close_tab")


@app.post("/tabs/{tab_id}/navigate", status_code=202)
async def navigate(tab_id: str, request: NavigateRequest) -> NavigateCommand:
    command = NavigateCommand(
        navigation_id=uuid4(),
        tab_id=tab_id,
        url=request.url,
    )
    save_navigation(command)
    return command


@app.post("/tabs/{tab_id}/back", status_code=202)
async def go_back(tab_id: str) -> TabNavigationCommand:
    return start_tab_navigation(tab_id, "back")


@app.post("/tabs/{tab_id}/forward", status_code=202)
async def go_forward(tab_id: str) -> TabNavigationCommand:
    return start_tab_navigation(tab_id, "forward")


@app.post("/tabs/{tab_id}/reload", status_code=202)
async def reload_page(tab_id: str) -> TabNavigationCommand:
    return start_tab_navigation(tab_id, "reload")


def find_navigation(navigation_id: UUID) -> Navigation:
    navigation = navigations.get(navigation_id)
    if navigation is None:
        raise HTTPException(status_code=404, detail="Navigation not found")
    return navigation


@app.get("/navigations/{navigation_id}")
async def get_navigation(navigation_id: UUID) -> Navigation:
    return find_navigation(navigation_id)


@app.put("/navigations/{navigation_id}/result")
def record_result(navigation_id: UUID, result: NavigationResult) -> Navigation:
    with navigation_results_lock:
        navigation = find_navigation(navigation_id)
        if navigation.result is not None:
            if navigation.result != result:
                raise HTTPException(status_code=409, detail="Navigation already has a result")
            return navigation

        if isinstance(result, NavigationFinished) and navigation.command.action != "reload":
            save_visit(navigation_id, VisitRequest(url=result.url, title=result.title))

        navigation.result = result
        return navigation

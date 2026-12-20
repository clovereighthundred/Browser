import os
import sqlite3
from contextlib import closing, contextmanager
from datetime import datetime, timezone
from pathlib import Path
from typing import Annotated, Iterator
from uuid import UUID

from fastapi import APIRouter, HTTPException, Query, Response
from pydantic import AnyHttpUrl, BaseModel, Field


class VisitRequest(BaseModel):
    url: AnyHttpUrl
    title: str | None = None


class HistoryVisit(VisitRequest):
    visit_id: UUID = Field(serialization_alias="visitId")
    visited_at: datetime = Field(serialization_alias="visitedAt")


router = APIRouter(prefix="/history", tags=["History"])
default_database = Path(__file__).parent / "data" / "history.sqlite3"


@contextmanager
def history_connection() -> Iterator[sqlite3.Connection]:
    path = Path(os.environ.get("BROWSER_HISTORY_DB", str(default_database))).expanduser()
    path.parent.mkdir(parents=True, exist_ok=True)
    with closing(sqlite3.connect(path)) as connection, connection:
        connection.row_factory = sqlite3.Row
        connection.execute(
            """
            CREATE TABLE IF NOT EXISTS visits (
                visit_id TEXT PRIMARY KEY,
                url TEXT NOT NULL,
                title TEXT,
                visited_at TEXT NOT NULL
            )
            """
        )
        connection.execute(
            "CREATE INDEX IF NOT EXISTS visits_by_date ON visits (visited_at DESC, visit_id DESC)"
        )
        yield connection


def save_visit(visit_id: UUID, request: VisitRequest) -> tuple[HistoryVisit, bool]:
    with history_connection() as connection:
        inserted = connection.execute(
            """
            INSERT INTO visits (visit_id, url, title, visited_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT (visit_id) DO NOTHING
            """,
            (str(visit_id), str(request.url), request.title, datetime.now(timezone.utc).isoformat()),
        ).rowcount == 1
        row = connection.execute(
            "SELECT visit_id, url, title, visited_at FROM visits WHERE visit_id = ?",
            (str(visit_id),),
        ).fetchone()
        visit = HistoryVisit.model_validate(dict(row))
        if (visit.url, visit.title) != (request.url, request.title):
            raise HTTPException(status_code=409, detail="Visit ID already belongs to another visit")
        return visit, inserted


@router.get("")
def list_history(
    limit: Annotated[int, Query(ge=1, le=200)] = 50,
    offset: Annotated[int, Query(ge=0, le=2**63 - 1)] = 0,
) -> list[HistoryVisit]:
    with history_connection() as connection:
        rows = connection.execute(
            """
            SELECT visit_id, url, title, visited_at
            FROM visits
            ORDER BY visited_at DESC, visit_id DESC
            LIMIT ? OFFSET ?
            """,
            (limit, offset),
        ).fetchall()
    return [HistoryVisit.model_validate(dict(row)) for row in rows]


@router.put("/{visit_id}", responses={201: {"model": HistoryVisit}})
def record_visit(visit_id: UUID, request: VisitRequest, response: Response) -> HistoryVisit:
    visit, inserted = save_visit(visit_id, request)
    if inserted:
        response.status_code = 201
    return visit

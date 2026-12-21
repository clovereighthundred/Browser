"""Run the bundled FastAPI service for the lifetime of its Browser process."""

import asyncio
import os
import secrets
import socket
import sys
from threading import Event, Thread

import uvicorn
from fastapi import Request
from fastapi.responses import Response

from backend.history import history_connection
from backend.main import app


async def serve(token: str, listener: socket.socket) -> None:
    @app.middleware("http")
    async def require_app_credential(request: Request, call_next):
        supplied = request.headers.get("authorization", "").encode("utf-8")
        if not secrets.compare_digest(supplied, f"Bearer {token}".encode("ascii")):
            return Response(status_code=401)
        return await call_next(request)

    server = uvicorn.Server(uvicorn.Config(
        app, loop="asyncio", http="h11", ws="none", lifespan="on",
        access_log=False, use_colors=False, timeout_graceful_shutdown=3,
    ))
    loop = asyncio.get_running_loop()
    stopped = Event()

    def watch_parent() -> None:
        sys.stdin.buffer.read(1)
        if not stopped.is_set():
            try:
                loop.call_soon_threadsafe(setattr, server, "should_exit", True)
            except RuntimeError:
                return
            if not stopped.wait(timeout=5):
                os._exit(1)

    Thread(target=watch_parent, daemon=True).start()
    try:
        task = asyncio.create_task(server.serve(sockets=[listener]))
        while not server.started and not task.done():
            await asyncio.sleep(0.01)
        if server.started and not server.should_exit:
            print(listener.getsockname()[1], flush=True)
        await task
    finally:
        stopped.set()


def main() -> None:
    token = sys.stdin.buffer.readline(129).strip().decode("ascii")
    if not token or not os.environ.get("BROWSER_HISTORY_DB"):
        raise RuntimeError("Browser must supply the credential and history location")

    # Initialize the durable database before advertising readiness to Browser.
    with history_connection():
        pass

    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as listener:
        listener.bind(("127.0.0.1", 0))
        asyncio.run(serve(token, listener))


if __name__ == "__main__":
    main()

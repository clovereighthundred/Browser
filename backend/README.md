# Browser backend

FastAPI issues navigation commands to the Swift app. The Swift bridge loads the URL in the tab’s `WKWebView` and reports the result to FastAPI.

## Run locally

Run these commands from the repository root. The backend was verified with Python 3.13.

```sh
python3.13 -m venv .venv
source .venv/bin/activate
python -m pip install -r backend/requirements.txt
python -m uvicorn backend.main:app --reload
```

Open [the API docs](http://127.0.0.1:8000/docs) to try the routes.

See the [frontend endpoint note](../frontend%20endpoints%20note.txt) for request and response examples. Update it in the same change whenever you add or change an endpoint.

## Open a page

Call `POST /tabs/tab-1/navigate` with this JSON body.

```json
{"url": "https://example.com/"}
```

FastAPI returns `202 Accepted` and a command. The `navigationId` is generated for each navigation.

```json
{
  "action": "navigate",
  "navigationId": "bca57626-0ff1-4f7f-8e9b-68e720b2b484",
  "tabId": "tab-1",
  "url": "https://example.com/"
}
```

Swift uses `tabId` to find the web view and passes the URL to `load(_:)`. Keep the `navigationId` associated with the `WKNavigation` returned by WebKit. When WebKit finishes, send `PUT /navigations/{navigationId}/result` with the final URL and optional title.

```json
{
  "event": "navigation.finished",
  "url": "https://example.com/",
  "title": "Example Domain"
}
```

If Swift can’t start the load or WebKit reports a failure, send this result to the same endpoint.

```json
{"event": "navigation.failed", "error": "The page could not be loaded."}
```

`GET /navigations/{navigationId}` returns the original `command` and its `result`. The result is `null` while Swift is working. Retrying the same result is safe. A different result for a completed navigation returns `409 Conflict`.

The Back, Forward, and Reload routes use the same result flow. Their commands specify an action and tab ID. Swift gets the destination from the tab's `WKWebView`.

Navigation state is stored in memory for local development and clears when FastAPI restarts.

## Tabs and browsing history

`POST /tabs` and `DELETE /tabs/{tab_id}` return commands for Swift to open or close a tab. Successful Navigate, Back, and Forward results add visits to `GET /history`. Swift can report visits that started inside a page with `PUT /history/{visit_id}`.

History is stored in `backend/data/history.sqlite3` and survives restarts. Set `BROWSER_HISTORY_DB` to use a different SQLite file.

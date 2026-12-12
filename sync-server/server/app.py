import hashlib
import hmac
import mimetypes
import re
import time
from datetime import datetime, timezone
from pathlib import Path

from fastapi import APIRouter, Depends, FastAPI, HTTPException, Request, Response
from fastapi.responses import FileResponse, JSONResponse, StreamingResponse
from fastapi.staticfiles import StaticFiles
from starlette.datastructures import UploadFile

from . import models, notes, push
from .events import Events
from .store import Store
from .upload_limit import UploadLimit

WEB = Path(__file__).resolve().parents[1] / "web"
PREFIX = "/api/v1"
MONTH = 30 * 86400
mimetypes.add_type("application/manifest+json", ".webmanifest")


class Runtime:
    def __init__(self, config):
        self.config = config
        self.store = Store(config.data)
        self.events = Events()
        self.push = push.Push(self.store, config.vapid, self.events.publish)


def create_app(kind, runtime):
    app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
    app.add_middleware(UploadLimit)
    cfg, store, events = runtime.config, runtime.store, runtime.events
    cookie = "tinycast_" + kind
    def session(expires):
        signature = hmac.digest(cfg.token.encode(), f"{kind}/{expires}".encode(), hashlib.sha256).hex()
        return f"{expires}.{signature}"

    def authenticate(request: Request):
        header = request.headers.get("authorization")
        token = None
        if header:
            scheme, _, token = header.partition(" ")
            if scheme.lower() != "bearer":
                token = ""
        elif request.method == "GET" and (request.url.path == PREFIX + "/events" or
                re.fullmatch(r"/api/v1/notes/assets/[^/]+", request.url.path)):
            token = request.query_params.get("token")
        if token is not None:
            if hmac.compare_digest(token.encode(), cfg.token.encode()):
                return
        else:
            value = request.cookies.get(cookie, "")
            expires = value.split(".", 1)[0]
            if (expires.isascii() and expires.isdigit() and len(expires) <= 12 and int(expires) > time.time()
                    and hmac.compare_digest(value.encode(), session(expires).encode())):
                origin = request.headers.get("origin")
                if request.method not in ("GET", "HEAD") and origin and origin != str(request.base_url).rstrip("/"):
                    raise HTTPException(403, "origin mismatch")
                return
        raise HTTPException(401, "invalid sync token", headers={"WWW-Authenticate": "Bearer"})

    api = APIRouter(prefix=PREFIX, dependencies=[Depends(authenticate)])

    @app.exception_handler(ValueError)
    async def invalid(request, exc):
        return JSONResponse({"detail": str(exc)}, status_code=422)

    @app.get(PREFIX + "/health")
    async def health():
        return dict(status="ok", app=kind, version="1.0.0",
                    capabilities=["todo-planned-day", "todo-source-note", "pomodoro-session-v2"],
                    tls_cert_sha256=cfg.tls.leaf_sha,
                    ca_cert_sha256=cfg.tls.ca_sha)

    @app.get("/cert/ca.crt")
    async def ca():
        return FileResponse(cfg.tls.ca, media_type="application/x-x509-ca-cert", filename="ca.crt")

    @app.get("/cert/tinycast-ca.mobileconfig")
    async def profile():
        return FileResponse(cfg.tls.mobileconfig, media_type="application/x-apple-aspen-config",
                            filename="tinycast-ca.mobileconfig")

    @api.post("/auth/session")
    @api.post("/auth/verify")
    async def pair(response: Response):
        response.set_cookie(cookie, session(int(time.time()) + MONTH), max_age=MONTH, path=PREFIX + "/",
                            httponly=True, secure=not cfg.http, samesite="lax")
        response.headers["Cache-Control"] = "no-store"
        return {"verified": True}

    @api.get("/events")
    async def stream():
        return StreamingResponse(events.stream(), media_type="text/event-stream",
                                 headers={"Cache-Control": "no-store", "X-Accel-Buffering": "no"})

    @api.get("/notes")
    async def listing(include_deleted: bool = False):
        return await store.call(store.listing, include_deleted)

    @api.post("/notes/assets")
    async def upload(request: Request, filename: str | None = None):
        if request.headers.get("content-type", "").startswith("multipart/form-data"):
            async with request.form(max_files=1, max_fields=2, max_part_size=notes.MAX_IMAGE) as form:
                file = form.get("file") or form.get("image")
                if not isinstance(file, UploadFile):
                    raise HTTPException(422, "expected an image file")
                data = await file.read(notes.MAX_IMAGE + 1)
                original = file.filename
        else:
            original = filename or request.headers.get("x-filename")
            data = bytearray()
            async for chunk in request.stream():
                if len(data) + len(chunk) > notes.MAX_IMAGE:
                    raise HTTPException(413, "image exceeds 20 MB")
                data.extend(chunk)
            data = bytes(data)
        return await store.call(store.upload, original, data)

    @api.get("/notes/assets/{name}")
    async def asset(name: str):
        path = await store.call(store.asset, name)
        return FileResponse(path, headers={"Cache-Control": "public, max-age=31536000, immutable",
                                           "Vary": "Authorization, Cookie", "X-Content-Type-Options": "nosniff"})

    @api.get("/notes/{filename}")
    async def get_note(filename: str):
        return await store.call(store.note, filename)

    @api.put("/notes/{filename}")
    async def save_note(filename: str, edit: models.NoteEdit):
        result = await store.call(store.save, filename, edit)
        if isinstance(result, dict):
            events.publish("notes_changed", {"filename": filename})
        return result

    @api.patch("/notes/{filename}/pin")
    async def pin(filename: str, edit: models.Pin):
        result = await store.call(store.pin, filename, edit.pinned)
        events.publish("notes_changed", {"filename": filename})
        return result

    @api.delete("/notes/{filename}")
    async def delete(filename: str):
        result = await store.call(store.delete, filename)
        events.publish("notes_changed", {"filename": filename})
        return result

    def board_response(state, include_note_links):
        if not include_note_links:
            state["items"] = [{k: v for k, v in item.items() if k != "sourceNote"} for item in state["items"]]
        return state

    @api.get("/todos")
    async def get_board(include_note_links: bool = True):
        return board_response(await store.call(store.board), include_note_links)

    @api.put("/todos")
    async def save_board(edit: models.BoardEdit, include_note_links: bool = True):
        if not include_note_links:
            for item in edit.items:
                item.sourceNote = None
                item.model_fields_set.discard("sourceNote")
        result = await store.call(store.save_board, edit)
        events.publish("todos_changed", {"revision": result["revision"]})
        return board_response(result, include_note_links)

    @api.get("/pomodoro")
    async def get_pomodoro():
        result, changed = await store.call(runtime.push.settle_pomodoro, datetime.now(timezone.utc))
        for event in changed:
            events.publish(event)
        return result

    @api.put("/pomodoro")
    async def save_pomodoro(edit: models.Pomodoro):
        result, changed = await store.call(runtime.push.edit_pomodoro, edit.record(), datetime.now(timezone.utc))
        for event in changed:
            events.publish(event)
        return result

    @api.get("/devices")
    async def devices():
        return await store.call(store.devices)

    @api.post("/devices/heartbeat")
    async def heartbeat(device: models.Device):
        return await store.call(store.heartbeat, device)

    @api.get("/push/vapid-public-key")
    async def vapid():
        return {"public_key": cfg.vapid["public_key_b64url"]}

    @api.post("/push/subscribe")
    async def subscribe(sub: models.Subscription):
        return await store.call(push.subscribe, store, sub)

    @api.post("/push/unsubscribe")
    async def unsubscribe(sub: models.Endpoint):
        return await store.call(push.unsubscribe, store, sub.endpoint)

    @api.post("/push/test")
    async def test_delivery(body: models.TestPush | None = None):
        return await runtime.push.test(body.app if body and body.app else kind, body.endpoint if body else None)

    files = sorted(p for folder in (WEB / kind, WEB / "shared") for p in folder.iterdir() if p.is_file())
    version = hashlib.sha256(b"".join(p.read_bytes() for p in files)).hexdigest()[:16]
    worker = (WEB / kind / "sw.js").read_text().replace("-v1", "-" + version)

    @app.get("/sw.js")
    async def service_worker():
        return Response(worker, media_type="application/javascript", headers={"Cache-Control": "no-cache"})

    app.include_router(api)
    app.mount("/shared", StaticFiles(directory=WEB / "shared"))
    app.mount("/", StaticFiles(directory=WEB / kind, html=True))
    return app

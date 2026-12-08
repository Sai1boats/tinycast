from fastapi import HTTPException
from starlette.responses import JSONResponse

from .notes import MAX_IMAGE


class UploadLimit:
    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http" or scope["method"] != "POST" or scope["path"] != "/api/v1/notes/assets":
            return await self.app(scope, receive, send)
        maximum = MAX_IMAGE + 64 * 1024
        headers = dict(scope["headers"])
        length = headers.get(b"content-length", b"")
        if length.isdigit() and int(length) > maximum:
            return await JSONResponse({"detail": "image exceeds 20 MB"}, status_code=413)(scope, receive, send)
        used = 0

        async def bounded():
            nonlocal used
            message = await receive()
            used += len(message.get("body", b""))
            if used > maximum:
                raise HTTPException(413, "image exceeds 20 MB")
            return message

        return await self.app(scope, bounded, send)

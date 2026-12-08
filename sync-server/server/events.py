import asyncio
from contextlib import asynccontextmanager

from .files import now, packed


class Events:
    def __init__(self):
        self.listeners = set()

    def publish(self, event, data=None):
        message = (event, packed(data or {"server_time": now()}))
        for queue in self.listeners:
            if queue.full():
                queue.get_nowait()
            queue.put_nowait(message)

    @asynccontextmanager
    async def listen(self):
        queue = asyncio.Queue(32)
        self.listeners.add(queue)
        try:
            yield queue
        finally:
            self.listeners.discard(queue)

    async def stream(self):
        async with self.listen() as queue:
            yield "retry: 2000\nevent: ping\ndata: {}\n\n"
            while True:
                try:
                    event, data = await asyncio.wait_for(queue.get(), timeout=15)
                except TimeoutError:
                    event, data = "ping", "{}"
                yield f"event: {event}\ndata: {data}\n\n"

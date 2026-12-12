import asyncio
import signal
import socket
from contextlib import ExitStack, nullcontext

import uvicorn

from .app import Runtime, create_app
from .config import Config


class Listener(uvicorn.Server):
    def capture_signals(self):
        return nullcontext()


async def main(host="0.0.0.0"):
    runtime = Runtime(Config.load())
    config = runtime.config
    stop = asyncio.Event()
    loop = asyncio.get_running_loop()
    for sig in (signal.SIGTERM, signal.SIGINT):
        loop.add_signal_handler(sig, stop.set)
    with ExitStack() as sockets:
        servers = []
        for kind, port in [("notes", 60001), ("todos", 60002)]:
            sock = sockets.enter_context(socket.socket())
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            sock.bind((host, port))
            options = {} if config.http else dict(ssl_certfile=str(config.tls.cert), ssl_keyfile=str(config.tls.key))
            server = Listener(uvicorn.Config(create_app(kind, runtime), host=host, port=port, ws="none",
                                             lifespan="off", access_log=False, proxy_headers=False,
                                             timeout_graceful_shutdown=4, **options))
            servers.append((server, sock))
        listeners = [asyncio.create_task(server.serve([sock])) for server, sock in servers]
        scheduler = asyncio.create_task(runtime.push.scheduler())
        signal_task = asyncio.create_task(stop.wait())
        try:
            await asyncio.wait([*listeners, signal_task, scheduler], return_when=asyncio.FIRST_COMPLETED)
        finally:
            for server, _ in servers:
                server.should_exit = True
            scheduler.cancel()
            signal_task.cancel()
            await asyncio.gather(scheduler, signal_task, return_exceptions=True)
            await asyncio.gather(*listeners)
            runtime.store.db.close()


if __name__ == "__main__":
    asyncio.run(main())

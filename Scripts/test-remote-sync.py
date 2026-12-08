"""Run the native integration harness against a disposable Stage 1 HTTPS listener."""

import asyncio
import json
import os
from pathlib import Path
import socket
import sys
from tempfile import TemporaryDirectory

import uvicorn

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "sync-server"))

from server import tls_manager
from server.app import Runtime, create_app
from server.config import Config
from server.main import Listener


async def verify(directory):
    os.environ.update(
        TINYCAST_CONFIG_FILE=str(directory / "config.json"),
        TINYCAST_DATA_DIR=str(directory / "data"),
        TINYCAST_TLS_DIR=str(directory / "tls"),
        TINYCAST_NO_TLS="0",
    )
    for key in ("TINYCAST_TLS_CERT", "TINYCAST_TLS_KEY"):
        os.environ.pop(key, None)
    tls_manager.IP = "127.0.0.1"
    runtime = Runtime(Config.load())
    config = runtime.config
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        server = Listener(uvicorn.Config(
            create_app("notes", runtime), ssl_certfile=str(config.tls.cert), ssl_keyfile=str(config.tls.key),
            ws="none", access_log=False, proxy_headers=False, log_level="warning", timeout_graceful_shutdown=2,
        ))
        listener = asyncio.create_task(server.serve([sock]))
        scheduler = asyncio.create_task(runtime.push.scheduler())
        worker = None
        try:
            async with asyncio.timeout(10):
                while not server.started:
                    if listener.done():
                        await listener
                        raise RuntimeError("The fixture listener exited during startup")
                    await asyncio.sleep(0.05)
            fixture = directory / "pairing.json"
            fixture.write_text(json.dumps(dict(
                origin=f"https://127.0.0.1:{sock.getsockname()[1]}", token=config.token,
                root=config.tls.ca_sha, leaf=config.tls.leaf_sha,
            )))
            worker = await asyncio.create_subprocess_exec(
                ROOT / "Scripts/run-tests.sh", "remote-sync-test", cwd=ROOT,
                env={**os.environ, "TMPDIR": str(directory), "TINYCAST_SYNC_TEST_FIXTURE": str(fixture)},
            )
            return await worker.wait()
        finally:
            if worker and worker.returncode is None:
                worker.terminate()
                await worker.wait()
            server.should_exit = True
            scheduler.cancel()
            await asyncio.gather(scheduler, return_exceptions=True)
            await listener
            runtime.store.db.close()


if __name__ == "__main__":
    with TemporaryDirectory(prefix="tinycast-sync-test-") as folder:
        sys.exit(asyncio.run(verify(Path(folder))))

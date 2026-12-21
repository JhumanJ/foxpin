"""Run after swift test. Exercise FluidAudio against an isolated loopback registry."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import subprocess
import tempfile
import threading
import time

REPO = "FluidInference/parakeet-ultra-coreml"
FILE = "Encoder.mlmodelc/weights/weight.bin"
SIZE = 8 * 1024 * 1024
ETAG = '"foxpin-fixture"'


class Registry(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        if self.headers.get("Authorization"):
            self.send_error(403)
            return
        if self.path.startswith(f"/api/models/{REPO}/tree/"):
            # Hold the first listing until the app cancels at 0%, before a
            # single byte of the model has been sent.
            listing = self.server.home / "listing"
            if not listing.exists():
                listing.touch()
                self.connection.settimeout(8)
                try:
                    if not self.connection.recv(1):
                        self.server.listing_cancelled.set()
                except ConnectionResetError:
                    self.server.listing_cancelled.set()
                return
            body = json.dumps([dict(type="file", path=FILE, size=SIZE)]).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)
            return
        if not (self.path.startswith(f"/{REPO}/resolve/") and self.path.endswith("/" + FILE)):
            self.send_error(404)
            return

        # The second request must match the bytes actually retained by the first.
        offset = 0
        if self.server.offsets:
            partial, = self.server.home.rglob("weight.bin.partial")
            offset = partial.stat().st_size
            if (not 0 < offset < SIZE or self.headers.get("Range") != f"bytes={offset}-"
                    or self.headers.get("If-Range") != ETAG):
                self.send_error(400)
                return
        self.server.offsets.append(offset)
        self.send_response(206 if offset else 200)
        if offset:
            self.send_header("Content-Range", f"bytes {offset}-{SIZE - 1}/{SIZE}")
        self.send_header("Content-Length", str(SIZE - offset))
        self.send_header("ETag", ETAG)
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        try:
            # Slow enough that a completed response cannot masquerade as cancellation.
            for start in range(offset, SIZE, 32768):
                self.wfile.write(bytes(min(32768, SIZE - start)))
                time.sleep(0.025)
        except (BrokenPipeError, ConnectionResetError):
            self.server.disconnected[bool(offset)].set()


def main():
    root = Path(__file__).resolve().parents[1]
    # SwiftPM may group all tests in a package bundle or build one per target.
    # Let --skip-build locate it. The registry assertions also catch an empty filter.
    with tempfile.TemporaryDirectory(prefix=".foxpin-model.", dir="/tmp") as tmp, \
            ThreadingHTTPServer(("127.0.0.1", 0), Registry) as server:
        server.home = Path(tmp)
        server.offsets = []
        server.listing_cancelled = threading.Event()
        server.disconnected = [threading.Event(), threading.Event()]
        port = str(server.server_port)
        env = {k: os.environ[k] for k in ("PATH", "HOME", "TMPDIR", "DEVELOPER_DIR") if k in os.environ}
        env.update(FOXPIN_HOME=tmp, FOXPIN_TEST_MODEL_PORT=port, REGISTRY_URL=f"http://127.0.0.1:{port}")
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            subprocess.run(["swift", "test", "--skip-build", "--filter", "cancelAndResumeParakeet"],
                           check=True, cwd=root, env=env, timeout=60)
            if not server.listing_cancelled.wait(3):
                raise SystemExit("La connexion initiale doit être annulée avant le premier octet.")
            if len(server.offsets) != 2 or not all(event.wait(3) for event in server.disconnected):
                raise SystemExit("Deux transferts annulés avec reprise HTTP étaient attendus.")
            print(f"Parakeet · annulations à 0 % et en cours, reprise à {server.offsets[1]} octets et suppression vérifiées")
        finally:
            server.shutdown()


if __name__ == "__main__":
    main()

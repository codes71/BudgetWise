"""Run VoiceModelStore against small, gated HTTP responses on loopback."""

import os
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


def handler_for(root):
    class ModelHandler(BaseHTTPRequestHandler):
        def do_GET(self):
            name = self.path.removeprefix("/")
            if name not in {"slow", "reuse", "bad", "cancel", "relaunch"}:
                self.send_error(404)
                return
            with (root / f"requested-{name}").open("a") as log:
                log.write("GET\n")
            if name == "reuse":
                self.send_error(500, "Validated local files must be reused")
                return

            chunk = (b"B" if name == "bad" else b"A") * 65536
            self.send_response(200)
            self.send_header("Content-Length", str(len(chunk) * 4))
            self.end_headers()
            self.wfile.write(chunk)
            self.wfile.flush()
            if name in {"slow", "cancel", "relaunch"}:
                # Swift must observe partial bytes before it releases this response.
                limit = time.monotonic() + 15
                while not (root / f"release-{name}").exists():
                    if time.monotonic() >= limit:
                        return
                    time.sleep(0.025)
            try:
                self.wfile.write(chunk * 3)
            except (BrokenPipeError, ConnectionResetError):
                pass  # Expected when Swift cancels a gated transfer.

        def log_message(self, *args):
            pass

    return ModelHandler


def main():
    tests = Path(__file__).resolve().parent
    with tempfile.TemporaryDirectory(prefix="pocket-peek-download-test-") as temp:
        root = Path(temp)
        binary = root / "download-tests"
        subprocess.run([
            "xcrun", "swiftc", "-swift-version", "5", "-parse-as-library",
            str(tests.parent / "VoiceDecoding.swift"),
            str(tests.parent / "VoiceModelStore.swift"),
            str(tests / "ModelDownloadTests.swift"), "-o", str(binary),
        ], check=True)
        with ThreadingHTTPServer(("127.0.0.1", 0), handler_for(root)) as server:
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                env = dict(os.environ)
                env["NO_PROXY"] = env["no_proxy"] = "127.0.0.1"
                command = [str(binary), str(root), f"http://127.0.0.1:{server.server_port}/"]
                subprocess.run([*command, "--interrupt"], check=True, timeout=25, env=env)
                (root / "release-relaunch").touch()
                subprocess.run(command, check=True, timeout=60, env=env)
            finally:
                server.shutdown()
                thread.join()


if __name__ == "__main__":
    main()

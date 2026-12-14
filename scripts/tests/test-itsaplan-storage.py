#!/usr/bin/env python3
"""Probe native RustFS with private temporary data, then stop it."""
import os
from pathlib import Path
import secrets
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request


def main():
    binary = sys.argv[1]
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    with tempfile.TemporaryDirectory(prefix="itsaplan-rustfs-") as directory:
        root = Path(directory)
        (root / "data").mkdir()
        env = dict(os.environ, RUSTFS_ADDRESS=f"127.0.0.1:{port}",
                   RUSTFS_VOLUMES=str(root / "data"), RUSTFS_ACCESS_KEY="itsaplan-test",
                   RUSTFS_SECRET_KEY=secrets.token_hex(32), RUSTFS_CONSOLE_ENABLE="false",
                   RUSTFS_OBS_LOG_DIRECTORY=str(root / "logs"))
        with open(root / "log", "w") as log:
            process = subprocess.Popen([binary], env=env, cwd=root, stdout=log, stderr=log)
            try:
                for _ in range(60):
                    if process.poll() is not None:
                        raise RuntimeError("RustFS exited: " + (root / "log").read_text()[-4000:])
                    try:
                        with urllib.request.urlopen(f"http://127.0.0.1:{port}/health", timeout=2) as response:
                            if response.status == 200:
                                config = root / "curl.conf"
                                config.write_text(f'user = "{env["RUSTFS_ACCESS_KEY"]}:{env["RUSTFS_SECRET_KEY"]}"\n')
                                config.chmod(0o600)
                                curl = ["curl", "--fail-with-body", "-sS", "--max-time", "10", "--config", str(config),
                                        "--aws-sigv4", "aws:amz:us-east-1:s3",
                                        "-H", "x-amz-content-sha256: UNSIGNED-PAYLOAD"]
                                bucket = f"http://127.0.0.1:{port}/planner-attachments"
                                subprocess.run(curl + ["-X", "PUT", bucket], check=True)
                                subprocess.run(curl + ["-X", "PUT", bucket], check=True)
                                content = root / "object"
                                content.write_text("itsaplan-storage-probe")
                                subprocess.run(curl + ["-T", str(content), bucket + "/probe.txt"], check=True)
                                result = subprocess.run(curl + [bucket + "/probe.txt"], check=True,
                                                        capture_output=True, text=True)
                                assert result.stdout == "itsaplan-storage-probe"
                                print("Native RustFS: health 200, idempotent bucket creation, authenticated upload/download")
                                return
                    except (OSError, urllib.error.URLError):
                        time.sleep(1)
                raise RuntimeError("RustFS health timeout: " + (root / "log").read_text()[-4000:])
            finally:
                process.terminate()
                try:
                    process.wait(timeout=30)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()


if __name__ == "__main__":
    main()

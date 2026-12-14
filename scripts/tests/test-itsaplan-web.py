#!/usr/bin/env python3
"""Probe the production Next.js standalone server without user accounts or database writes."""
import os
from pathlib import Path
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request


if __name__ == "__main__":
    executable, entry = sys.argv[1:3]
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    env = dict(os.environ, NODE_ENV="production", HOSTNAME="127.0.0.1", PORT=str(port),
               API_URL="http://localhost:3010", NEXT_TELEMETRY_DISABLED="1")
    process = subprocess.Popen([executable, entry], env=env, stdout=subprocess.DEVNULL,
                               stderr=subprocess.PIPE, text=True)
    try:
        for attempt in range(30):
            if process.poll() is not None:
                raise RuntimeError(process.stderr.read()[-3000:])
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{port}/login", timeout=5) as response:
                    body = response.read().decode()
                    assert response.status == 200 and "<html" in body
                    assert "http://localhost:3010" in body, "Runtime API_URL missing from rendered HTML"
                    print("Native standalone Next.js: /login 200, SSR HTML and runtime API origin present")
                    break
            except (OSError, urllib.error.URLError):
                time.sleep(1)
        else:
            raise RuntimeError("Next.js health did not become ready")
    finally:
        process.terminate()
        try:
            process.wait(timeout=15)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()

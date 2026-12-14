#!/usr/bin/env python3
"""Exercise native migrations and API against a disposable real PostgreSQL cluster."""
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


def free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def main():
    bindir, bun, source = sys.argv[1:4]
    helper = Path(__file__).resolve().parents[1] / "itsaplan-postgres.py"
    pgport, apiport = free_port(), free_port()
    with tempfile.TemporaryDirectory(prefix="itsaplan-api-") as directory:
        root = Path(directory)
        password = secrets.token_hex(32)
        env = dict(os.environ, PGDATA=str(root / "pg/17"), PGSOCKET=str(root / "socket"),
                   PGPORT=str(pgport), POSTGRES_PASSWORD=password,
                   DATABASE_URL=f"postgres://itsaplan:{password}@127.0.0.1:{pgport}/itsaplan",
                   BETTER_AUTH_SECRET=secrets.token_hex(32), APP_ENCRYPTION_KEY=secrets.token_hex(32),
                   APP_URL="http://localhost:3011", API_URL=f"http://localhost:{apiport}",
                   BACKUP_DIR=str(root / "backups"), PATH=f"{bindir}:{os.environ['PATH']}",
                   TELEMETRY_DISABLED="1", DO_NOT_TRACK="1", NODE_ENV="production")
        subprocess.run([sys.executable, str(helper), "init", bindir], env=env, check=True,
                       stdout=subprocess.DEVNULL)
        subprocess.run([f"{bindir}/pg_ctl", "-D", env["PGDATA"], "-l", str(root / "pg.log"),
                        "-o", f"-h 127.0.0.1 -p {pgport} -k {env['PGSOCKET']}", "-w", "start"],
                       env=env, check=True, stdout=subprocess.DEVNULL)
        api = None
        try:
            subprocess.run([sys.executable, str(helper), "provision", bindir], env=env, check=True)
            for _ in range(2):
                subprocess.run([bun, "run", str(Path(source) / "packages/db/src/migrate.ts")],
                               cwd=source, env=env, check=True, timeout=180)
            log = open(root / "api.log", "w")
            try:
                expression = f'import {{app}} from "./apps/api/src/app.ts"; app.listen({{port:{apiport},hostname:"127.0.0.1"}});'
                api = subprocess.Popen([bun, "-e", expression], cwd=source, env=env,
                                       stdout=log, stderr=log)
                for _ in range(60):
                    if api.poll() is not None:
                        raise RuntimeError((root / "api.log").read_text()[-5000:])
                    try:
                        with urllib.request.urlopen(f"http://127.0.0.1:{apiport}/", timeout=5) as response:
                            assert response.status == 200 and '"status":"ok"' in response.read().decode()
                            print("Native API: migrations apply twice safely; complete API app imports and health returns 200")
                            break
                    except (OSError, urllib.error.URLError):
                        time.sleep(1)
                else:
                    raise RuntimeError("API timeout: " + (root / "api.log").read_text()[-5000:])
            finally:
                if api:
                    api.terminate()
                    try:
                        api.wait(timeout=15)
                    except subprocess.TimeoutExpired:
                        api.kill()
                        api.wait()
                log.close()
        finally:
            subprocess.run([f"{bindir}/pg_ctl", "-D", env["PGDATA"], "-m", "fast", "-w", "stop"],
                           env=env, check=True, stdout=subprocess.DEVNULL)


if __name__ == "__main__":
    main()

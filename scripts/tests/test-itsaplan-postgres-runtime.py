#!/usr/bin/env python3
"""Exercise native PostgreSQL initialization, role provisioning, auth and restart."""
import os
from pathlib import Path
import secrets
import socket
import subprocess
import sys
import tempfile


def main():
    bindir = sys.argv[1]
    helper = Path(__file__).resolve().parents[1] / "itsaplan-postgres.py"
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    with tempfile.TemporaryDirectory(prefix="itsaplan-pg-") as directory:
        root = Path(directory)
        env = dict(os.environ, PGDATA=str(root / "pg/17"), PGSOCKET=str(root / "socket"),
                   PGPORT=str(port), POSTGRES_PASSWORD=secrets.token_hex(32))
        subprocess.run([sys.executable, str(helper), "init", bindir], env=env, check=True,
                       stdout=subprocess.DEVNULL)
        start = [f"{bindir}/pg_ctl", "-D", env["PGDATA"], "-l", str(root / "pg.log"),
                 "-o", f"-h 127.0.0.1 -p {port} -k {env['PGSOCKET']}", "-w", "start"]
        stop = [f"{bindir}/pg_ctl", "-D", env["PGDATA"], "-m", "fast", "-w", "stop"]
        connection = [f"{bindir}/psql", "-X", "-w", "-h", "127.0.0.1", "-p", str(port),
                      "-U", "itsaplan", "-d", "itsaplan", "-Atc"]
        running = False
        try:
            subprocess.run(start, env=env, check=True, stdout=subprocess.DEVNULL)
            running = True
            subprocess.run([sys.executable, str(helper), "provision", bindir], env=env, check=True)
            subprocess.run([sys.executable, str(helper), "provision", bindir], env=env, check=True)
            auth = dict(env, PGPASSWORD=env["POSTGRES_PASSWORD"], PGPASSFILE="/dev/null")
            result = subprocess.run(connection + ["SELECT rolsuper OR rolcreatedb OR rolcreaterole FROM pg_roles WHERE rolname=current_user"],
                                    env=auth, text=True, capture_output=True, check=True)
            assert result.stdout.strip() == "f", "Application role has admin privileges"
            rejected = subprocess.run(connection + ["SELECT 1"], env=dict(auth, PGPASSWORD=""),
                                      text=True, capture_output=True)
            assert rejected.returncode != 0 and "no password supplied" in rejected.stderr
            subprocess.run(connection + ["CREATE TABLE persistence_probe (value int); INSERT INTO persistence_probe VALUES (42)"],
                           env=auth, check=True, stdout=subprocess.DEVNULL)
            subprocess.run(stop, env=env, check=True, stdout=subprocess.DEVNULL)
            running = False
            subprocess.run(start, env=env, check=True, stdout=subprocess.DEVNULL)
            running = True
            result = subprocess.run(connection + ["SELECT value FROM persistence_probe"],
                                    env=auth, text=True, capture_output=True, check=True)
            assert result.stdout.strip() == "42"
            print("Native PostgreSQL: provision idempotent, least-privilege role, password enforced, data survives restart")
        finally:
            if running:
                subprocess.run(stop, env=env, check=True, stdout=subprocess.DEVNULL)


if __name__ == "__main__":
    main()

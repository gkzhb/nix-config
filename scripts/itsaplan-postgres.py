#!/usr/bin/env python3
"""Initialize and provision only the dedicated Itsaplan PostgreSQL cluster."""
import os
from pathlib import Path
import subprocess
import sys
import time


def main():
    command, bindir = sys.argv[1:3]
    data = Path(os.environ["PGDATA"])
    socket = Path(os.environ["PGSOCKET"])
    socket.mkdir(parents=True, exist_ok=True, mode=0o700)
    if command == "init":
        if not (data / "PG_VERSION").exists():
            if data.exists() and any(data.iterdir()):
                raise RuntimeError("Refusing to initialize non-empty PostgreSQL directory")
            data.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
            subprocess.run([f"{bindir}/initdb", "-D", str(data), "--encoding=UTF8",
                            "--locale=C.UTF-8", "--auth-local=peer", "--auth-host=scram-sha-256"], check=True)
        if (data / "PG_VERSION").read_text().strip() != "17":
            raise RuntimeError("PostgreSQL major version mismatch; manual upgrade required")
        return
    connection = ["-h", str(socket), "-p", os.environ["PGPORT"], "-d", "postgres"]
    for attempt in range(60):
        if subprocess.run([f"{bindir}/pg_isready", *connection], stdout=subprocess.DEVNULL,
                          stderr=subprocess.DEVNULL).returncode == 0:
            break
        time.sleep(1)
    else:
        raise RuntimeError("Itsaplan PostgreSQL did not become ready")
    password = os.environ["POSTGRES_PASSWORD"].replace("'", "''")
    sql = """SELECT 'CREATE ROLE itsaplan LOGIN' WHERE NOT EXISTS
(SELECT FROM pg_roles WHERE rolname = 'itsaplan') \u005cgexec
ALTER ROLE itsaplan NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION PASSWORD '%s';
SELECT 'CREATE DATABASE itsaplan OWNER itsaplan' WHERE NOT EXISTS
(SELECT FROM pg_database WHERE datname = 'itsaplan') \u005cgexec
REVOKE ALL ON DATABASE itsaplan FROM PUBLIC;
""" % password
    result = subprocess.run([f"{bindir}/psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", *connection],
                            input=sql, text=True, capture_output=True)
    if result.returncode:
        raise RuntimeError("Itsaplan database provisioning failed (SQL output withheld)")


if __name__ == "__main__":
    main()

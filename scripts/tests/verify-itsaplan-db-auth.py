#!/usr/bin/env python3
"""Verify that private PostgreSQL TCP connections require a password."""
import os
from pathlib import Path
import subprocess
import sys


if __name__ == "__main__":
    psql = sys.argv[1]
    result = subprocess.run([psql, "-X", "-w", "-h", "127.0.0.1", "-p", "5432",
                             "-U", "itsaplan", "-d", "itsaplan", "-Atc", "select 1"],
                            env=dict(os.environ, PGPASSWORD="", PGPASSFILE="/dev/null"),
                            capture_output=True, text=True)
    if result.returncode == 0:
        raise SystemExit("ERROR: database accepted a connection without a password")
    if "no password supplied" not in result.stderr:
        raise SystemExit(f"Could not verify password enforcement: {result.stderr.strip()}")
    print("PostgreSQL rejected unauthenticated TCP access")

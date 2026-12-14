#!/usr/bin/env python3
"""Check PostgreSQL initialization/provisioning with command stubs, no real database."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "itsaplan-postgres.py"


class PostgreSQLTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.data = self.root / "data/17"
        self.env = dict(os.environ, PGDATA=str(self.data), PGSOCKET=str(self.root / "socket"),
                        PGPORT="5432", POSTGRES_PASSWORD="test'password")
        for name in ["initdb", "pg_isready", "psql"]:
            file = self.bin / name
            file.write_text(f"#!{sys.executable}\nimport os,sys\nfrom pathlib import Path\n"
                            "root=Path(os.environ['PGDATA'])\n"
                            "if Path(sys.argv[0]).name == 'initdb':\n"
                            " root.mkdir(parents=True); (root/'PG_VERSION').write_text('17')\n"
                            "if Path(sys.argv[0]).name == 'psql':\n"
                            " (root/'sql').write_text(sys.stdin.read())\n")
            file.chmod(0o755)

    def run_script(self, action):
        return subprocess.run([sys.executable, str(SCRIPT), action, str(self.bin)],
                              env=self.env, text=True, capture_output=True)

    def test_init_idempotent(self):
        self.assertEqual(self.run_script("init").returncode, 0)
        self.assertEqual(self.run_script("init").returncode, 0)
        self.assertEqual((self.data / "PG_VERSION").read_text(), "17")

    def test_nonempty_data_refused(self):
        self.data.mkdir(parents=True)
        (self.data / "important").write_text("keep")
        result = self.run_script("init")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("non-empty", result.stderr)
        self.assertEqual((self.data / "important").read_text(), "keep")

    def test_wrong_major_refused(self):
        self.data.mkdir(parents=True)
        (self.data / "PG_VERSION").write_text("16")
        self.assertNotEqual(self.run_script("init").returncode, 0)

    def test_role_not_superuser_and_password_escaped(self):
        self.run_script("init")
        result = self.run_script("provision")
        self.assertEqual(result.returncode, 0, result.stderr)
        sql = (self.data / "sql").read_text()
        self.assertIn("NOSUPERUSER NOCREATEDB NOCREATEROLE", sql)
        self.assertIn("test''password", sql)
        self.assertIn("CREATE DATABASE itsaplan OWNER itsaplan", sql)
        self.assertNotIn("test'password", result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()

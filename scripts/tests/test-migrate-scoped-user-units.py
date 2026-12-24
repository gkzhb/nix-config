#!/usr/bin/env python3
"""Regression tests for adopting scoped deployment links without data loss."""
import importlib.util
import json
import os
from pathlib import Path
import tempfile
import unittest

SPEC = importlib.util.spec_from_file_location("migration", Path(__file__).resolve().parents[1] / "migrate-scoped-user-units.py")
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class MigrationTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.home = self.root / "home"
        self.generation = self.root / "generation"
        self.files = self.root / "fixture-home-manager-files"
        self.files.mkdir()
        self.generation.mkdir()
        (self.generation / "home-files").symlink_to(self.files)
        self.unitdir = self.home / ".config/systemd/user"
        self.unitdir.mkdir(parents=True)

    def link(self, name, allowed=True, wants=False):
        path = Path(".config/systemd/user") / ("default.target.wants" if wants else "") / name
        new = self.files / path
        new.parent.mkdir(parents=True, exist_ok=True)
        new.write_text("new unit")
        olddir = self.home / (".local/share/itsaplan/independent-units" if allowed else "unrelated")
        olddir.mkdir(parents=True, exist_ok=True)
        old = olddir / name
        old.write_text("old unit")
        destination = self.home / path
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.symlink_to(old)
        return destination, old, new

    def test_dry_run_and_apply_preserve_content_and_links(self):
        dest, old, new = self.link("postgres.service")
        want, _, want_new = self.link("postgres.service", wants=True)
        result = MODULE.migrate(self.home, self.generation)
        self.assertEqual(result["planned"], 2)
        self.assertEqual(os.readlink(dest), str(old))
        result = MODULE.migrate(self.home, self.generation, True)
        self.assertEqual(os.readlink(dest), str(new))
        self.assertEqual(os.readlink(want), str(want_new))
        backup = Path(result["backup"])
        self.assertEqual((backup / ".config/systemd/user/postgres.service.content").read_text(), "old unit")
        self.assertEqual(os.readlink(backup / ".config/systemd/user/postgres.service.link"), str(old))
        self.assertEqual(backup.stat().st_mode & 0o777, 0o700)
        self.assertEqual(len(json.loads((backup / "manifest.json").read_text())), 2)
        self.assertEqual(MODULE.migrate(self.home, self.generation, True)["planned"], 0)

    def test_unknown_link_refused_before_any_mutation(self):
        first, old, _ = self.link("itsaplan-api.service")
        self.link("postgres.service", allowed=False)
        with self.assertRaises(ValueError):
            MODULE.migrate(self.home, self.generation, True)
        self.assertEqual(os.readlink(first), str(old))
        self.assertFalse((self.home / ".local/state/home-manager/unit-migration-backups").exists())

    def test_regular_file_left_for_home_manager_backup(self):
        dest, _, _ = self.link("postgres.service")
        dest.unlink()
        dest.write_text("handwritten")
        self.assertEqual(MODULE.migrate(self.home, self.generation, True)["planned"], 0)
        self.assertEqual(dest.read_text(), "handwritten")

    def test_unrelated_units_not_touched(self):
        dest, old, _ = self.link("unrelated.service", allowed=False)
        self.assertEqual(MODULE.migrate(self.home, self.generation, True)["planned"], 0)
        self.assertEqual(os.readlink(dest), str(old))


if __name__ == "__main__":
    unittest.main()

#!/usr/bin/env python3
"""Test targeted unit deployment with fake tools, no real systemd or Nix."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "deploy-itsaplan.sh"


class DeploymentTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root / "scripts").mkdir()
        shutil.copyfile(SCRIPT, self.root / "scripts/deploy-itsaplan.sh")
        self.home = self.root / "home"
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.log = self.root / "log.jsonl"
        self.env = dict(os.environ, HOME=str(self.home), LOG=str(self.log))
        self.env["PATH"] = f"{self.bin}:{os.environ['PATH']}"
        stub = f"""#!{sys.executable}
import json,os,sys
from pathlib import Path
name=Path(sys.argv[0]).name
with open(os.environ['LOG'],'a') as log:log.write(json.dumps([name,*sys.argv[1:]])+'\\n')
if name=='nix':
 if os.getenv('FAIL_BUILD'):sys.exit(1)
 profile=Path(sys.argv[sys.argv.index('--out-link')+1]);(profile/'units').mkdir(parents=True)
 hm=profile.parent/'fixture-home-manager-files'/'.config/systemd/user';hm.mkdir(parents=True)
 for unit in ['itsaplan.target','itsaplan-api.service']:
  (hm/unit).write_text('[Unit]\\n');(profile/'units'/unit).symlink_to(hm/unit)
 (profile/'wants').mkdir()
 (profile/'wants/itsaplan.target').symlink_to(hm/'itsaplan.target')
if name=='systemctl' and 'is-active' in sys.argv:
 if ('itsaplan.target' in sys.argv and not os.getenv('ACTIVE_TARGET')) or os.getenv('FAIL_SERVICE'):sys.exit(1)
"""
        for name in ["nix", "systemctl", "journalctl", "curl"]:
            file = self.bin / name
            file.write_text(stub)
            file.chmod(0o755)

    def run_deploy(self):
        return subprocess.run(["bash", str(self.root / "scripts/deploy-itsaplan.sh")],
                              env=self.env, capture_output=True, text=True)

    def calls(self):
        return [json.loads(line) for line in self.log.read_text().splitlines()]

    def test_only_application_units_started(self):
        result = self.run_deploy()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((self.home / ".config/systemd/user/itsaplan.target").is_symlink())
        calls = self.calls()
        self.assertIn(["systemctl", "--user", "enable", "--now", "itsaplan.target"], calls)
        self.assertFalse(any("switch" in call for call in calls))
        self.assertEqual(sum(call[0] == "curl" for call in calls), 2)
        self.assertIn(["systemctl", "--user", "is-active", "--quiet", "postgres.service"], calls)
        self.assertIn(["systemctl", "--user", "is-active", "--quiet", "rustfs.service"], calls)
        self.assertFalse(any("itsaplan-postgres.service" in call or "itsaplan-storage.service" in call for call in calls))

    def test_scoped_units_remain_home_manager_recognizable(self):
        result = self.run_deploy()
        self.assertEqual(result.returncode, 0, result.stderr)
        target = os.readlink(self.home / ".config/systemd/user/itsaplan-api.service")
        self.assertIn("-home-manager-files/", target)

    def test_detached_infrastructure_before_target_stop(self):
        self.env["ACTIVE_TARGET"] = "1"
        result = self.run_deploy()
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls()
        reload = calls.index(["systemctl", "--user", "daemon-reload"])
        infrastructure = calls.index(["systemctl", "--user", "enable", "--now",
                                      "itsaplan-secrets.service", "postgres.service", "rustfs.service"])
        stop = calls.index(["systemctl", "--user", "stop", "itsaplan.target"])
        self.assertLess(reload, infrastructure)
        self.assertLess(infrastructure, stop)
        self.assertFalse(any(call[:3] == ["systemctl", "--user", "restart"] for call in calls))

    def test_failed_build_never_activates(self):
        self.env["FAIL_BUILD"] = "1"
        self.assertNotEqual(self.run_deploy().returncode, 0)
        self.assertEqual([call[0] for call in self.calls()], ["nix"])

    def test_unmanaged_unit_refused(self):
        directory = self.home / ".config/systemd/user"
        directory.mkdir(parents=True)
        (directory / "itsaplan.target").write_text("keep")
        self.assertNotEqual(self.run_deploy().returncode, 0)
        self.assertEqual((directory / "itsaplan.target").read_text(), "keep")
        self.assertEqual([call[0] for call in self.calls()], ["nix"])

    def test_failed_application_not_reported_as_success(self):
        self.env["FAIL_SERVICE"] = "1"
        self.assertNotEqual(self.run_deploy().returncode, 0)
        self.assertTrue(any(call[0] == "journalctl" for call in self.calls()))
        self.assertFalse(any(call[0] == "curl" for call in self.calls()))


if __name__ == "__main__":
    unittest.main()

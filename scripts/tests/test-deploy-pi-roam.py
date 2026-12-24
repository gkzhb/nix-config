#!/usr/bin/env python3
"""Scoped Roam deployment regression tests; never calls real Nix or systemd."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "deploy-pi-roam.sh"


class DeploymentTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        (self.root / "scripts").mkdir()
        shutil.copyfile(SCRIPT, self.root / "scripts/deploy-pi-roam.sh")
        self.home = self.root / "home"
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.log = self.root / "calls.jsonl"
        self.env = dict(os.environ, HOME=str(self.home), LOG=str(self.log))
        self.env["PATH"] = f"{self.bin}:{os.environ['PATH']}"
        stub = f'''#!{sys.executable}
import json, os, sys, shutil
from pathlib import Path
name = Path(sys.argv[0]).name
with open(os.environ['LOG'], 'a') as log:
    log.write(json.dumps([name, *sys.argv[1:]]) + '\\n')
if name == 'nix':
    if os.getenv('FAIL_BUILD'): sys.exit(1)
    profile = Path(sys.argv[sys.argv.index('--out-link') + 1])
    (profile / 'units').mkdir(parents=True)
    (profile / 'bin').mkdir()
    hm = profile.parent / 'fixture-home-manager-files/.config/systemd/user'
    hm.mkdir(parents=True)
    (hm / 'pi-roam.service').write_text('[Unit]\\n')
    (profile / 'units/pi-roam.service').symlink_to(hm / 'pi-roam.service')
    (profile / 'wants').mkdir()
    (profile / 'wants/pi-roam.service').symlink_to(hm / 'pi-roam.service')
    (profile / 'bin/pi-roam').write_text('')
    shutil.copyfile(sys.argv[0], profile / 'bin/prepare-config')
    (profile / 'bin/prepare-config').chmod(0o755)
if name == 'prepare-config' and os.getenv('FAIL_PREPARE'): sys.exit(1)
if name == 'curl' and os.getenv('FAIL_HTTP'): sys.exit(22)
if name == 'systemctl' and 'is-active' in sys.argv and os.getenv('FAIL_SERVICE'): sys.exit(1)
'''
        for name in ["nix", "systemctl", "curl", "journalctl"]:
            file = self.bin / name
            file.write_text(stub)
            file.chmod(0o755)

    def run_deploy(self):
        return subprocess.run(["bash", str(self.root / "scripts/deploy-pi-roam.sh")],
                              env=self.env, capture_output=True, text=True)

    def calls(self):
        return [json.loads(line) for line in self.log.read_text().splitlines()] if self.log.exists() else []

    def test_scoped_activation_and_private_output(self):
        result = self.run_deploy()
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls()
        self.assertTrue((self.home / ".local/bin/pi-roam").is_symlink())
        self.assertTrue((self.home / ".config/systemd/user/pi-roam.service").is_symlink())
        self.assertIn(["systemctl", "--user", "restart", "pi-roam.service"], calls)
        self.assertTrue(any("--accept-flake-config" in call for call in calls))
        self.assertFalse(any("switch" in call or call[0] == "journalctl" for call in calls))
        self.assertFalse(any(arg.endswith('.service') and arg != 'pi-roam.service'
                             for call in calls for arg in call))
        self.assertTrue(any("--noproxy" in call and "http://127.0.0.1:8799/" in call for call in calls))
        self.assertLess(calls.index(["prepare-config"]), calls.index(["systemctl", "--user", "restart", "pi-roam.service"]))

    def test_scoped_unit_remains_home_manager_recognizable(self):
        result = self.run_deploy()
        self.assertEqual(result.returncode, 0, result.stderr)
        target = os.readlink(self.home / ".config/systemd/user/pi-roam.service")
        self.assertIn("-home-manager-files/", target)

    def test_config_preparation_failure_does_not_activate(self):
        self.env["FAIL_PREPARE"] = "1"
        self.assertNotEqual(self.run_deploy().returncode, 0)
        self.assertFalse(any(call[0] == "systemctl" for call in self.calls()))
        self.assertFalse((self.home / ".local/bin/pi-roam").exists())

    def test_failed_build_does_not_activate(self):
        self.env["FAIL_BUILD"] = "1"
        self.assertNotEqual(self.run_deploy().returncode, 0)
        self.assertEqual([call[0] for call in self.calls()], ["nix"])
        self.assertFalse((self.home / ".local/bin/pi-roam").exists())

    def test_unmanaged_unit_and_cli_refused_before_build(self):
        for relative in [".config/systemd/user/pi-roam.service", ".local/bin/pi-roam"]:
            with self.subTest(relative=relative):
                file = self.home / relative
                file.parent.mkdir(parents=True, exist_ok=True)
                file.write_text("keep")
                self.assertNotEqual(self.run_deploy().returncode, 0)
                self.assertEqual(file.read_text(), "keep")
                self.assertEqual(self.calls(), [])
                file.unlink()

    def test_unmanaged_symlink_refused(self):
        file = self.home / ".config/systemd/user/pi-roam.service"
        file.parent.mkdir(parents=True)
        file.symlink_to('/tmp/unrelated-unit')
        self.assertNotEqual(self.run_deploy().returncode, 0)
        self.assertEqual(os.readlink(file), '/tmp/unrelated-unit')
        self.assertEqual(self.calls(), [])

    def test_own_links_can_be_redeployed(self):
        profile = self.home / ".local/state/nix/profiles/pi-roam-deployment"
        for relative, target in [(".config/systemd/user/pi-roam.service", profile / "units/pi-roam.service"),
                                 (".local/bin/pi-roam", profile / "bin/pi-roam")]:
            file = self.home / relative
            file.parent.mkdir(parents=True, exist_ok=True)
            file.symlink_to(target)
        result = self.run_deploy()
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_http_or_service_failure_not_success(self):
        for variable in ["FAIL_HTTP", "FAIL_SERVICE"]:
            with self.subTest(variable=variable):
                self.env[variable] = "1"
                result = self.run_deploy()
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn("Pi Roam is ready", result.stdout)
                self.env.pop(variable)
                shutil.rmtree(self.home / ".local/state/nix/profiles/pi-roam-deployment", ignore_errors=True)
                shutil.rmtree(self.home / ".config/systemd", ignore_errors=True)
                (self.home / ".local/bin/pi-roam").unlink(missing_ok=True)
                shutil.rmtree(self.home / ".local/state/nix/profiles/fixture-home-manager-files", ignore_errors=True)


if __name__ == "__main__":
    unittest.main()

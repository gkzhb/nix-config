#!/usr/bin/env python3
"""Adopt only known scoped Itsaplan/Roam unit links into a Home Manager generation.

No service commands, secret reads or data deletion. --apply writes private backups
of the links and their unit content before atomically replacing them.
"""
import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import tempfile

UNITS = [
    "itsaplan.target", "itsaplan-api.service", "itsaplan-web.service",
    "itsaplan-worker.service", "itsaplan-bot.service", "itsaplan-migrate.service",
    "itsaplan-bucket.service", "itsaplan-secrets.service", "postgres.service",
    "rustfs.service", "pi-roam.service",
]


def candidates(home, generation):
    files = (generation / "home-files").resolve(strict=True)
    if not files.name.endswith("-home-manager-files"):
        raise ValueError("Expected a Home Manager home-files directory")
    unitdir = Path(".config/systemd/user")
    allowed = {
        (home / ".local/state/nix/profiles/itsaplan-deployment/units").absolute(),
        (home / ".local/state/nix/profiles/pi-roam-deployment/units").absolute(),
        (home / ".local/share/itsaplan/independent-units").absolute(),
    }
    # Existing systemctl enable links may use the real spelling of symlinked HOME.
    allowed |= {
        (home.resolve() / ".local/state/nix/profiles/itsaplan-deployment/units").absolute(),
        (home.resolve() / ".local/state/nix/profiles/pi-roam-deployment/units").absolute(),
        (home.resolve() / ".local/share/itsaplan/independent-units").absolute(),
    }
    for profile in ["itsaplan-deployment", "pi-roam-deployment"]:
        path = home / ".local/state/nix/profiles" / profile
        if path.exists():
            allowed.add(path.resolve(strict=True) / "units")
    changes = []
    for unit in UNITS:
        for relative in [unitdir / unit, unitdir / "default.target.wants" / unit]:
            source = files / relative
            destination = home / relative
            if not source.exists() or not destination.is_symlink():
                continue
            target = Path(os.readlink(destination))
            if target == source or "-home-manager-files/" in str(target):
                continue
            if target.parent not in allowed or target.name != unit:
                raise ValueError(f"Refusing unrelated link: {destination}")
            # Refuse dangling sources before making any change.
            content = destination.read_bytes()
            changes.append((relative, destination, source, target, content))
    return changes


def migrate(home, generation, apply=False):
    changes = candidates(home, generation)
    if not apply or not changes:
        return {"planned": len(changes), "applied": False}
    root = home / ".local/state/home-manager/unit-migration-backups"
    root.mkdir(parents=True, exist_ok=True, mode=0o700)
    backup = Path(tempfile.mkdtemp(prefix=datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ-"), dir=root))
    manifest = []
    for relative, destination, source, target, content in changes:
        saved = backup / relative
        saved.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
        saved.with_name(saved.name + ".link").symlink_to(target)
        saved.with_name(saved.name + ".content").write_bytes(content)
        saved.with_name(saved.name + ".content").chmod(0o600)
        manifest.append({"path": str(relative), "oldTarget": str(target), "newTarget": str(source)})
    (backup / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    (backup / "manifest.json").chmod(0o600)
    for _, destination, source, target, _ in changes:
        if os.readlink(destination) != str(target):
            raise ValueError(f"Link changed during migration: {destination}; backup: {backup}")
        temporary = destination.with_name(destination.name + ".hm-migration")
        if temporary.exists() or temporary.is_symlink():
            raise ValueError(f"Temporary path exists: {temporary}")
        temporary.symlink_to(source)
        os.replace(temporary, destination)
    return {"planned": len(changes), "applied": True, "backup": str(backup)}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("generation", type=Path)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    print(json.dumps(migrate(Path.home(), args.generation, args.apply), indent=2))

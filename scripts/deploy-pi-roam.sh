#!/usr/bin/env bash
# Activate only Pi Roam, preserving all other Home Manager/System Manager units.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(pwd -P)
profile="$HOME/.local/state/nix/profiles/pi-roam-deployment"
unitdir="$HOME/.config/systemd/user"
unit="$unitdir/pi-roam.service"
cli="$HOME/.local/bin/pi-roam"

# Do not take over a handwritten unit or an unrelated executable/link.
if [[ -e "$unit" || -L "$unit" ]]; then
  target=$(readlink "$unit" || true)
  case "$target" in
    "$profile/units/pi-roam.service"|/nix/store/*-pi-roam.service/pi-roam.service|/nix/store/*-home-manager-files/.config/systemd/user/pi-roam.service) ;;
    *) echo "Refusing to replace unmanaged unit: $unit" >&2; exit 1 ;;
  esac
fi
if [[ -e "$cli" || -L "$cli" ]]; then
  target=$(readlink "$cli" || true)
  case "$target" in
    "$profile/bin/pi-roam") ;;
    *) echo "Refusing to replace unmanaged CLI: $cli" >&2; exit 1 ;;
  esac
fi
mkdir -p "$(dirname "$profile")" "$unitdir" "$(dirname "$cli")"
nix build "git+file://$root#pi-roam-deployment" --accept-flake-config --out-link "$profile" -L
"$profile/bin/prepare-config"
ln -sfn "$(readlink "$profile/units/pi-roam.service")" "$unit"
ln -sfn "$profile/bin/pi-roam" "$cli"
systemctl --user daemon-reload
systemctl --user enable pi-roam.service
mkdir -p "$unitdir/default.target.wants"
ln -sfn "$(readlink "$profile/wants/pi-roam.service")" "$unitdir/default.target.wants/pi-roam.service"
systemctl --user restart pi-roam.service
# Type=simple only confirms process creation, not HTTP readiness.
curl --noproxy '*' --fail --silent --show-error --retry 30 --retry-delay 1 --retry-connrefused \
  --max-time 5 http://127.0.0.1:8799/ >/dev/null
systemctl --user is-active --quiet pi-roam.service
# Never dump the journal: first-start output can contain an owner sign-in token.
systemctl --user show pi-roam.service -p ActiveState -p SubState -p MainPID -p NRestarts
printf 'Pi Roam is ready at http://127.0.0.1:8799/\n'

#!/usr/bin/env bash
# Deploy only the declaratively generated Itsaplan units, never the whole host.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(pwd -P)
profile="$HOME/.local/state/nix/profiles/itsaplan-deployment"
mkdir -p "$(dirname "$profile")"
nix build "git+file://$root#itsaplan-deployment" --accept-flake-config --out-link "$profile" -L
unitdir="$HOME/.config/systemd/user"
mkdir -p "$unitdir"
# Do not take over an existing non-Home-Manager service definition.
for source in "$profile"/units/*; do
  destination="$unitdir/$(basename "$source")"
  if [[ -e "$destination" && ! -L "$destination" ]]; then
    echo "Refusing to replace unmanaged unit: $destination" >&2
    exit 1
  fi
done
for source in "$profile"/units/*; do
  ln -sfn "$(readlink "$source")" "$unitdir/$(basename "$source")"
done
# Reload the detached infrastructure definitions BEFORE stopping the app target,
# including when upgrading from units that used PartOf=itsaplan.target.
systemctl --user daemon-reload
systemctl --user enable --now itsaplan-secrets.service postgres.service rustfs.service
if systemctl --user is-active --quiet itsaplan.target; then
  systemctl --user stop itsaplan.target
fi
systemctl --user enable --now itsaplan.target
# systemctl enable canonicalizes links; restore HM ownership for future switches.
mkdir -p "$unitdir/default.target.wants"
for source in "$profile"/wants/*; do
  ln -sfn "$(readlink "$source")" "$unitdir/default.target.wants/$(basename "$source")"
done
# Targets do not report failure when a WantedBy application fails to start.
for unit in itsaplan-api.service itsaplan-web.service itsaplan-worker.service itsaplan-bot.service postgres.service rustfs.service; do
  systemctl --user is-active --quiet "$unit" || {
    journalctl --user --no-pager -u "$unit" -n 40 >&2
    exit 1
  }
done
curl --noproxy '*' --fail --silent --show-error --retry 20 --retry-delay 1 --retry-connrefused \
  --max-time 5 http://127.0.0.1:3010/ >/dev/null
curl --noproxy '*' --fail --silent --show-error --retry 20 --retry-delay 1 --retry-connrefused \
  --max-time 5 http://127.0.0.1:3011/login >/dev/null
systemctl --user --no-pager status itsaplan-api.service itsaplan-web.service \
  itsaplan-worker.service itsaplan-bot.service postgres.service rustfs.service

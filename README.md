# gkzhb's Nix Configuration

This repository contains gkzhb's multi-host Nix configuration, organized with
[flake-parts](https://flake.parts/).

## Overview

The flake manages NixOS, nix-darwin and System Manager configurations, including
integrated Home Manager profiles, alongside packages, development shells and checks.

## Structure

```
.
├── flake.nix                    # Inputs, cache settings and mkFlake entry point
├── flake/
│   ├── default.nix              # Module imports and target platforms
│   ├── development.nix          # perSystem formatter, checks, devShells and hooks
│   ├── packages.nix             # perSystem exported packages and support matrix
│   ├── overlays.nix             # Existing, deliberately distinct overlay policies
│   └── hosts/                   # Top-level NixOS / System Manager / HM / Darwin outputs
├── .justfile                    # Just command runner tasks
├── hosts/                       # Per-host system and user configuration
├── packages/                    # Local package definitions
└── secrets/                     # Encrypted secrets managed by sops-nix
```

Host outputs remain top-level (`nixosConfigurations`, `systemConfigs`,
`darwinConfigurations`); they are not generated once per
platform. Shared development outputs use flake-parts `perSystem` for both Linux
architectures and both macOS architectures. Exported packages retain the narrower
matrix: `x86_64-linux`, `aarch64-linux`, `aarch64-darwin`. BrowserOS remains
`x86_64-linux` only.

To add an exported package, edit `flake/packages.nix`; to change development tools
or checks, edit `flake/development.nix`. Host module lists live in `flake/hosts/`,
while actual host settings stay in `hosts/`. Imports are explicit; package helpers
and host modules are not recursively auto-imported. Development tools continue to
use unmodified `legacyPackages`, separate from the exported packages' overlay and
license policy.

## External Flakes

This configuration leverages several external Nix flakes:

| Flake | Purpose |
|-------|---------|
| [nixpkgs](https://github.com/NixOS/nixpkgs) | Main Nix package repository |
| [flake-parts](https://flake.parts/) | Modular flake outputs and per-platform development configuration |
| [home-manager](https://github.com/nix-community/home-manager) | User environment management |
| [sops-nix](https://github.com/Mic92/sops-nix) | Secret management with SOPS |
| [nix-ld](https://github.com/Mic92/nix-ld) | Run unpatched dynamic binaries |
| [llm-agents](https://github.com/numtide/llm-agents.nix) | LLM agents related packages |
| [minifluxng](https://git.sr.ht/~bwolf/miniflux.nix) | Miniflux RSS reader service |

## Features

- **System Services**: OpenSSH, PostgreSQL, Docker, Syncthing, Samba, qBittorrent, Miniflux, Node-RED, Tailscale, FRP client, Xray
- **Development Tools**: Fish shell, Neovim, Tmux, various CLI tools
- **Secret Management**: All sensitive data encrypted with sops-nix
- **Home Manager**: User-level configuration and systemd services

## Building

Use a shared command with a configuration name from `flake.nix`:

```bash
sudo just build-nixos home-nixos
sudo just build-nixos zhb-nixos
just build-devbox
just build-vps
just build-system-manager mido
just build-darwin gkzhb-MBP
```

Despite the historical `build-*` names, these commands **build and activate**
with `switch`. System Manager requests sudo itself; NixOS retains the existing
caller-provided sudo behavior. All commands use this repository as the flake
source, without requiring a symlink at `/etc/nixos`. Home Manager on `devbox`
and `gkzhb-vps` is built and activated by System Manager. Use `just build-devbox`
or `just build-vps`; the VPS no longer exposes a standalone `homeConfigurations.zhb`
output. Darwin also updates its integrated Home Manager configuration.

The host shortcuts pass `zhanghaibin.zhb` or `zhb` to the shared System Manager
recipe and check `home-manager-<user>.service` after a successful switch. An
inactive, failed or missing service makes the command fail and prints its status
and the last 80 journal lines from the current boot. System Manager can otherwise
report finished jobs even when Home Manager activation fails.

The read-only checker is reusable on any systemd host with system-level Home
Manager units (not standalone Home Manager or nix-darwin):

```bash
just check-home-manager alice bob
# Pass users explicitly for any host:
just build-system-manager other-host alice bob
# Use the script without Just:
sh scripts/check-home-manager.sh alice bob
```

The checker examines `home-manager-<user>.service` for every supplied user; it
does not start services or activate configurations. Missing journal permissions
may limit diagnostics but never turn a failed check into success. Calling the
shared System Manager recipe without usernames skips this check, not activation.

Flake commands explicitly accept this repository's `nixConfig` (including its
substituters and trusted public keys) for each invocation. Review `flake.nix`
before running these commands; no global Nix trust setting is changed. The
CLI spellings differ, as verified against the locked inputs and installed tools:

| CLI | Supported spelling |
| --- | --- |
| `nix` (`build`, `develop`, `flake update/check`, `fmt`) | `--accept-flake-config` |
| `nixos-rebuild` (locked nixos-rebuild-ng) | `--accept-flake-config` |
| `home-manager` | `--option accept-flake-config true` |
| `darwin-rebuild` | `--option accept-flake-config true` |
| `system-manager` | `--nix-option accept-flake-config true` |

Home Manager, Darwin and System Manager do not directly recognize
`--accept-flake-config`; their supported options forward the equivalent Nix
setting. Legacy shortcuts inherit these arguments from the shared commands.

Existing shortcuts remain available and delegate to the shared commands:

| Existing command | Equivalent shared command |
| --- | --- |
| `just build` (also the default recipe) | `just build-nixos home-nixos` |
| `just build-zhb` | `just build-nixos zhb-nixos` |
| `just build-devbox` | `just build-system-manager devbox zhanghaibin.zhb` |
| `just build-vps` | `just build-system-manager gkzhb-vps zhb` |
| `just build-mido` | `just build-system-manager mido` |
| `just build-home <user>` | `just build-home-manager <user>` |
| `just build-darwin` | `just build-darwin gkzhb-MBP` |

The standalone Home Manager recipes remain available for future
`homeConfigurations` entries; this flake currently exports none.

For packages or checks **without activation**, use
`just build-package <target> [flags...]`, for example
`just build-package knots --no-link`. `build-aoci-code` uses this shared entry
point while keeping its invocation-local license permission.

Run the command-routing regression tests without building or activating systems:

```bash
just test-justfile
```

Check host names and the per-platform output support matrix without building or
activating systems:

```bash
nix eval --accept-flake-config --impure --json --expr \
  'import ./scripts/tests/flake-output-shape.nix { flakeRef = toString ./.; }'
```

## zhb-nixos: PICO Connect over Wi-Fi

Use a PICO headset that supports PICO Connect (not a Meta Quest). After
`sudo just build-zhb`, launch `pico-connect-gui` from your desktop session.
The GUI starts the streaming server; keep it open while streaming.

1. In **Streaming → Host**, turn off **USB connection** and click **Apply and
   restart**. Use the default TCP port `56137`.
2. For VR, open the **SteamVR** page and click **Install** under **Install and
   register driver**, then restart SteamVR if it was already running. If ALVR
   is still registered, disable its add-on in SteamVR while using PICO.
3. Put the PC and headset on the same local network (prefer 5 GHz or 6 GHz
   Wi-Fi for the headset). In the headset's PICO Connect app, turn off
   **Private Access** (same-account-only access), select `zhb-nixos (Linux)`,
   and choose SteamVR or desktop streaming.

The host's existing IPv4 LAN firewall exception covers TCP `56137` and UDP
`5353`, `61375`, `61537`, and `61735`. No router port forwarding, USB rules,
or KWin DP-VR patch are needed. If the host does not show up, check that the
headset is not on a guest network with client isolation.

## zhb-nixos: Measure headset-to-PC Wi-Fi speed

Run `speed-test-rs` on the PC only while testing. Bind HTTP to the PC’s
current LAN address, for example:

```bash
speed-test-rs --listen 192.168.3.164:8080 --no-history --no-presence
```

On the headset, open `http://192.168.3.164:8080` in its browser and press
**Start**. If the PC’s IP changes, use the new IPv4 address from
`ip -br -4 addr show wlp4s0`. **Download** measures PC → headset (the main
video direction); compare it with **loaded latency** and jitter. WebRTC
packet loss uses UDP `3478` and requires browser support. No extra firewall
rules or router port forwarding are needed. Press Ctrl+C on the PC to stop.

## mido: PicoClaw and ZeroClaw

Both packages come from the pinned `numtide/llm-agents.nix` input. The
`picoclaw-gateway.service` still uses `~/.picoclaw/config.json`
(`127.0.0.1:18790` on mido). Before switching PicoClaw from the previous
Sipeed build to the Numtide-packaged fork, back up `~/.picoclaw` locally
(including credentials and channel state). Do not commit the backup.

The separate `zeroclaw.service` listens on `127.0.0.1:42617`. It starts only
after `~/.zeroclaw/config.toml` exists. Use `zeroclaw quickstart` as `user`
to set up a provider and an agent. Keep WeChat and Matrix on PicoClaw unless
you configure independent channel accounts for ZeroClaw. Do not copy
credentials into the flake or run `zeroclaw service install`: System Manager
owns the unit.

```bash
just build-mido                         # installs both CLIs; switches PicoClaw
zeroclaw quickstart                     # skip if ZeroClaw is configured already
sudo systemctl start zeroclaw.service   # start after first-time setup
systemctl is-active picoclaw-gateway.service zeroclaw.service
```

## gkzhb-vps: CoreDNS for the Tailnet

[`hosts/gkzhb-vps/modules/coredns.nix`](hosts/gkzhb-vps/modules/coredns.nix)
serves the internal zone `h.gkzhb.top` with the `home`, `mido`, and `zhb`
records from home-nixos, including their wildcard subdomains. CoreDNS listens
on `127.0.0.1` and the VPS’s Tailscale address `100.64.0.10` on TCP and UDP
port 53. It does not provide recursive DNS, use the public interface, replace
systemd-resolved, or update Cloudflare records.

```sh
just build-vps  # switches the entire VPS configuration; requests sudo
systemctl is-active coredns.service
bash scripts/tests/test-vps-coredns.sh
```

To use it automatically on Tailnet clients, configure `100.64.0.10` as a
Tailscale restricted nameserver for `h.gkzhb.top` only. Ensure the Tailnet
policy permits those clients to reach the VPS on TCP and UDP port 53. Neither
setting is changed by this repository.

## gkzhb-vps: ntfy notifications

[`hosts/gkzhb-vps/modules/ntfy.nix`](hosts/gkzhb-vps/modules/ntfy.nix) runs
`ntfy.service` as a system service. It listens only on `127.0.0.1:2586`, denies
anonymous publish/subscribe, disables signup, and stores users and cached
messages in `/var/lib/ntfy`. The system service runs as `zhb`, who can manage
users, topic permissions and tokens with the local CLI without sudo. Server
settings live in the Nix module; `/etc/ntfy/server.yml` is generated. The
[Nix-managed HTTPS vhost](#gkzhb-vps-nginx-site-ownership) proxies
`ntfy.gkzhb.top` to `http://127.0.0.1:2586`. It overwrites `X-Forwarded-For`
and disables buffering for streaming subscriptions. The old upstream’s
accounts, tokens, and messages are not migrated.

```sh
just build-vps  # switches the entire VPS configuration; requests sudo
systemctl is-active ntfy.service
curl --fail http://127.0.0.1:2586/v1/health
ntfy user add --role=admin <username>  # run as zhb after the first start
ntfy user list
ntfy access --help
ntfy token --help
```

The CLI prompts for the password; don't put it on the command line. For remote
access, forward the loopback port with
`ssh -N -L 2586:127.0.0.1:2586 zhb@<VPS>` and open `http://127.0.0.1:2586`.

## gkzhb-vps: Nginx site ownership

Nix renders New API, ntfy, and Magpie from `hosts/gkzhb-vps/nginx/` and loads
those vhosts directly from the Nix store. Do not copy them into `/etc/nginx`.
The generated configuration separately includes `/etc/nginx/legacy.d/*.conf`
for hand-managed vhosts. The old `/etc/nginx/conf.d/` is no longer included;
keep it during migration so rolling back to the previous system generation
restores the previous routing. Keep existing certificate files under
`/etc/letsencrypt/`; the managed vhosts do not use `/etc/nginx/cert.conf`.

Before the first switch, ensure `legacy.d` contains the existing site files
with only the `newapi.gkzhb.top`, `ntfy.gkzhb.top`, and `magpie.gkzhb.top` server
blocks removed. On the current VPS this directory was prepared from the live
files without modifying `conf.d`. Apply Nix-managed site changes with
`just build-vps`, then run `sudo systemctl restart nginx` if the master still
shows the previous Nix store config path (`ps -C nginx -o args=`). A reload
re-reads the path the master was started with. For changes to hand-managed
sites, edit `legacy.d` and run `sudo systemctl reload nginx`. After the switch,
check:

```sh
curl -fsS https://newapi.gkzhb.top/api/status
curl -fsS https://ntfy.gkzhb.top/v1/health
curl -sS -o /dev/null -w '%{http_code}\n' https://magpie.gkzhb.top/v1/models  # 401 without a key
```

## System Generation Garbage Collection

`home-nixos` uses a weekly NixOS timer to retain five system generations and
collect unreferenced store paths. See [preview, manual cleanup and activation](docs/home-nixos-gc.md).

System Manager hosts (`gkzhb-vps`, `devbox`, `mido`) use a shared weekly cleanup
module that retains five generations before running Nix garbage collection.
Use `just clean-system-manager [keep]` to prune System Manager generations
(default: five older generations plus the current one), then run store GC.
See [configuration, activation and verification](docs/system-manager-gc.md).

## Devbox Pi Roam

Pi Roam on devbox is a pinned Nix package and Home Manager user service.
Use `just test-pi-roam-service` to test it and `just deploy-pi-roam` to deploy
only that service, without a whole-host switch or Radius enrollment. It listens
on `127.0.0.1:8799`, with host-managed Nginx serving `https://pi.byte.gkzhb.top`;
see [setup, installer analysis and authentication](docs/pi-roam.md).

## Devbox Botmux Fonts

Only the devbox Home Manager configuration declares Nix-backed links in
`~/.botmux/fonts/`. Latin, CJK and emoji font sources and the non-activating
`just test-botmux-fonts` check are described in [Botmux fonts](docs/botmux-fonts.md).
Other hosts and shared dotfiles are unchanged.

## Independent Update Channels

The main `nixpkgs` input supplies the system and ordinary software. The separately
locked `nixpkgs-edge` input supplies fast-moving tools through `pkgs.edge`:

```nix
environment.systemPackages = with pkgs; [
  git                    # Main nixpkgs
  edge.tuios             # Independently updated nixpkgs-edge
  edge.pi-coding-agent
  edge.deepseek-harness
];
```

Both inputs track `nixos-unstable`, but their revisions in `flake.lock` are
independent. `edge` describes an update policy, not an automatically updated or
guaranteed newest version. It uses the host platform and license policy, without
applying the host overlays to the separate package set. Only explicitly selected
`edge.*` packages (and their dependencies) use this channel. Existing installations
of these tools and their Nix-managed service references use the edge channel;
this does not install all three tools on hosts that did not previously use them.
The devbox/mido `dsh` package and services now use `edge.deepseek-harness` rather
than `llm-agents.dsh`. Other `llm-agents` packages retain their existing policy.

```bash
just update-edge # Update only nixpkgs-edge
just update-nix  # Update the main nixpkgs and related system modules
just update      # Update ALL inputs, including both channels
```

Verify package provenance and Nix-managed service references without activation
(run with each section: `nixos`, `system-manager`, `darwin`, `home`):

```bash
nix eval --accept-flake-config --impure --json --expr \
  'import ./scripts/tests/edge-packages.nix { flakeRef = toString ./.; section = "nixos"; }'
```

Updating the lock does not activate anything. Afterwards, use the appropriate
`build-*` command above to build and activate the changed configuration. Commit
`flake.lock` to preserve the chosen versions; update channels are a manual policy,
not a scheduled updater. Separate channels may download additional runtime
libraries and consume more disk space.

For new host configurations, reuse `edge-overlay` from `flake/overlays.nix`.
NixOS, nix-darwin and standalone Home Manager use `nixpkgs.overlays`; System
Manager must pass it through `makeSystemConfig { overlays = [ edge-overlay ]; }`.
Its module-level overlay option recursively merges function results, which is
not suitable for an overlay exposing a complete second nixpkgs package set.

## Editable Dotfiles

`dotfiles/` is an independent checkout of `git@github.com:gkzhb/dotfiles.git`,
ignored by this repository. Home Manager uses `mkOutOfStoreSymlink` to link
software configurations to that working tree, so edits do not require a rebuild.
The shared module is enabled on the current Mac; other hosts can opt in.

See [the dotfiles guide](docs/dotfiles.md) for cloning, path overrides, mappings,
first-activation backups, and separate Git workflows. Existing HOME files are
not overwritten automatically.

## Formatting and Git Hooks

Nix files are formatted with `treefmt-nix` using `nixfmt`.

```bash
just format       # format all configured files
just check-format # verify formatting with nix flake check
just install-hooks
```

`just install-hooks` enters the development shell and installs the generated
pre-commit hook. On every commit, it formats staged `*.nix` files and runs
`git add` for those files, so their formatted content is included in the same
commit. The generated `.pre-commit-config.yaml` is ignored by Git.

## License

MIT License - see [LICENSE](LICENSE) file for details.

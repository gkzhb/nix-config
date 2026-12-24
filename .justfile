# Compatibility default: activate home-nixos (run with sudo as before).
build: (build-nixos "home-nixos")

# Build and activate a NixOS configuration from this repository.
[positional-arguments]
build-nixos host:
    nixos-rebuild switch --flake ".#$1" --accept-flake-config

# Build and activate; optionally check the supplied Home Manager users.
[positional-arguments]
build-system-manager host *users:
    #!/bin/sh
    set -eu
    host="$1"; shift
    system-manager switch --flake ".#$host" --sudo --nix-option accept-flake-config true
    if [ "$#" -gt 0 ]; then
        sh scripts/check-home-manager.sh "$@"
    fi

# Check system-level Home Manager services on this host without activation.
[positional-arguments]
check-home-manager +users:
    sh scripts/check-home-manager.sh "$@"

# Build and activate a standalone Home Manager configuration (user/config key).
[positional-arguments]
build-home-manager host:
    home-manager switch --flake ".#$1" --option accept-flake-config true

# Build and activate nix-darwin, including its integrated Home Manager config.
[positional-arguments]
build-darwin host="gkzhb-MBP":
    darwin-rebuild switch --flake ".#$1" --option accept-flake-config true

# Build a package/check without activation; optional flags are passed to Nix.
[positional-arguments]
build-package target *flags:
    target="$1"; shift; nix build ".#$target" --accept-flake-config -L "$@"

build-zhb: (build-nixos "zhb-nixos")

build-devbox: (build-system-manager "devbox" "zhanghaibin.zhb")

build-vps: (build-system-manager "gkzhb-vps" "zhb")

build-mido: (build-system-manager "mido")

# Keep this many older System Manager generations plus the current one, then run Nix GC.
[positional-arguments]
clean-system-manager keep="5":
    #!/bin/sh
    set -eu
    keep="$1"
    case "$keep" in
        ""|*[!0123456789]*) echo "keep must be a non-negative integer" >&2; exit 2 ;;
    esac
    # Strip leading zeros before shell arithmetic (which otherwise treats them as octal).
    keep=${keep#"${keep%%[!0]*}"}
    keep=${keep:-0}
    if ! [ "$keep" -le 2147483646 ] 2>/dev/null; then
        echo "keep must not exceed 2147483646" >&2
        exit 2
    fi
    nix_env=$(command -v nix-env)
    nix_store=$(command -v nix-store)
    sudo -- "$nix_env" --profile /nix/var/nix/profiles/system-manager-profiles/system-manager --delete-generations "+$((keep + 1))"
    exec sudo -- "$nix_store" --gc

build-home user: (build-home-manager user)

# FSL-1.1-MIT is non-free; permission applies only to this invocation.
build-aoci-code:
    NIXPKGS_ALLOW_UNFREE=1 {{ quote(just_executable()) }} --justfile {{ quote(justfile()) }} build-package aoci-code --impure

# Fast-forward nix-config, then sync its separate dotfiles checkout.
pull: && update-dotfiles
    git pull --ff-only --no-rebase

# Clone the editable dotfiles checkout, or fast-forward its current branch.
update-dotfiles:
    #!/bin/sh
    set -eu
    if [ ! -e dotfiles ] && [ ! -L dotfiles ]; then
        git clone git@github.com:gkzhb/dotfiles.git dotfiles
    elif [ -d dotfiles ] && { [ -d dotfiles/.git ] || [ -f dotfiles/.git ]; }; then
        git -C dotfiles pull --ff-only --no-rebase
    else
        echo "dotfiles exists but is not a Git checkout; refusing to overwrite it." >&2
        exit 1
    fi

# update flake and package versions
# need to rebuild after running this
update:
    nix flake update --accept-flake-config

# Update only the independently locked fast-moving package channel.
update-edge:
    nix flake update --accept-flake-config nixpkgs-edge

# Update only the official Magpie release input; activation remains explicit.
update-magpie:
    nix flake update --accept-flake-config magpie-releases

update-nix:
    nix flake update --accept-flake-config nixpkgs nix-ld sops-nix home-manager nix-darwin system-manager

create-age-key:
    mkdir -p ~/.config/sops/age
    age-keygen -o ~/.config/sops/age/keys.txt

# update secrets file after adding new hosts in .sops.yaml
update-secrets:
    sops updatekeys secrets/db.yaml

edit-secrets:
    sops secrets/db.yaml

# Test command routing with fake tools; no builds or system activation.
test-justfile:
    python3 scripts/tests/test-justfile.py

# Test scoped user-unit adoption without real HOME or service changes.
test-home-manager-unit-migration:
    python3 -B scripts/tests/test-migrate-scoped-user-units.py

# Test Pi settings sync and Shepherdr rendering in temporary directories; no activation.
test-pi-settings:
    python3 scripts/tests/test-pi-sync-settings.py
    python3 scripts/tests/test-pi-sync-shepherdr.py

# Evaluate encrypted uv config wiring without decrypting or activating.
test-uv-config:
    nix eval --accept-flake-config --impure --json --file scripts/tests/test-uv-config.nix

# Test Darwin GC ordering with fake tools; never touches real profiles.
test-nix-darwin-gc:
    python3 scripts/tests/test-nix-darwin-gc.py

# Evaluate the certbot timer and test its deploy hook; no renewal or activation.
test-certbot:
    nix eval --accept-flake-config --impure --json --file scripts/tests/test-certbot-service.nix
    python3 -B scripts/tests/test-certbot-deploy.py

# Test cccc-cli Cargo download timeouts without downloading crates or activation.
test-cccc-timeout:
    nix build --accept-flake-config --impure --no-link --file scripts/tests/test-cccc-timeout.nix -L

# Evaluate Magpie package and user service; no activation or credentials.
test-magpie-service:
    nix eval --accept-flake-config --impure --json --file scripts/tests/test-magpie-service.nix

# Evaluate Pi Roam package and unit without activation or credentials.
test-pi-roam-service:
    nix eval --accept-flake-config --impure --json --file scripts/tests/test-pi-roam-service.nix
    python3 -B scripts/tests/test-deploy-pi-roam.py

# Deploy only the Pi Roam user unit; never switches the whole system.
deploy-pi-roam:
    bash scripts/deploy-pi-roam.sh

# Build and activate only the native Itsaplan user units; no whole-system switch.
deploy-itsaplan:
    bash scripts/deploy-itsaplan.sh

# Credentialed, read-only console STS probe on deployed devbox; no secret output.
test-rustfs-console:
    python3 -B scripts/tests/test-rustfs-console.py

# Evaluate native application/database units without activation.
test-itsaplan-service:
    nix eval --accept-flake-config --impure --json --file scripts/tests/test-itsaplan-service.nix
    python3 -B scripts/tests/test-itsaplan-postgres.py
    python3 -B scripts/tests/test-deploy-itsaplan.py

# Evaluate devbox-only Botmux font links; no activation or worker restart.
test-botmux-fonts:
    nix eval --accept-flake-config --impure --json --file scripts/tests/test-botmux-fonts.nix

# Evaluate the shared GC module and timer; no activation or garbage collection.
test-system-manager-gc:
    nix eval --accept-flake-config --impure --json --file scripts/tests/test-system-manager-gc.nix

format:
    nix fmt --accept-flake-config

check-format:
    nix flake check --accept-flake-config

install-hooks:
    nix develop --accept-flake-config --command true

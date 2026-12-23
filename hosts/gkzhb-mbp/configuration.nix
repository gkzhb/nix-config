{
  pkgs,
  self,
  # codebase-memory-mcp,
  ...
}:
{
  # packages installed in system profile
  environment.systemPackages = with pkgs; [
    # shell tools
    tmux
    fish
    zoxide
    yazi
    htop
    btop
    zenith
    neovim
    fzf
    fd
    ripgrep
    television
    mosh
    edge.tuios
    ncdu

    # devtools
    just
    tree-sitter
    nil
    nixfmt
    git
    git-lfs
    uv
    # ty
    ruff
    nodejs
    bun
    deno
    thrift-ls
    optnix
    fmd
    knots
    cccc-cli
    aoci-code

    # Encrypted configuration management (GoDNS is installed by godns.nix)
    sops
    age

    # proxy
    xray
    # v2raya # not supported

    # todo cli tools
    taskwarrior3
    timewarrior
    taskwarrior-tui
    # codebase-memory-mcp.packages.${pkgs.system}.default

    # ai related
    beads
    herdr
    edge.pi-coding-agent
    # llama-cpp
  ];

  # Auto upgrade nix package and the daemon service.
  nix = {
    enable = true;
    package = pkgs.nix;
    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      trusted-users = [
        "root"
        "bytedance"
      ];
    };
  };

  # Enable alternative shell support in nix-darwin.
  programs.fish.enable = true;

  # Set Git commit hash for darwin-version.
  system.configurationRevision = self.rev or self.dirtyRev or null;

  # Used for backwards compatibility, please read the changelog before changing.
  # $ darwin-rebuild changelog
  system.stateVersion = 6;

  # Fix nixbld group GID mismatch
  ids.gids.nixbld = 30000;

  # The platform the configuration will be used on.
  nixpkgs.hostPlatform = "aarch64-darwin";
  # AOCI-CODE is source-available under FSL-1.1-MIT.
  nixpkgs.config.allowUnfreePredicate = pkg: pkgs.lib.getName pkg == "aoci-code";

  security.pam.services.sudo_local.touchIdAuth = true;

  users.users.bytedance = {
    name = "bytedance";
    home = "/Users/bytedance";
  };

  imports = [
    ./services.nix
    ./garbage-collection.nix
    ./godns.nix
    (import ../../modules/sops/common-user-secrets.nix { user = "bytedance"; })
  ];
}

{ pkgs, ... }:

{
  config = {
    system-manager.allowAnyDistro = true;
    services.system-manager-gc.enable = true;
    nixpkgs.hostPlatform = "x86_64-linux";

    nix = {
      enable = true;
      package = pkgs.nix;
      distributedBuilds = true;
      settings = {
        builders = [ "ssh-ng://zhb-nixos x86_64-linux" ];
        max-jobs = 0;
        http-connections = 4;
        max-substitution-jobs = 4;
        builders-use-substitutes = true;
        extra-substituters = "https://cache.numtide.com";
        extra-trusted-public-keys = "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g=";
        experimental-features = [
          "nix-command"
          "flakes"
        ];
        trusted-users = [
          "zhb"
        ];
      };
    };

    users = {
      groups.nginx = { };
      groups.zhb.gid = 1003;

      users.nginx = {
        isSystemUser = true;
        group = "nginx";
      };

      # Provide identity metadata without taking over the host-managed account.
      users.zhb = {
        enable = false;
        isNormalUser = true;
        uid = 1002;
        group = "zhb";
        home = "/home/zhb";
        createHome = false;
      };
    };

    home-manager = {
      useGlobalPkgs = true;
      # Keep the existing ~/.nix-profile and Home Manager generation profile.
      useUserPackages = false;
      enableLegacyProfileManagement = true;
      startAsUserService = false;
      # Preserve existing dotfiles on the first activation.
      backupFileExtension = "before-home-manager";
      users.zhb = ../user.nix;
    };

    environment.systemPackages = with pkgs; [
      system-manager
      git
      fish
      mosh
      tmux
      just
      tree-sitter
      btop
      zenith
      fzf
      fd
      neovim
      yazi
      zoxide
      ripgrep
      uv
      ty
      ruff
      bun
      xray
      nil
      nixfmt
      thrift-ls

      # ai related
      edge.tuios
      edge.pi-coding-agent

      # Secret management CLI tools
      sops
      age

      # server services
      tailscale
      tailscale.derper
      frp
    ];

    # logrotate config for xray logs
    environment.etc."logrotate.d/xray".text = ''
      /var/log/xray/*.log {
          daily
          rotate 7
          missingok
          notifempty
          compress
          delaycompress
          copytruncate
      }
    '';

    services = {
      nginx = {
        enable = true;

        recommendedProxySettings = true;
        recommendedTlsSettings = true;
        recommendedGzipSettings = true;

        appendHttpConfig = ''
          include /etc/nginx/conf.d/*.conf;
        '';
      };
    };

  };
}

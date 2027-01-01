# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).

{
  config,
  lib,
  pkgs,
  ...
}:

let
  certDomain = "zhb.h.gkzhb.top";
  piRoamHost = "pi.${certDomain}";
  acmeUnit = "acme-order-renew-${certDomain}";
in
{
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./mido-builder.nix
    ./telegraf.nix
    (import ../../modules/sops/common-user-secrets.nix { user = "zhb"; })
  ];

  # The boot activation decrypts sops secrets using an age key under /home.
  fileSystems."/home".neededForBoot = true;

  sops = {
    defaultSopsFile = ../../secrets/zhb_nixos.yaml;
    age = {
      keyFile = "/home/zhb/.config/sops/age/keys.txt";
      generateKey = false;
    };
    secrets."influxdb2/zhb_nixos_token" = {
      sopsFile = ../../secrets/share.yaml;
      mode = "0400";
    };
    secrets."acme/cloudflare-dns-token" = {
      owner = "root";
      restartUnits = [ "${acmeUnit}.service" ];
    };
    secrets."rustfs/access_key" = {
      restartUnits = [ "rustfs.service" ];
    };
    secrets."rustfs/secret_key" = {
      restartUnits = [ "rustfs.service" ];
    };
    templates."rustfs.env" = {
      # Credentials are decrypted at runtime, never copied into the Nix store.
      content = ''
        RUSTFS_ACCESS_KEY=${config.sops.placeholder."rustfs/access_key"}
        RUSTFS_SECRET_KEY=${config.sops.placeholder."rustfs/secret_key"}
      '';
    };
  };

  security.acme = {
    acceptTerms = true;
    certs.${certDomain} = {
      email = "gkzhb98@gmail.com";
      extraDomainNames = [ "*.${certDomain}" ];
      dnsProvider = "cloudflare";
      # The LAN resolver is authoritative for a private h.gkzhb.top zone.
      # ACME must discover the public Cloudflare zone gkzhb.top instead.
      dnsResolver = "1.1.1.1:53";
      group = config.services.nginx.group;
      credentialFiles.CF_DNS_API_TOKEN_FILE = config.sops.secrets."acme/cloudflare-dns-token".path;
    };
  };

  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
      # "configurable-impure-env"
    ];
    trusted-users = [
      "root"
      "zhb"
    ];
  };
  systemd = {
    coredump = {
      enable = true;
      # Keep crash metadata in the journal without writing or processing full cores.
      # Storage=none alone still allows temporary core files for stack trace analysis.
      settings.Coredump = {
        Storage = "none";
        ProcessSizeMax = 0;
      };
    };
    settings.Manager.DefaultTimeoutStopSec = "25s";
    user.settings.Manager.DefaultTimeoutStopSec = "15s";
    services = {
      # By default NixOS decrypts secrets in setupSecrets before services run.
      # Only depend on the unit when sops-nix uses systemd activation.
      home-manager-zhb = lib.mkIf config.sops.useSystemdActivation {
        after = [ "sops-install-secrets.service" ];
        requires = [ "sops-install-secrets.service" ];
      };
      ${acmeUnit} = {
        # Let’s Encrypt is reachable through the local proxy on this host.
        environment.HTTPS_PROXY = "http://127.0.0.1:10881";
        wants = [ "v2raya.service" ];
        after = [
          "v2raya.service"
        ]
        ++ lib.optional config.sops.useSystemdActivation "sops-install-secrets.service";
        requires = lib.optional config.sops.useSystemdActivation "sops-install-secrets.service";
      };
      rustfs.unitConfig.RequiresMountsFor = [ "/data/rustfs" ];
      # use local athens
      nix-daemon.environment = {
        # GOPROXY = "http://localhost:8333,direct";
        http_proxy = "http://localhost:10881";
        https_proxy = "http://localhost:10881";
        no_proxy = "localhost,127.0.0.1,192.168.0.0/16,100.64.0.0/10";
      };
      v2raya = {
        # Preserve full transparent-proxy support and the existing /etc/v2raya state.
        # Lite mode can run unprivileged, but is not a drop-in replacement.
        path = [ pkgs.kmod ];
        environment.V2RAYA_V2RAY_ASSETSDIR = "/run/v2raya/assets";
        preStart = ''
          # Seed writable assets on every start. No boot-time download is needed,
          # and v2rayA can still update data without trying to write to the store.
          install -d -m 0755 /run/v2raya/assets
          install -m 0644 ${pkgs.v2ray-rules-dat}/share/v2ray/{geoip,geosite}.dat /run/v2raya/assets/
        '';
        serviceConfig = {
          RuntimeDirectory = "v2raya";
          RuntimeDirectoryMode = "0750";
          # The upstream module logs to a root-only file; use journald instead.
          Environment = lib.mkForce [ ];
          RestartSec = "5s";
        };
      };
      # The upstream qBittorrent module hardens the service with ProtectHome=yes
      # and PrivateUsers=true. Both prevent a service using zhb's profile in $HOME
      # from accessing that profile and cause qbittorrent-enhanced to abort at startup.
      qbittorrent.serviceConfig = {
        ProtectHome = lib.mkForce false;
        PrivateUsers = lib.mkForce false;
        # Qt checks /proc/version before validating stale lockfile process names.
        # ProcSubset=pid hides it and can mistake a reused PID for another instance.
        ProcSubset = lib.mkForce "all";
        # Qt's single-instance communication uses a Unix-domain socket.
        RestrictAddressFamilies = lib.mkAfter [ "AF_UNIX" ];
      };
    };
  };
  programs = {
    nix-ld.dev = {
      enable = true;
      libraries = with pkgs; [
        stdenv.cc.cc.lib
        zlib
        musl
      ];
    };
    fish = {
      enable = true;
    };
    direnv = {
      enable = true;
    };
    tmux = {
      enable = true;
    };
    neovim = {
      enable = true;
    };
    mosh.enable = true;
    yazi.enable = true;
    npm = {
      enable = true;
      npmrc = ''
        registry=https://registry.npmmirror.com
      '';
    };
    vscode = {
      enable = true;
    };
    localsend.enable = true;
    firefox.enable = true;
    steam = {
      enable = true;
      remotePlay.openFirewall = true;
      dedicatedServer.openFirewall = true;
    };
    pico-connect-linux = {
      enable = true;
      # Wi-Fi only. The existing IPv4 LAN exception below already allows discovery and streaming.
      openFirewall = false;
      enableUdevRules = false; # hardware.uinput already covers desktop input.
    };
  };
  services = {
    rustfs = {
      # admin console port 9001, s3 api port 9000
      enable = true;
      settings = {
        RUSTFS_VOLUMES = "/data/rustfs/";
        RUSTFS_CONSOLE_ENABLE = "true";
      };
      environmentFile = config.sops.templates."rustfs.env".path;
    };
    samba = {
      enable = true;
      openFirewall = true;
      settings = {
        global = {
          workgroup = "WORKGROUP";
          "server string" = "zhb-nixos";
          "netbios name" = "zhb-nixos";
          security = "user";
          "server min protocol" = "SMB2_02";
          # Anonymous shares are only available to the LAN, Tailscale, and localhost.
          "hosts allow" = "192.168.0.0/16 100.64.0.0/10 fd7a:115c:a1e0::/48 127.0.0.1 ::1";
          "hosts deny" = "ALL";
          "guest account" = "zhb";
          "map to guest" = "Bad User";
          "load printers" = "no";
          "disable spoolss" = "yes";
        };
        game-videos = {
          path = "/data/Archives/Windows/game-videos";
          browseable = "yes";
          "guest ok" = "yes";
          "guest only" = "yes";
          "read only" = "yes";
          # Do not expose targets of symlinks inside the shared directory.
          "follow symlinks" = "no";
        };
        Downloads = {
          path = "/data/Downloads";
          browseable = "yes";
          "guest ok" = "yes";
          "guest only" = "yes";
          "read only" = "yes";
          "follow symlinks" = "no";
        };
        Videos = {
          path = "/data/Videos";
          browseable = "yes";
          "guest ok" = "yes";
          "guest only" = "yes";
          "read only" = "yes";
          "follow symlinks" = "no";
        };
      };
    };
    samba-wsdd = {
      enable = true;
      openFirewall = true;
      interface = "wlp4s0";
    };

    comfyui = {
      enable = false;
      gpuSupport = "cuda";
      # RTX 2070 (Turing): avoid compiling CUDA dependencies for other GPUs.
      # cudaCapabilities = [ "7.5" ];
      enableManager = true;
      listenAddress = "0.0.0.0";
      port = 8188;
      openFirewall = true;
      dataDir = "/data/comfyui";
      user = "zhb";
      group = "users";
      createUser = false;
    };

    tailscale.enable = true;
    nginx = {
      enable = true;
      virtualHosts =
        let
          listenAddresses = [
            "0.0.0.0"
            "[::]"
          ];
          privateLogs = ''
            # Sign-in and invite URLs can carry credentials.
            access_log off;
            error_log /dev/null;
            if ($host != ${piRoamHost}) { return 404; }
          '';
        in
        {
          pi-roam-http = {
            serverName = piRoamHost;
            inherit listenAddresses;
            extraConfig = privateLogs + ''
              return 301 https://${piRoamHost}$request_uri;
            '';
          };
          ${piRoamHost} = {
            inherit listenAddresses;
            onlySSL = true;
            useACMEHost = certDomain;
            extraConfig = privateLogs + ''
              client_max_body_size 100m;
            '';
            locations."/" = {
              proxyPass = "http://127.0.0.1:8799";
              proxyWebsockets = true;
              recommendedProxySettings = false;
              extraConfig = ''
                proxy_set_header Host $host;
                proxy_set_header X-Real-IP $remote_addr;
                proxy_set_header X-Forwarded-For $remote_addr;
                proxy_set_header X-Forwarded-Proto $scheme;
                proxy_buffering off;
                proxy_read_timeout 3600s;
                proxy_send_timeout 300s;
              '';
            };
          };
        };
    };
    fail2ban = {
      enable = true;
      jails.sshd.settings = {
        # Count failed public-key authentication attempts across connections.
        filter = "sshd[publickey=any]";
        findtime = "10m";
        maxretry = 5;
        bantime = "10m";
      };
    };
    openssh = {
      enable = true;
      settings = {
        PermitRootLogin = "no";
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PubkeyAuthentication = true;
        AuthenticationMethods = "publickey";
        MaxAuthTries = 5;
        # Let fail2ban enforce the rolling window without earlier sshd penalties.
        PerSourcePenalties = "no";
        AllowUsers = [ "zhb" ];
      };
    };

    v2raya = {
      enable = true;
      cliPackage = pkgs.xray;
    };
    qbittorrent = {
      enable = true;
      webuiPort = 8068;
      # package = pkgs.qbittorrent-enhanced;
      user = "zhb";
      group = "users";
      # Keep the existing per-user qBittorrent state in $HOME.
      profileDir = "/home/zhb/.local/share/qBittorrent";
      serverConfig = {
        BitTorrent.Session.DefaultSavePath = "/data/Downloads/qbittorrent";
        LegalNotice.Accepted = true;
        Preferences.WebUI = {
          Username = "admin";
          Password_PBKDF2 = "@ByteArray(J69OTlcJFjK7m+YGmegPLw==:HYSdVgUgcU8HpyyLAHpp4a6IpeJKOsATZR3vK7bOCT9JJT/oFKqjfgms8pWWoRzkU1LbiEcPWJOGNrUISkh1RQ==)";
        };
      };
      openFirewall = true;
    };
  };

  networking.hostName = "zhb-nixos"; # Define your hostname.
  # networking.wireless.enable = true;  # Enables wireless support via wpa_supplicant.

  # Configure network proxy if necessary
  # networking.proxy.default = "http://user:password@proxy:port/";
  # networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";

  # Enable networking
  networking.networkmanager.enable = true;

  # Set your time zone.
  time.timeZone = "Asia/Shanghai";

  # Select internationalisation properties.
  i18n = {
    defaultLocale = "zh_CN.UTF-8";
    extraLocaleSettings = {
      LC_ADDRESS = "zh_CN.UTF-8";
      LC_IDENTIFICATION = "zh_CN.UTF-8";
      LC_MEASUREMENT = "zh_CN.UTF-8";
      LC_MONETARY = "zh_CN.UTF-8";
      LC_NAME = "zh_CN.UTF-8";
      LC_NUMERIC = "zh_CN.UTF-8";
      LC_PAPER = "zh_CN.UTF-8";
      LC_TELEPHONE = "zh_CN.UTF-8";
      LC_TIME = "zh_CN.UTF-8";
    };

    inputMethod = {
      type = "fcitx5";
      enable = true;
      fcitx5 = {
        waylandFrontend = true;
        addons = with pkgs; [
          fcitx5-rime
        ];
      };
    };
  };

  fonts = {
    packages = with pkgs; [
      noto-fonts
      noto-fonts-cjk-sans
      noto-fonts-cjk-serif
      noto-fonts-color-emoji

      # nerd fonts
      nerd-fonts.fira-code
      nerd-fonts.droid-sans-mono
    ];
    # fontconfig.defaultFonts = {
    #   sansSerif = [
    #     "Noto Sans CJK SC"
    #     "Noto Sans"
    #   ];
    #   serif = [
    #     "Noto Serif CJK SC"
    #     "Noto Serif"
    #   ];
    #   monospace = [
    #     "Noto Sans Mono CJK SC"
    #     "Noto Sans Mono"
    #   ];
    #   emoji = [ "Noto Color Emoji" ];
    # };
  };

  # Enable the X11 windowing system.
  # You can disable this if you're only using the Wayland session.
  services.xserver.enable = true;

  # Use the proprietary NVIDIA driver for the TU106 GPU rather than nouveau.
  # Kernel modesetting is required for a reliable Plasma Wayland session.
  services.xserver.videoDrivers = [ "nvidia" ];

  # Start the physical Plasma Wayland session at boot for KRDP sharing.
  services.displayManager = {
    sddm.enable = true;
    defaultSession = "plasma";
    autoLogin = {
      enable = true;
      user = "zhb";
    };
  };
  services.desktopManager.plasma6.enable = true;

  # Configure keymap in X11
  services.xserver.xkb = {
    layout = "cn";
    variant = "";
  };

  # Enable CUPS to print documents.
  services.printing.enable = true;

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    # If you want to use JACK applications, uncomment this
    #jack.enable = true;

    # use the example session manager (no others are packaged yet so this is enabled by default,
    # no need to redefine it in your config for now)
    #media-session.enable = true;
  };

  # Enable touchpad support (enabled default in most desktopManager).
  # services.xserver.libinput.enable = true;

  hardware.uinput.enable = true;

  # Define user accounts
  users.users."zhb" = {
    isNormalUser = true;
    description = "zhb";
    shell = pkgs.fish;
    extraGroups = [
      "networkmanager"
      "wheel"
      "uinput"
    ];
    packages = with pkgs; [
      kdePackages.kate
      #  thunderbird
    ];
  };

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;
  # Explicitly accepted Ventoy's binary-blob security and licensing risks.
  nixpkgs.config.permittedInsecurePackages = [
    "ventoy-qt5-1.1.17"
  ];

  environment.systemPackages = with pkgs; [
    ntfs3g
    # (ventoy.override { defaultGuiType = "qt5"; })
    p7zip # provides 7z
    unrar # supports extracting RAR archives
    pciutils
    usbutils
    android-tools # provides adb for Android device debugging and USB connections
    smartmontools
    appimage-run
    ffmpeg
    aria2

    # manage secrets
    age
    sops

    python3
    python314Packages.huggingface-hub
    bun
    nodejs
    pnpm
    neovim
    winc
    git
    fish
    btop
    zenith
    tmux
    curl
    jq
    zoxide
    yazi
    fzf
    fd
    ripgrep
    television
    wget
    wl-clipboard # provides wl-copy and wl-paste for Wayland
    just
    optnix
    knots
    cccc-cli
    croc
    speed-test-rs # on-demand browser speed test for the local network

    # AI
    edge.pi-coding-agent
    agent-browser
    herdr
    edge.tuios
    beads
    aoci-code

    # GUI apps
    (vscode-with-extensions.override {
      vscodeExtensions =
        with vscode-extensions;
        [
          alefragnani.project-manager
          jnoortheen.nix-ide
          ms-vscode-remote.remote-ssh
          asvetliakov.vscode-neovim

        ]
        ++ pkgs.vscode-utils.extensionsFromVscodeMarketplace [
        ];
    })
    brave
    helium
    browseros-neo
    kitty
    bitwarden-desktop
    # calibre
    vlc
    mpv
    eden # Nintendo Switch emulator
    kdePackages.kfind
    ghidra
    mangohud
    # Expose the overlay in Heroic's FHS runtime as well as on the host.
    (heroic.override {
      extraPkgs = p: [ p.mangohud ];
    })
    # digikam

    nil
    nixfmt
  ];
  documentation.nixos.enable = false;

  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  # programs.mtr.enable = true;
  # programs.gnupg.agent = {
  #   enable = true;
  #   enableSSHSupport = true;
  # };

  networking.firewall = {
    enable = true;
    allowedTCPPorts = [
      80
      443
    ];
    interfaces.tailscale0.allowedTCPPorts = [ 3080 ];
    # Trust these IPv4 source ranges for all inbound protocols and ports.
    # 100.64.0.0/24 covers only 100.64.0.x, not the full Tailscale /10 range.
    extraCommands = ''
      # Insert the RDP rules ahead of the wider source-range exceptions below.
      iptables -w -I nixos-fw 1 -p tcp --dport 3389 -j DROP
      iptables -w -I nixos-fw 1 -i tailscale0 -s 100.64.0.0/10 -p tcp --dport 3389 -j nixos-fw-accept
      iptables -w -I nixos-fw 1 -i wlp4s0 -s 192.168.3.0/24 -p tcp --dport 3389 -j nixos-fw-accept
      iptables -w -I nixos-fw 1 -i lo -p tcp --dport 3389 -j nixos-fw-accept
      iptables -w -A nixos-fw -s 192.168.0.0/16 -j nixos-fw-accept
      iptables -w -A nixos-fw -s 100.64.0.0/24 -j nixos-fw-accept
    '';
  };

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "26.11"; # Did you read the comment?

}

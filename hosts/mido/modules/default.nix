{ pkgs, lib, ... }:

let
  inherit (pkgs.llm-agents) picoclaw zeroclaw;
  zeroclawConfigDir = "/home/user/.zeroclaw";

  # Keep system services' non-interactive PATH aligned with user tooling.
  servicePath = "PATH=/home/user/.local/share/pnpm/bin:/home/user/.local/bin:/home/user/.bun/bin:/home/user/go/bin:/home/user/scripts:/run/current-system/sw/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin";
in
{
  config = {
    # postmarketOS is Alpine-derived, so it is outside system-manager's
    # supported distro set. This host has systemd as PID 1, which is required
    # by system-manager, but its system integration remains intentionally
    # limited to the global Nix package environment below.
    system-manager.allowAnyDistro = true;
    services.system-manager-gc.enable = true;
    nixpkgs.hostPlatform = "aarch64-linux";

    # AOCI-CODE is source-available under FSL-1.1-MIT.
    nixpkgs.config.allowUnfreePredicate = pkg: lib.getName pkg == "aoci-code";

    nix = {
      enable = true;
      package = pkgs.nix;
      settings = {
        experimental-features = [
          "nix-command"
          "flakes"
        ];
        trusted-users = [
          "user"
          "root"
        ];
        build-dir = /mnt/sd/nix-build;
      };
    };

    # The apk-provided nix-daemon and /etc/nix/nix.conf remain host-managed.
    # Do not set nix.* here: system-manager would otherwise take ownership of
    # host Nix configuration files.

    environment.systemPackages = with pkgs; [
      # Start with small, cache-friendly CLI tools. Add all globally exposed
      # Nix packages here; they appear through /run/system-manager/sw/bin.
      system-manager
      bat
      fd
      fish
      fzf
      just
      neovim
      ripgrep
      tmux
      yazi
      zoxide
      beads
      aoci-code
      mosquitto
      zenith
      htop
      btop

      # dev tools
      gnumake
      mkcert
      git
      ruff
      ty
      optnix
      nil
      nixfmt
      android-tools

      # code-server
      nginx

      # ai
      picoclaw
      zeroclaw
      edge.tuios
      edge.pi-coding-agent
      # edge.deepseek-harness
    ];

    environment.variables = {
      EDITOR = "nvim";
      VISUAL = "nvim";
    };

    # Configure the host-provided journald without managing its service.
    # Persistent and runtime journal storage each have their own 100 MiB cap.
    environment.etc."systemd/journald.conf.d/size.conf" = {
      text = ''
        [Journal]
        SystemMaxUse=100M
        SystemMaxFileSize=10M
        RuntimeMaxUse=100M
        RuntimeMaxFileSize=10M
      '';
      replaceExisting = true;
    };

    # This replaces the apk sample configuration. It listens on every
    # available interface; remote access is anonymous until credentials, ACLs,
    # and TLS are configured here.
    environment.etc."mosquitto/mosquitto.conf" = {
      source = ./mosquitto.conf;
      replaceExisting = true;
    };

    # Nix's nginx package defaults to /var/log/nginx, which is not managed on
    # this Alpine-derived host. Use a self-contained configuration instead.
    environment.etc."nginx/nginx.conf" = {
      text = ''
        worker_processes auto;
        pid /run/nginx/nginx.pid;
        error_log stderr warn;

        events {
          worker_connections 1024;
        }

        http {
          include ${pkgs.nginx}/conf/mime.types;
          default_type application/octet-stream;
          access_log off;
          sendfile on;

          server {
            listen 80 default_server;
            server_name _;
            root ${pkgs.nginx}/html;
            index index.html;
          }

          include /etc/nginx/conf.d/*.conf;
        }
      '';
      replaceExisting = true;
    };

    # System services managed by system-manager.
    systemd = {
      # code-server must run through Nix's glibc Node on this Alpine-derived
      # host. LIBC=glibc prevents node-gyp-build from selecting argon2's musl
      # prebuild solely because /etc/alpine-release exists.
      services = {
        # code-server = {
        #   description = "code-server for user";
        #   wantedBy = [ "system-manager.target" ];
        #   after = [ "network.target" ];
        #   serviceConfig = {
        #     User = "user";
        #     Group = "user";
        #     WorkingDirectory = "/home/user";
        #     Environment = [
        #       "HOME=/home/user"
        #       "LIBC=glibc"
        #       servicePath
        #     ];
        #     ExecStart = "${pkgs.code-server}/bin/code-server --disable-telemetry --disable-update-check";
        #     Restart = "on-failure";
        #     RestartSec = "5s";
        #   };
        # };

        node-red = {
          description = "Node-RED for user";
          wantedBy = [ "system-manager.target" ];
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          unitConfig.RequiresMountsFor = "/mnt/sd/apps/node-red";
          serviceConfig = {
            User = "user";
            Group = "user";
            WorkingDirectory = "/mnt/sd/apps/node-red";
            Environment = [
              "HOME=/home/user"
              # Snapshot of mido's interactive PATH; systemd does not inherit it.
              "PATH=/home/user/.pi/agent/bin:/run/current-system/sw/bin:/home/user/.local/share/pnpm/bin:/home/user/scripts:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
            ];
            ExecStart = "/usr/bin/npm run start";
            Restart = "on-failure";
            RestartSec = "5s";
          };
        };

        # Runtime config and WeChat credentials stay outside the Nix store.
        picoclaw-gateway = {
          description = "PicoClaw gateway for user";
          wantedBy = [ "system-manager.target" ];
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          unitConfig.ConditionPathExists = "/home/user/.picoclaw/config.json";
          serviceConfig = {
            User = "user";
            Group = "user";
            WorkingDirectory = "/home/user";
            Environment = [
              "HOME=/home/user"
              servicePath
            ];
            ExecStart = "${picoclaw}/bin/picoclaw gateway --host 127.0.0.1";
            Restart = "on-failure";
            RestartSec = "5s";
            UMask = "0077";
          };
        };

        # Independent from PicoClaw: no shared config or channel credentials.
        zeroclaw = {
          description = "ZeroClaw daemon for user";
          wantedBy = [ "system-manager.target" ];
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          unitConfig.ConditionPathExists = "${zeroclawConfigDir}/config.toml";
          serviceConfig = {
            User = "user";
            Group = "user";
            WorkingDirectory = "/home/user";
            Environment = [
              "HOME=/home/user"
              "ZEROCLAW_CONFIG_DIR=${zeroclawConfigDir}"
              servicePath
            ];
            ExecStart = "${zeroclaw}/bin/zeroclaw daemon --host 127.0.0.1 --port 42617";
            Restart = "on-failure";
            RestartSec = "5s";
            UMask = "0077";
          };
        };

        # dsh-web = {
        #   description = "DeepSeek Harness web service for user";
        #   wantedBy = [ "system-manager.target" ];
        #   wants = [ "network-online.target" ];
        #   after = [ "network-online.target" ];
        #   serviceConfig = {
        #     User = "user";
        #     Group = "user";
        #     WorkingDirectory = "/home/user";
        #     Environment = [
        #       "HOME=/home/user"
        #       servicePath
        #     ];
        #     ExecStart = "${pkgs.edge.deepseek-harness}/bin/dsh web --port 3080 --host 127.0.0.1 --trusted-host mido.h.gkzhb.top --no-open";
        #     Restart = "on-failure";
        #     RestartSec = "5s";
        #   };
        # };

        # The declaratively managed configuration serves nginx's bundled
        # static site on port 80 and logs errors to journald. Keep nginx in
        # the foreground for systemd and give it a writable PID directory.
        nginx = {
          description = "Nginx web server";
          wantedBy = [ "system-manager.target" ];
          after = [ "network.target" ];
          serviceConfig = {
            ExecStart = "${pkgs.nginx}/bin/nginx -c /etc/nginx/nginx.conf -g 'daemon off;'";
            ExecReload = "${pkgs.nginx}/bin/nginx -c /etc/nginx/nginx.conf -s reload";
            RuntimeDirectory = "nginx";
            RuntimeDirectoryMode = "0755";
            Restart = "on-failure";
            RestartSec = "5s";
          };
        };

        # Tuya applications are maintained as user-owned scripts. Their setup
        # steps and long-running processes stay in those scripts; systemd
        # provides lifecycle management and the same runtime environment as
        # code-server.
        pi-web = {
          description = "pi-web service for user";
          wantedBy = [ "system-manager.target" ];
          after = [ "network.target" ];
          serviceConfig = {
            User = "user";
            Group = "user";
            WorkingDirectory = "/home/user";
            Environment = [
              "HOME=/home/user"
              servicePath
            ];
            ExecStart = "/home/user/scripts/services/pi-web.fish";
            Restart = "on-failure";
            RestartSec = "5s";
          };
        };

        tuya-api = {
          description = "Tuya API service for user";
          wantedBy = [ "system-manager.target" ];
          requires = [ "mosquitto.service" ];
          after = [
            "network.target"
            "mosquitto.service"
          ];
          serviceConfig = {
            User = "user";
            Group = "user";
            WorkingDirectory = "/home/user/gitrep/tuya-controller-prod";
            Environment = [
              "HOME=/home/user"
              servicePath
            ];
            ExecStart = "/home/user/scripts/services/tuya-api.fish";
            Restart = "on-failure";
            RestartSec = "5s";
          };
        };

        tuya-controller = {
          description = "Tuya controller service for user";
          wantedBy = [ "system-manager.target" ];
          requires = [ "mosquitto.service" ];
          after = [
            "network.target"
            "mosquitto.service"
          ];
          serviceConfig = {
            User = "user";
            Group = "user";
            WorkingDirectory = "/home/user/gitrep/tuya-controller-prod";
            Environment = [
              "HOME=/home/user"
              servicePath
            ];
            ExecStart = "/home/user/scripts/services/tuya-controller.fish";
            Restart = "on-failure";
            RestartSec = "5s";
          };
        };

        battery-reporter = {
          description = "Report mido battery telemetry to MQTT";
          wants = [
            "network-online.target"
            "mosquitto.service"
          ];
          after = [
            "network-online.target"
            "mosquitto.service"
          ];
          # Makes node and mosquitto_pub available to ExecStart via PATH.
          path = [
            pkgs.nodejs
            pkgs.mosquitto
          ];
          serviceConfig = {
            Type = "oneshot";
            # Node.js runs this TypeScript file using its built-in type stripping.
            ExecStart = "node --experimental-strip-types ${./../scripts/report-battery.ts}";

            # mido's locally managed broker is the default destination. Override
            # these in a systemd drop-in if the telemetry should go to another
            # broker.
            Environment = [
              "MQTT_HOST=127.0.0.1"
              "MQTT_PORT=1883"
              "MQTT_TOPIC=device/mido/battery"
              "MQTT_QOS=1"
            ];

            NoNewPrivileges = true;
            PrivateTmp = true;
            ProtectHome = true;
            ProtectSystem = "strict";
            ReadOnlyPaths = [ "/sys/class/power_supply" ];
          };
        };

        # Both the broker binary and its configuration are declaratively
        # managed. This currently permits anonymous connections from every
        # reachable host.
        mosquitto = {
          description = "Mosquitto MQTT broker";
          wantedBy = [ "system-manager.target" ];
          after = [ "network.target" ];
          serviceConfig = {
            DynamicUser = true;
            StateDirectory = "mosquitto";
            ExecStart = "${pkgs.mosquitto}/bin/mosquitto -c /etc/mosquitto/mosquitto.conf";
            Restart = "on-failure";
          };
        };
      };

      timers.battery-reporter = {
        description = "Report mido battery telemetry every 15 minutes";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          Unit = "battery-reporter.service";
          OnCalendar = "*:0/15";
          Persistent = true;
          AccuracySec = "10s";
          RandomizedDelaySec = "0";
        };
      };
    };
  };
}

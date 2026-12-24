{
  config,
  lib,
  pkgs,
  ...
}:
let
  package = pkgs.callPackage ../../packages/pi-roam.nix { };
  configHome = "/var/lib/pi-roam-zhanghaibin.zhb/config";
  cli = pkgs.writeShellScriptBin "pi-roam" ''
    export XDG_CONFIG_HOME=${configHome}
    exec ${package}/bin/pi-roam "$@"
  '';
  deployment = pkgs.runCommand "pi-roam-user-deployment" { } ''
    mkdir -p "$out/units" "$out/bin"
    # Preserve HM-recognized links so a later full activation can adopt them.
    ln -s ${config.home-files}/.config/systemd/user/pi-roam.service "$out/units/pi-roam.service"
    mkdir -p "$out/wants"
    ln -s ${config.home-files}/.config/systemd/user/default.target.wants/pi-roam.service "$out/wants/pi-roam.service"
    ln -s ${cli}/bin/pi-roam "$out/bin/pi-roam"
    cat > "$out/bin/prepare-config" <<EOF
    #!${pkgs.runtimeShell}
    exec /usr/bin/sudo -- ${pkgs.coreutils}/bin/install -d -o zhanghaibin.zhb -g zhanghaibin.zhb -m 0700 /var/lib/pi-roam-zhanghaibin.zhb ${configHome}
    EOF
    chmod +x "$out/bin/prepare-config"
  '';
in
{
  options.pi-roam.cli = lib.mkOption {
    type = lib.types.package;
    readOnly = true;
    description = "Devbox CLI using the same trusted config path as the service.";
  };
  options.pi-roam.deployment = lib.mkOption {
    type = lib.types.package;
    readOnly = true;
    description = "Only Pi Roam's unit and CLI, for deployment without a whole-host switch.";
  };

  config = {
    pi-roam.deployment = deployment;
    pi-roam.cli = cli;
    home.packages = [ cli ];
    systemd.user.services.pi-roam = {
      Unit.Description = "Pi Roam workspace server";
      Install.WantedBy = [ "default.target" ];
      Service = {
        Type = "simple";
        # No `start`/`restart`: those detach an upstream supervisor from systemd.
        # The foreground server binds 127.0.0.1; Radius enrollment is separate.
        ExecStart = "${package}/bin/pi-roam server --pi default --port 8799";
        WorkingDirectory = "%h";
        Environment = [
          "HOME=%h"
          # /data00 is owned by another user: upstream rejects that ancestry.
          "XDG_CONFIG_HOME=${configHome}"
          "XDG_DATA_HOME=%h/.local/share"
          "XDG_STATE_HOME=%h/.local/state"
          "XDG_CACHE_HOME=%h/.cache"
          "XDG_RUNTIME_DIR=%t"
          "PATH=%h/.nix-profile/bin:%h/.local/bin:/run/system-manager/sw/bin:/usr/local/bin:/usr/bin:/bin"
        ];
        # The UI's Restart may exit successfully; systemd owns all restarts.
        Restart = "always";
        RestartSec = "5s";
        TimeoutStopSec = "60s";
        KillMode = "control-group";
        UMask = "0077";
        NoNewPrivileges = true;
        RestrictSUIDSGID = true;
        # Do not ProtectHome/PrivateTmp: coding tools need the user's files and
        # pi-env's local sockets. This service shares the user's trust boundary.
      };
    };
  };
}

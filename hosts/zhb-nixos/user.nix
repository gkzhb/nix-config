{
  config,
  deepseek-harness,
  lib,
  pkgs,
  ...
}:

let
  system = pkgs.stdenv.hostPlatform.system;
  dsh = deepseek-harness.packages.${system}.dsh;
  # Seed nix-web only when absent; keep Settings edits and local pnpm patches.
  dshWeb = dsh.override {
    pname = "dsh-web";
    defaultProfile = "nix-web";
    profiles.web = {
      bundles = [ deepseek-harness.legacyPackages.${system}.bundles.web-app ];
      mode = "mutable";
    };
  };

  prepareKrdpTls = pkgs.writeShellScript "prepare-krdp-tls" ''
    set -eu
    umask 077
    cd "$STATE_DIRECTORY"
    if [ -s server.crt ] && [ -s server.key ]; then
      exit 0
    fi

    tmp=$(${pkgs.coreutils}/bin/mktemp -d .tls.XXXXXX)
    trap '${pkgs.coreutils}/bin/rm -rf -- "$tmp"' EXIT
    ${pkgs.openssl}/bin/openssl req -x509 -newkey rsa:2048 -noenc -days 3650 \
      -subj /CN=zhb-nixos -addext subjectAltName=IP:127.0.0.1 \
      -keyout "$tmp/server.key" -out "$tmp/server.crt"
    ${pkgs.coreutils}/bin/mv -f -- "$tmp/server.key" "$tmp/server.crt" .
  '';
in
{
  imports = [ ../../modules/home-manager/dotfiles.nix ];

  home = {
    username = "zhb";
    homeDirectory = "/home/zhb";
    stateVersion = "26.11";
    packages = [
      dsh
      pkgs.pi-roam
    ];
    activation.checkNtfyConfig = lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
      if [[ ! -r ${lib.escapeShellArg config.dotfiles.pi.ntfy.secretPath} ]]; then
        echo "Decrypted ntfy config is unavailable; check sops-nix activation." >&2
        exit 1
      fi
    '';
  };

  dotfiles = {
    enable = true;
    root = "${config.home.homeDirectory}/nix-config/dotfiles";
    pi = {
      enable = true;
      ntfy.enable = true;
      modelProfile = "newapi";
      defaultProvider = "newapi";
      defaultModel = "gpt-6.2-sol";
      # workerModel = "newapi/ds-v4-flash";
      enabledModels = [
        "newapi/**"
      ];
    };
    # CoC also stores installed extensions and mutable state here. Only its
    # snippets belong to dotfiles; leave the rest of this directory in HOME.
    configLinks = {
      coc = null;
      "coc/ultisnips" = ".config/coc/ultisnips";
    };
  };

  systemd.user.services.dsh-web = {
    Unit = {
      Description = "DeepSeek Harness web service";
      After = [ "network.target" ];
    };
    Install.WantedBy = [ "default.target" ];
    Service = {
      Type = "exec";
      ExecStart = "${lib.getExe dshWeb} --profile nix-web --host 100.64.0.16 --port 3080 --no-open";
      WorkingDirectory = "%h";
      Restart = "on-failure";
      RestartSec = "5s";
      UMask = "0077";
    };
  };

  # Roam reads its own models.json, but uses the same model format as Pi CLI.
  # Keep the profile shared; the NewAPI key is only an environment reference.
  xdg.configFile."pi/server/default/models.json".source =
    config.lib.file.mkOutOfStoreSymlink "${config.dotfiles.root}/.pi/agent/model-profiles/${config.dotfiles.pi.modelProfile}.json";

  systemd.user.services.pi-roam = {
    Unit.Description = "Pi Roam workspace server";
    Install.WantedBy = [ "default.target" ];
    Service = {
      Type = "exec";
      # Keep the loopback server in the foreground; systemd owns its lifecycle.
      ExecStart = "${lib.getExe pkgs.pi-roam} server --pi default --port 8799";
      WorkingDirectory = "%h";
      Environment = [
        "HOME=%h"
        "PATH=%h/.nix-profile/bin:%h/.local/bin:/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin"
      ];
      # An intentional exit from the UI can also request a restart.
      Restart = "always";
      RestartSec = "5s";
      TimeoutStopSec = "60s";
      KillMode = "control-group";
      UMask = "0077";
      NoNewPrivileges = true;
      RestrictSUIDSGID = true;
    };
  };

  # Use the system account via PAM: an SDDM autologin does not unlock KWallet.
  xdg.configFile."krdpserverrc".text = ''
    [General]
    SystemUserEnabled=true
  '';

  systemd.user.services."app-org.kde.krdpserver" = {
    Unit = {
      Description = "Share the Plasma desktop over RDP";
      After = [ "plasma-core.target" ];
      PartOf = [ "plasma-workspace.target" ];
    };
    Service = {
      Type = "exec";
      # Generate a persistent, private TLS key outside the Nix store.
      StateDirectory = "krdp";
      StateDirectoryMode = "0700";
      ExecStartPre = "${prepareKrdpTls}";
      # Share the real outputs using KWin directly, without a portal prompt.
      ExecStart = "${pkgs.kdePackages.krdp}/bin/krdpserver --address 0.0.0.0 --port 3389 --plasma --mode SharedAccess --certificate %S/krdp/server.crt --certificate-key %S/krdp/server.key";
      Restart = "on-abnormal";
    };
    Install.WantedBy = [ "plasma-workspace.target" ];
  };

  programs.home-manager.enable = true;
  programs.fish.enable = true;
}

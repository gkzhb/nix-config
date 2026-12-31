{
  config,
  lib,
  pkgs,
  ...
}:
let
  home = config.users.users.bytedance.home;
  # launchd does not source fish startup files. Keep tool lookup deterministic,
  # then expose the existing user-installed CLIs without inheriting credentials.
  piRoamToolPath = lib.concatStringsSep ":" [
    (lib.makeBinPath [ pkgs.nodejs_24 ])
    "${home}/.local/bin"
    "${home}/.nix-profile/bin"
    "/etc/profiles/per-user/bytedance/bin"
    "/run/current-system/sw/bin"
    "/nix/var/nix/profiles/default/bin"
    "${home}/.local/share/nvm/v24.21.0/bin"
    "${home}/.local/share/pnpm"
    "${home}/.local/share/pnpm/bin"
    "${home}/Library/pnpm"
    "/opt/homebrew/opt/rustup/bin"
    "/opt/homebrew/bin"
    "/opt/homebrew/sbin"
    "${home}/.cargo/bin"
    "${home}/.bun/bin"
    "${home}/go/bin"
    "${home}/scripts"
    "${home}/.config/emacs/bin"
    "/usr/local/bin"
    "/usr/bin"
    "/bin"
    "/usr/sbin"
    "/sbin"
  ];
in
{
  system.primaryUser = "bytedance";

  launchd.user.agents = {
    # tuios-web is intentionally disabled; keep local tuios sessions unchanged.
    pi-roam = {
      serviceConfig = {
        ProgramArguments = [
          "${lib.getExe pkgs.pi-roam}"
          "server"
          "--pi"
          "default"
          "--port"
          "8798"
        ];
        EnvironmentVariables = {
          HOME = home;
          PATH = piRoamToolPath;
          SHELL = lib.getExe pkgs.fish;
          LANG = "en_US.UTF-8";
          LESSCHARSET = "utf-8";
          EDITOR = "nvim";
          PAGER = "less";
          PNPM_HOME = "${home}/.local/share/pnpm";
          NIX_SSL_CERT_FILE = "/etc/ssl/certs/ca-certificates.crt";
          SSL_CERT_FILE = "/etc/ssl/certs/ca-certificates.crt";
          XDG_CONFIG_HOME = "${home}/.config";
          # Opt in separately: don't let the Roam worker use Pi CLI's ntfy credentials.
          PI_ROAM_NTFY_CONFIG = "${home}/.config/pi/server/default/ntfy.json";
          XDG_DATA_HOME = "${home}/.local/share";
          XDG_STATE_HOME = "${home}/.local/state";
          XDG_CACHE_HOME = "${home}/.cache";
        };
        WorkingDirectory = home;
        RunAtLoad = true;
        KeepAlive = true;
        ThrottleInterval = 5;
        Umask = 63; # 0077; logs can contain owner login links.
        StandardOutPath = "${home}/Library/Logs/pi-roam.log";
        StandardErrorPath = "${home}/Library/Logs/pi-roam.error.log";
      };
    };
    dsh = {
      command = "${pkgs.fish}/bin/fish -l /Users/bytedance/scripts/mcps/dsh.fish";
      serviceConfig = {
        KeepAlive = true;
        RunAtLoad = true;
      };
    };
  };
  launchd.daemons.nix-daemon.serviceConfig.EnvironmentVariables = {
    HTTP_PROXY = "http://localhost:10881";
    HTTPS_PROXY = "http://localhost:10881";
    NO_PROXY = "localhost,127.0.0.1";
  };
}

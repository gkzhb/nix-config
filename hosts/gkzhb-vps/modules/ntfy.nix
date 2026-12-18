{ pkgs, ... }:

let
  configFile = (pkgs.formats.yaml { }).generate "ntfy-server.yml" {
    listen-http = "127.0.0.1:2586";
    base-url = "https://ntfy.gkzhb.top";
    # The loopback Nginx vhost overwrites X-Forwarded-For with its peer address.
    behind-proxy = true;
    auth-file = "/var/lib/ntfy/user.db";
    cache-file = "/var/lib/ntfy/messages.db";
    auth-default-access = "deny-all";
    enable-signup = false;
    enable-login = true;
  };
in
{
  # The CLI uses the same settings as the server for account and access management.
  environment.systemPackages = [ pkgs.ntfy-sh ];
  environment.etc."ntfy/server.yml".source = configFile;

  systemd.services.ntfy = {
    description = "ntfy push notifications server";
    wantedBy = [ "system-manager.target" ];
    after = [ "network.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.ntfy-sh}/bin/ntfy serve --config ${configFile}";
      # The ntfy admin CLI writes the same SQLite DB as the server. Let zhb
      # manage it directly without sudo or granting access to other users.
      User = "zhb";
      Group = "zhb";
      StateDirectory = "ntfy";
      StateDirectoryMode = "0700";
      UMask = "0077";
      Restart = "on-failure";
      RestartSec = "5s";
      NoNewPrivileges = true;
      CapabilityBoundingSet = "";
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      PrivateDevices = true;
      RestrictSUIDSGID = true;
      LimitNOFILE = 20500;
    };
  };
}

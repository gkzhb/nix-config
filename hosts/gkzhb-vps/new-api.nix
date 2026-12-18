{
  config,
  inputs,
  pkgs,
  ...
}:

let
  new-api = pkgs.callPackage ../../packages/new-api.nix { };
  secretsFile = ../../secrets/gkzhb-vps-new-api.yaml;
in
{
  imports = [ inputs.sops-nix.homeManagerModules.sops ];

  sops = {
    age.keyFile = "${config.xdg.configHome}/sops/age/keys.txt";
    secrets.new-api-session = {
      sopsFile = secretsFile;
      key = "session";
    };
    secrets.new-api-crypto = {
      sopsFile = secretsFile;
      key = "crypto";
    };
    templates."new-api.env".content = ''
      SESSION_SECRET=${config.sops.placeholder.new-api-session}
      CRYPTO_SECRET=${config.sops.placeholder.new-api-crypto}
    '';
  };

  systemd.user.services.new-api = {
    Unit = {
      Description = "New API LLM gateway";
      Requires = [ "sops-nix.service" ];
      After = [ "sops-nix.service" ];
    };
    Install.WantedBy = [ "default.target" ];
    Service = {
      Type = "exec";
      ExecStart = "${new-api}/bin/new-api --log-dir ./logs";
      WorkingDirectory = "%S/new-api";
      Environment = [
        "HOST=127.0.0.1"
        "PORT=3000"
        "ENABLE_PPROF=false"
        # Nginx connects over IPv4 loopback and sets X-Forwarded-For to its peer.
        "TRUSTED_PROXIES=127.0.0.1/32"
        "SQLITE_PATH=one-api.db?_pragma=busy_timeout(30000)&_pragma=journal_mode(WAL)&_txlock=immediate"
      ];
      EnvironmentFile = config.sops.templates."new-api.env".path;
      StateDirectory = "new-api";
      StateDirectoryMode = "0700";
      TimeoutStopSec = "45s";
      Restart = "on-failure";
      RestartSec = "5s";
      UMask = "0077";
      NoNewPrivileges = true;
      RestrictSUIDSGID = true;
    };
  };
}

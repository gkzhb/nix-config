{
  config,
  lib,
  pkgs,
  ...
}:
let
  postgres = pkgs.postgresql_17;
  data = "${config.home.homeDirectory}/.local/share/itsaplan";
  secret = "${data}/secrets.env";
in
{
  # Independent user services; preserve existing data and socket paths.
  systemd.user.services = {
    itsaplan-secrets = {
      Unit.Description = "Decrypt Itsaplan infrastructure secrets";
      Install.WantedBy = [ "default.target" ];
      Service = {
        Type = "oneshot";
        RemainAfterExit = true;
        UMask = "0077";
        Environment = [ "SOPS_AGE_KEY_FILE=%h/.config/sops/age/keys.txt" ];
        ExecStart = pkgs.writeShellScript "itsaplan-secrets" ''
          set -eu
          ${pkgs.coreutils}/bin/install -d -m 0700 ${lib.escapeShellArg data} ${lib.escapeShellArg "${data}/backups"}
          temporary=$(${pkgs.coreutils}/bin/mktemp ${lib.escapeShellArg "${data}/secrets.env.XXXXXX"})
          trap '${pkgs.coreutils}/bin/rm -f "$temporary"' EXIT
          if [ -r "$SOPS_AGE_KEY_FILE" ]; then
            ${pkgs.sops}/bin/sops --decrypt --input-type dotenv --output-type dotenv \
              ${../../secrets/devbox-itsaplan.env} > "$temporary"
          else
            ${pkgs.coreutils}/bin/cp /run/secrets/itsaplan-env "$temporary"
          fi
          ${pkgs.coreutils}/bin/chmod 0600 "$temporary"
          ${pkgs.coreutils}/bin/mv "$temporary" ${lib.escapeShellArg secret}
        '';
      };
    };
    postgres = {
      Unit = {
        Description = "Private PostgreSQL 17 for Itsaplan";
        Requires = [ "itsaplan-secrets.service" ];
        After = [ "itsaplan-secrets.service" ];
      };
      Install.WantedBy = [ "default.target" ];
      Service = {
        Type = "simple";
        Environment = [
          "PGDATA=${data}/postgresql/17"
          "PGSOCKET=%t/itsaplan-postgres"
          "PGPORT=5432"
          "LC_ALL=C.UTF-8"
        ];
        RuntimeDirectory = "itsaplan-postgres";
        RuntimeDirectoryMode = "0700";
        ExecStartPre = "${pkgs.python3}/bin/python3 ${../../scripts/itsaplan-postgres.py} init ${postgres}/bin";
        ExecStart = "${postgres}/bin/postgres -D ${data}/postgresql/17 -h 127.0.0.1 -p 5432 -k %t/itsaplan-postgres";
        Restart = "on-failure";
        RestartSec = "5s";
        TimeoutStartSec = "120s";
        TimeoutStopSec = "60s";
        KillSignal = "SIGINT";
        UMask = "0077";
        NoNewPrivileges = true;
      };
    };
    rustfs = {
      Unit = {
        Description = "Independent RustFS object storage";
        Requires = [ "itsaplan-secrets.service" ];
        After = [ "itsaplan-secrets.service" ];
      };
      Install.WantedBy = [ "default.target" ];
      Service = {
        WorkingDirectory = data;
        EnvironmentFile = secret;
        UMask = "0077";
        NoNewPrivileges = true;
        RestrictSUIDSGID = true;
        TimeoutStartSec = "180s";
        TimeoutStopSec = "60s";
        Type = "simple";
        Environment = [
          "RUSTFS_VOLUMES=${data}/attachments"
          "RUSTFS_ADDRESS=127.0.0.1:19010"
          "RUSTFS_CONSOLE_ENABLE=true"
          "RUSTFS_CONSOLE_ADDRESS=127.0.0.1:19011"
          "RUSTFS_OBS_LOG_DIRECTORY=${data}/storage-logs"
        ];
        ExecStartPre = "${pkgs.coreutils}/bin/install -d -m 0700 ${data}/attachments ${data}/storage-logs";
        ExecStart = "${pkgs.rustfs}/bin/rustfs";
        Restart = "on-failure";
        RestartSec = "5s";
      };
    };
  };
}

{
  config,
  lib,
  pkgs,
  ...
}:
let
  package = pkgs.callPackage ../../packages/itsaplan.nix { };
  postgres = pkgs.postgresql_17;
  data = "${config.home.homeDirectory}/.local/share/itsaplan";
  secret = "${data}/secrets.env";
  databaseEnvironment = [
    "PGDATA=${data}/postgresql/17"
    "PGSOCKET=%t/itsaplan-postgres"
    "PGPORT=5432"
    "LC_ALL=C.UTF-8"
  ];
  commonEnvironment = [
    "NODE_ENV=production"
    "API_URL=https://plan.byte.gkzhb.top/api"
    "APP_URL=https://plan.byte.gkzhb.top"
    "API_PORT=3010"
    "S3_ENDPOINT=http://127.0.0.1:19010"
    "S3_BUCKET=planner-attachments"
    "S3_REGION=us-east-1"
    "BACKUP_DIR=${data}/backups"
    "BACKUP_RETENTION_DAYS=30"
    "NEXT_TELEMETRY_DISABLED=1"
    "TELEMETRY_DISABLED=1"
    "DO_NOT_TRACK=1"
    "BUN_RUNTIME_TRANSPILER_CACHE_PATH=0"
    "PATH=${
      lib.makeBinPath [
        postgres
        pkgs.coreutils
      ]
    }"
  ];
  commonService = {
    WorkingDirectory = data;
    EnvironmentFile = secret;
    Environment = commonEnvironment;
    UMask = "0077";
    NoNewPrivileges = true;
    RestrictSUIDSGID = true;
    TimeoutStartSec = "180s";
    TimeoutStopSec = "60s";
  };
  commonUnit = {
    PartOf = [ "itsaplan.target" ];
    Requires = [ "itsaplan-migrate.service" ];
    After = [ "itsaplan-migrate.service" ];
  };
  app = name: {
    Unit = commonUnit // {
      Description = "Itsaplan ${name}";
    };
    Service = commonService // {
      Type = "simple";
      ExecStart = "${package}/bin/itsaplan-${name}";
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };
  managed = [
    "itsaplan-api"
    "itsaplan-web"
    "itsaplan-worker"
    "itsaplan-bot"
    "postgres"
    "itsaplan-migrate"
    "itsaplan-secrets"
    "rustfs"
    "itsaplan-bucket"
  ];
  deployment = pkgs.runCommand "itsaplan-user-deployment" { } ''
    mkdir -p "$out/units"
    ${lib.concatMapStringsSep "\n" (name: ''
      ln -s ${config.home-files}/.config/systemd/user/${name}.service "$out/units/${name}.service"
    '') managed}
    ln -s ${config.home-files}/.config/systemd/user/itsaplan.target "$out/units/itsaplan.target"
    mkdir -p "$out/wants"
    for name in itsaplan.target itsaplan-secrets.service postgres.service rustfs.service; do
      ln -s ${config.home-files}/.config/systemd/user/default.target.wants/"$name" "$out/wants/$name"
    done
  '';
in
{
  imports = [ ./itsaplan-infrastructure.nix ];

  options.itsaplan.deployment = lib.mkOption {
    type = lib.types.package;
    readOnly = true;
    description = "Only Itsaplan units, for targeted deployment without a system switch.";
  };
  config = {
    itsaplan.deployment = deployment;
    systemd.user.targets.itsaplan = {
      Unit = {
        Description = "Itsaplan native application stack";
        Wants = [
          "itsaplan-api.service"
          "itsaplan-web.service"
          "itsaplan-worker.service"
          "itsaplan-bot.service"
        ];
        After = [ "network.target" ];
      };
      Install.WantedBy = [ "default.target" ];
    };
    systemd.user.services = {
      itsaplan-migrate = {
        Unit = {
          Description = "Provision Itsaplan database and apply backed-up migrations";
          PartOf = [ "itsaplan.target" ];
          Requires = [ "postgres.service" ];
          After = [ "postgres.service" ];
        };
        Service = commonService // {
          Type = "oneshot";
          RemainAfterExit = true;
          Environment = commonEnvironment ++ databaseEnvironment;
          ExecStartPre = "${pkgs.python3}/bin/python3 ${../../scripts/itsaplan-postgres.py} provision ${postgres}/bin";
          ExecStart = "${package}/bin/itsaplan-migrate";
        };
      };
      itsaplan-bucket = {
        Unit = {
          Description = "Prepare Itsaplan attachment bucket";
          PartOf = [ "itsaplan.target" ];
          Requires = [ "rustfs.service" ];
          After = [ "rustfs.service" ];
        };
        Service = commonService // {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = pkgs.writeShellScript "itsaplan-bucket" ''
            set -eu
            for attempt in $(${pkgs.coreutils}/bin/seq 1 60); do
              if ${pkgs.curl}/bin/curl -fsS --max-time 2 http://127.0.0.1:19010/health >/dev/null; then
                break
              fi
              ${pkgs.coreutils}/bin/sleep 1
            done
            credentials=$(${pkgs.coreutils}/bin/mktemp)
            trap '${pkgs.coreutils}/bin/rm -f "$credentials"' EXIT
            printf 'user = "%s:%s"\n' "$S3_ACCESS_KEY_ID" "$S3_SECRET_ACCESS_KEY" > "$credentials"
            ${pkgs.curl}/bin/curl -fsS --max-time 30 --config "$credentials" \
              --aws-sigv4 aws:amz:us-east-1:s3 -H "x-amz-content-sha256: UNSIGNED-PAYLOAD" \
              -X PUT http://127.0.0.1:19010/planner-attachments
          '';
        };
      };
      itsaplan-api = lib.recursiveUpdate (app "api") {
        Unit = {
          Requires = [
            "itsaplan-migrate.service"
            "itsaplan-bucket.service"
          ];
          After = [
            "itsaplan-migrate.service"
            "itsaplan-bucket.service"
          ];
        };
      };
      itsaplan-worker = app "worker";
      itsaplan-bot = app "bot";
      itsaplan-web = lib.recursiveUpdate (app "web") {
        Unit = {
          Wants = [ "itsaplan-api.service" ];
          After = [
            "itsaplan-migrate.service"
            "itsaplan-api.service"
          ];
        };
        Service.RuntimeDirectory = "itsaplan-web";
        Service.RuntimeDirectoryMode = "0700";
        Service.Environment = commonEnvironment ++ [
          "SWC_NATIVE_BINDING_CACHE=%t/itsaplan-web"
          "PORT=3011"
          "HOSTNAME=127.0.0.1"
          "SERVICE_URL_API=http://127.0.0.1:3010"
        ];
      };
    };
  };
}

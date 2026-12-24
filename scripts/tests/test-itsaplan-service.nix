# Evaluate native Itsaplan units; no build, database write or service activation.
let
  flake = builtins.getFlake ("git+file://" + toString ../..);
  inherit (flake.inputs.nixpkgs) lib;
  cfg = flake.systemConfigs.devbox.config.home-manager.users."zhanghaibin.zhb";
  units = cfg.systemd.user.services;
  checks = {
    nativeBackend = builtins.any (lib.hasInfix "/bin/itsaplan-api") units.itsaplan-api.Service.ExecStart;
    nativeFrontend = builtins.any (lib.hasInfix "/bin/itsaplan-web") units.itsaplan-web.Service.ExecStart;
    isolatedDatabase = builtins.any (lib.hasInfix "-h 127.0.0.1 -p 5432") units.postgres.Service.ExecStart;
    migrateBeforeApi = builtins.elem "itsaplan-migrate.service" units.itsaplan-api.Unit.Requires;
    migrateBeforeWorker = builtins.elem "itsaplan-migrate.service" units.itsaplan-worker.Unit.After;
    decryptBeforeDatabase = builtins.elem "itsaplan-secrets.service" units.postgres.Unit.Requires;
    publicUrls =
      builtins.all
        (
          name:
          builtins.elem "API_URL=https://plan.byte.gkzhb.top/api" units.${name}.Service.Environment
          && builtins.elem "APP_URL=https://plan.byte.gkzhb.top" units.${name}.Service.Environment
        )
        [
          "itsaplan-api"
          "itsaplan-web"
          "itsaplan-worker"
          "itsaplan-bot"
        ];
    frontendInternalApi = builtins.elem "SERVICE_URL_API=http://127.0.0.1:3010" units.itsaplan-web.Service.Environment;
    frontendLoopback = builtins.elem "HOSTNAME=127.0.0.1" units.itsaplan-web.Service.Environment;
    storageLoopback = builtins.elem "RUSTFS_ADDRESS=127.0.0.1:19010" units.rustfs.Service.Environment;
    consoleLoopback = builtins.elem "RUSTFS_CONSOLE_ADDRESS=127.0.0.1:19011" units.rustfs.Service.Environment;
    consoleEnabled = builtins.elem "RUSTFS_CONSOLE_ENABLE=true" units.rustfs.Service.Environment;
    infrastructureIndependent =
      builtins.all (name: !(builtins.elem "itsaplan.target" (units.${name}.Unit.PartOf or [ ])))
        [
          "itsaplan-secrets"
          "postgres"
          "rustfs"
        ];
    infrastructureEnabled =
      builtins.all (name: builtins.elem "default.target" units.${name}.Install.WantedBy)
        [
          "itsaplan-secrets"
          "postgres"
          "rustfs"
        ];
    appTargetDoesNotOwnInfrastructure =
      !(builtins.any (name: builtins.elem name cfg.systemd.user.targets.itsaplan.Unit.Wants) [
        "postgres.service"
        "rustfs.service"
      ]);
    renamedDependencies =
      builtins.elem "postgres.service" units.itsaplan-migrate.Unit.Requires
      && builtins.elem "rustfs.service" units.itsaplan-bucket.Unit.Requires;
    oldUnitsAbsent =
      !(builtins.hasAttr "itsaplan-postgres" units) && !(builtins.hasAttr "itsaplan-storage" units);
    bucketBeforeApi = builtins.elem "itsaplan-bucket.service" units.itsaplan-api.Unit.Requires;
    telemetryDisabled = builtins.elem "TELEMETRY_DISABLED=1" units.itsaplan-worker.Service.Environment;
    encryptedSecrets = lib.hasInfix "ENC[AES256_GCM" (
      builtins.readFile ../../secrets/devbox-itsaplan.env
    );
    privateSecrets = units.itsaplan-secrets.Service.UMask == "0077";
    sopsNixSecret = flake.systemConfigs.devbox.config.sops.secrets.itsaplan-env.format == "dotenv";
    runtimeSwcCheckPreserved =
      !(builtins.any (lib.hasInfix "SKIP_SECURITY_CHECK") units.itsaplan-web.Service.Environment);
    persistentBackup = builtins.any (lib.hasInfix "/itsaplan/backups") units.itsaplan-migrate.Service.Environment;
    keepExistingGateway = builtins.any (lib.hasInfix "--port 3000") units.newapi.Service.ExecStart;
    nativeTarget = cfg.systemd.user.targets.itsaplan.Install.WantedBy == [ "default.target" ];
    scopedUnitLinks =
      lib.hasInfix (builtins.unsafeDiscardStringContext "ln -s ${cfg.home-files}/.config/systemd/user/itsaplan-api.service") cfg.itsaplan.deployment.buildCommand
      && lib.hasInfix (builtins.unsafeDiscardStringContext "${cfg.home-files}/.config/systemd/user/default.target.wants/") cfg.itsaplan.deployment.buildCommand;
    noDocker =
      builtins.all
        (name: !(builtins.any (lib.hasInfix "docker") (units.${name}.Service.ExecStart or [ ])))
        [
          "itsaplan-api"
          "itsaplan-web"
          "itsaplan-worker"
          "postgres"
        ];
  };
  failures = builtins.attrNames (lib.filterAttrs (_: passed: !passed) checks);
in
assert lib.assertMsg (
  failures == [ ]
) "Failed Itsaplan checks: ${lib.concatStringsSep ", " failures}";
{
  inherit checks;
  deploymentDrv = cfg.itsaplan.deployment.drvPath;
}

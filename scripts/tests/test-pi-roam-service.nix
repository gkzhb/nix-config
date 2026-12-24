# Evaluate the real devbox package and service without activation or secrets.
let
  flake = builtins.getFlake ("path:" + toString ../..);
  inherit (flake.inputs.nixpkgs) lib;
  cfg = flake.systemConfigs.devbox.config.home-manager.users."zhanghaibin.zhb";
  package = flake.packages.x86_64-linux.pi-roam;
  unit = cfg.systemd.user.services.pi-roam;
  checks = {
    pinnedRelease = package.version == "1.10.0-build.${package.release.build}";
    pinnedSources = builtins.all (p: builtins.stringLength p.sha256 == 64) (
      [
        package.release.pieces.pi-roam
        package.release.pieces.node.linux-x64
      ]
      ++ builtins.attrValues package.release.pieces.piEnv
    );
    packageInstalled = builtins.any (p: p.outPath == cfg.pi-roam.cli.outPath) cfg.home.packages;
    trustedConfigPath = builtins.elem "XDG_CONFIG_HOME=/var/lib/pi-roam-zhanghaibin.zhb/config" unit.Service.Environment;
    configPreparedOnHostActivation = lib.hasInfix "-m 0700 /var/lib/pi-roam-zhanghaibin.zhb" flake.systemConfigs.devbox.config.systemd.services.pi-roam-config.serviceConfig.ExecStart;
    foreground =
      unit.Service.Type == "simple"
      &&
        unit.Service.ExecStart == [
          "${package}/bin/pi-roam server --pi default --port 8799"
        ];
    autoStart = unit.Install.WantedBy == [ "default.target" ];
    restartAfterUiRestart = unit.Service.Restart == "always" && unit.Service.RestartSec == "5s";
    killWorkers = unit.Service.KillMode == "control-group" && unit.Service.TimeoutStopSec == "60s";
    privateWrites =
      unit.Service.UMask == "0077" && unit.Service.NoNewPrivileges && unit.Service.RestrictSUIDSGID;
    preservesConfig = !(builtins.hasAttr "pi/server/default/pi.json" cfg.xdg.configFile);
    noCredentialsInUnit = !(builtins.hasAttr "EnvironmentFile" unit.Service);
    noRadiusEnrollment = !(builtins.hasAttr "ExecStartPre" unit.Service);
    normalUserPaths =
      builtins.elem "XDG_DATA_HOME=%h/.local/share" unit.Service.Environment
      && builtins.elem "XDG_RUNTIME_DIR=%t" unit.Service.Environment;
    scopedDeploymentExported = flake.packages.x86_64-linux.pi-roam-deployment == cfg.pi-roam.deployment;
    scopedUnitLinks =
      lib.hasInfix (builtins.unsafeDiscardStringContext "ln -s ${cfg.home-files}/.config/systemd/user/pi-roam.service") cfg.pi-roam.deployment.buildCommand
      && lib.hasInfix (builtins.unsafeDiscardStringContext "${cfg.home-files}/.config/systemd/user/default.target.wants/pi-roam.service") cfg.pi-roam.deployment.buildCommand;
    otherServicesIntact =
      builtins.hasAttr "magpie" cfg.systemd.user.services
      && builtins.hasAttr "itsaplan-api" cfg.systemd.user.services;
  };
  failures = builtins.attrNames (lib.filterAttrs (_: passed: !passed) checks);
in
assert lib.assertMsg (
  failures == [ ]
) "Failed Pi Roam checks: ${lib.concatStringsSep ", " failures}";
{
  inherit checks unit;
  version = package.version;
  packageDrv = package.drvPath;
}

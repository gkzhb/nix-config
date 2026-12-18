# Evaluate actual devbox and VPS System Manager/HM wiring without activation.
# nix eval --accept-flake-config --impure --json --file scripts/tests/test-new-api-services.nix
let
  flake = builtins.getFlake ("path:" + toString ../..);
  inherit (flake.inputs.nixpkgs) lib;
  cfg = flake.systemConfigs.devbox.config;
  hm = cfg.home-manager.users."zhanghaibin.zhb";
  api = hm.systemd.user.services.newapi;
  apiCommand = lib.head api.Service.ExecStart;
  redis = cfg.systemd.services.redis;
  redisConfig = builtins.elemAt (lib.splitString " " redis.serviceConfig.ExecStart) 1;
  vps = flake.systemConfigs.gkzhb-vps.config.home-manager.users.zhb;
  vpsApi = vps.systemd.user.services.new-api;
  vpsEnv = vps.sops.templates."new-api.env";
  checks = {
    vpsNative =
      vpsApi.Service.ExecStart
      == [ "${flake.packages.x86_64-linux.new-api}/bin/new-api --log-dir ./logs" ]
      && vpsApi.Install.WantedBy == [ "default.target" ];
    vpsLoopbackOnly =
      builtins.elem "HOST=127.0.0.1" vpsApi.Service.Environment
      && builtins.elem "PORT=3000" vpsApi.Service.Environment;
    vpsTrustsOnlyLoopbackProxy =
      builtins.filter (lib.hasPrefix "TRUSTED_PROXIES=") vpsApi.Service.Environment == [
        "TRUSTED_PROXIES=127.0.0.1/32"
      ];
    vpsPrivateState =
      vpsApi.Service.StateDirectory == "new-api"
      && vpsApi.Service.StateDirectoryMode == "0700"
      && vpsApi.Service.WorkingDirectory == "%S/new-api"
      && vpsApi.Service.UMask == "0077";
    vpsSops =
      vpsApi.Unit.Requires == [ "sops-nix.service" ]
      && vpsApi.Unit.After == [ "sops-nix.service" ]
      && vpsApi.Service.EnvironmentFile == vpsEnv.path
      && vpsEnv.mode == "0400"
      && lib.hasInfix "SESSION_SECRET=${vps.sops.placeholder.new-api-session}" vpsEnv.content
      && lib.hasInfix "CRYPTO_SECRET=${vps.sops.placeholder.new-api-crypto}" vpsEnv.content;
    latestPackage = lib.hasInfix "new-api-${flake.packages.x86_64-linux.new-api.version}" apiCommand;
    existingListener =
      builtins.length api.Service.ExecStart == 1
      && lib.hasSuffix "/bin/new-api --port 3000 --log-dir ./logs" apiCommand;
    existingDatabase =
      api.Service.WorkingDirectory == "%h/scripts/services/newapi"
      && builtins.elem "SQLITE_PATH=one-api.db?_pragma=busy_timeout(30000)&_pragma=journal_mode(WAL)&_txlock=immediate" api.Service.Environment;
    sharedSystemRedis =
      redis.wantedBy == [ "system-manager.target" ]
      && !(hm.systemd.user.services ? newapi-redis)
      && builtins.elem "REDIS_CONN_STRING=redis://127.0.0.1:6379/0" api.Service.Environment;
    noCrossManagerDependencies =
      (api.Unit.Wants or [ ]) == [ ]
      && (api.Unit.After or [ ]) == [ ]
      && (api.Unit.Requires or [ ]) == [ ];
    readiness = redis.serviceConfig.Type == "notify" && redis.serviceConfig.NotifyAccess == "main";
    portableLocale = redis.environment.LANG == "C.UTF-8" && redis.environment.LC_ALL == "C.UTF-8";
    privatePersistentState =
      redis.serviceConfig.StateDirectory == "redis"
      && redis.serviceConfig.StateDirectoryMode == "0700"
      && redis.serviceConfig.WorkingDirectory == "/var/lib/redis"
      && redis.serviceConfig.DynamicUser;
    cliAvailable = builtins.elem cfg.nixpkgs.pkgs.redis cfg.environment.systemPackages;
    startsAndRecovers =
      api.Install.WantedBy == [ "default.target" ]
      && api.Service.Restart == "on-failure"
      && redis.serviceConfig.Restart == "on-failure";
    restrictiveUmask = api.Service.UMask == "0077" && redis.serviceConfig.UMask == "0077";
  };
  failures = builtins.attrNames (lib.filterAttrs (_: passed: !passed) checks);
in
assert lib.assertMsg (
  failures == [ ]
) "Failed New API service checks: ${lib.concatStringsSep ", " failures}";
{
  inherit checks redisConfig;
  apiUnit = hm.xdg.configFile."systemd/user/newapi.service".source;
  vpsApiUnit = vps.xdg.configFile."systemd/user/new-api.service".source;
  redisUnit = cfg.systemd.units."redis.service".unit;
}

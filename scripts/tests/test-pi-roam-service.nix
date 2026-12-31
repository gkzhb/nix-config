# Evaluate the real Pi Roam package and all hosts without activation or secrets.
let
  flake = builtins.getFlake ("path:" + toString ../..);
  inherit (flake.inputs.nixpkgs) lib;
  cfg = flake.systemConfigs.devbox.config.home-manager.users."zhanghaibin.zhb";
  package = flake.packages.x86_64-linux.pi-roam;
  unit = cfg.systemd.user.services.pi-roam;
  macCfg = flake.darwinConfigurations.gkzhb-MBP.config;
  macPkgs = flake.darwinConfigurations.gkzhb-MBP.pkgs;
  macUser = macCfg.home-manager.users.bytedance;
  macPackage = flake.packages.aarch64-darwin.pi-roam;
  macAgent = macCfg.launchd.user.agents.pi-roam.serviceConfig;
  macHome = "/Users/bytedance";
  desktopCfg = flake.nixosConfigurations.zhb-nixos.config;
  desktopUser = desktopCfg.home-manager.users.zhb;
  desktopUnit = desktopUser.systemd.user.services.pi-roam;
  nginx = desktopCfg.services.nginx;
  hostname = "pi.zhb.h.gkzhb.top";
  piVhost = nginx.virtualHosts.${hostname};
  httpVhost = nginx.virtualHosts.pi-roam-http;
  piProxy = piVhost.locations."/";
  firewall = desktopCfg.networking.firewall;
  acme = desktopCfg.security.acme;
  certName = "zhb.h.gkzhb.top";
  cert = acme.certs.${certName};
  cfToken = desktopCfg.sops.secrets."acme/cloudflare-dns-token";
  renewUnit = "acme-order-renew-${certName}";
  renewService = desktopCfg.systemd.services.${renewUnit};
  allAddresses = [
    "0.0.0.0"
    "[::]"
  ];
  checks = {
    macPackageSupported =
      lib.meta.availableOn macPkgs.stdenv.hostPlatform macPackage
      && macPackage.version == package.version
      && macPackage.postFixup == ""
      && macPackage.nativeBuildInputs == [ ];
    macUsesPinnedPackage =
      builtins.any (p: p.outPath == macPackage.outPath) macUser.home.packages
      &&
        macAgent.ProgramArguments == [
          "${lib.getExe macPackage}"
          "server"
          "--pi"
          "default"
          "--port"
          "8798"
        ];
    macLaunchdLifecycle =
      macAgent.RunAtLoad
      && macAgent.KeepAlive
      && macAgent.ThrottleInterval == 5
      && macAgent.Umask == 63
      && macAgent.WorkingDirectory == macHome
      && !(macCfg.launchd.daemons ? pi-roam);
    macUserPaths =
      macAgent.EnvironmentVariables.HOME == macHome
      && macAgent.EnvironmentVariables.XDG_CONFIG_HOME == "${macHome}/.config"
      && macAgent.EnvironmentVariables.XDG_DATA_HOME == "${macHome}/.local/share"
      && macAgent.StandardOutPath == "${macHome}/Library/Logs/pi-roam.log"
      && macAgent.StandardErrorPath == "${macHome}/Library/Logs/pi-roam.error.log";
    macDevelopmentEnvironment =
      let
        env = macAgent.EnvironmentVariables;
        pathEntries = lib.splitString ":" env.PATH;
      in
      builtins.head pathEntries == "${macPkgs.nodejs_24}/bin"
      && builtins.all (path: builtins.elem path pathEntries) [
        "${macHome}/.local/share/nvm/v24.21.0/bin"
        "${macHome}/.local/share/pnpm"
        "${macHome}/.local/share/pnpm/bin"
        "${macHome}/Library/pnpm"
        "/opt/homebrew/bin"
        "/opt/homebrew/sbin"
        "/opt/homebrew/opt/rustup/bin"
        "${macHome}/.cargo/bin"
        "${macHome}/scripts"
        "/run/current-system/sw/bin"
      ]
      && env.PNPM_HOME == "${macHome}/.local/share/pnpm"
      && env.SHELL == lib.getExe macPkgs.fish
      && env.LANG == "en_US.UTF-8"
      && env.LESSCHARSET == "utf-8"
      && env.EDITOR == "nvim"
      && env.PAGER == "less"
      && env.NIX_SSL_CERT_FILE == "/etc/ssl/certs/ca-certificates.crt"
      && env.SSL_CERT_FILE == env.NIX_SSL_CERT_FILE;
    macRoamPlugins =
      let
        hasPlugin =
          id: name:
          lib.hasSuffix "-${name}" (toString macUser.xdg.configFile."pi/server/default/plugins/${id}".source);
      in
      hasPlugin "gkzhb.sessiontitles" "pi-roam-session-titles-0.1.0"
      && hasPlugin "gkzhb.ntfy" "pi-roam-ntfy-0.1.0"
      && macUser.dotfiles.pi.ntfy.enable
      && macAgent.EnvironmentVariables.PI_ROAM_NTFY_CONFIG == macUser.dotfiles.pi.ntfy.secretPath
      && macAgent.EnvironmentVariables.PI_ROAM_NTFY_CONFIG == macCfg.sops.secrets.common-ntfy.path;
    macNoImplicitCredentials =
      builtins.sort builtins.lessThan (builtins.attrNames macAgent.EnvironmentVariables) == [
        "EDITOR"
        "HOME"
        "LANG"
        "LESSCHARSET"
        "NIX_SSL_CERT_FILE"
        "PAGER"
        "PATH"
        "PI_ROAM_NTFY_CONFIG"
        "PNPM_HOME"
        "SHELL"
        "SSL_CERT_FILE"
        "XDG_CACHE_HOME"
        "XDG_CONFIG_HOME"
        "XDG_DATA_HOME"
        "XDG_STATE_HOME"
      ];
    macSharesPiModelProfile =
      macUser.dotfiles.pi.modelProfile == "magpie"
      &&
        macUser.xdg.configFile."pi/server/default/models.json".source
        == macUser.home.file.".pi/agent/models.json".source
      && !(macUser.xdg.configFile ? "pi/server/default/pi.json");
    macOtherServicesIntact = builtins.all (name: builtins.hasAttr name macCfg.launchd.user.agents) [
      "godns"
      "dsh"
    ];
    macTuiosWebDisabled = !(macCfg.launchd.user.agents ? tuios-web);
    desktopHttpsProxy =
      nginx.enable
      && piVhost.listenAddresses == allAddresses
      && piVhost.onlySSL
      && piVhost.useACMEHost == certName
      && piProxy.proxyPass == "http://127.0.0.1:8799"
      && piProxy.proxyWebsockets
      && lib.hasInfix "proxy_set_header Host $host;" piProxy.extraConfig
      && lib.hasInfix "proxy_set_header X-Forwarded-Proto $scheme;" piProxy.extraConfig
      && lib.hasInfix "proxy_buffering off;" piProxy.extraConfig;
    desktopHttpRedirect =
      httpVhost.listenAddresses == allAddresses
      && httpVhost.serverName == hostname
      && httpVhost.locations == { }
      && lib.hasInfix "return 301 https://${hostname}$request_uri;" httpVhost.extraConfig
      && lib.hasInfix "access_log off;" httpVhost.extraConfig;
    desktopProxyOpenToAllIp =
      builtins.all (port: builtins.elem port firewall.allowedTCPPorts) [
        80
        443
      ]
      && !(builtins.elem 8799 firewall.allowedTCPPorts)
      && lib.hasInfix "if ($host != ${hostname})" piVhost.extraConfig
      && !(lib.hasInfix "$server_addr" piVhost.extraConfig)
      && !(lib.hasInfix "deny " piVhost.extraConfig);
    desktopAcmeDnsChallenge =
      acme.acceptTerms
      && cert.dnsProvider == "cloudflare"
      && cert.domain == certName
      && cert.extraDomainNames == [ "*.${certName}" ]
      && cert.dnsResolver == "1.1.1.1:53"
      && cert.webroot == null
      && cert.group == nginx.group
      && builtins.elem "nginx.service" cert.reloadServices
      && desktopCfg.systemd.timers."acme-renew-${certName}".timerConfig.Unit == "${renewUnit}.service";
    desktopAcmeCredential =
      cfToken.owner == "root"
      && cfToken.mode == "0400"
      && cert.credentialFiles.CF_DNS_API_TOKEN_FILE == cfToken.path
      && cert.environmentFile == null
      && builtins.elem "CF_DNS_API_TOKEN_FILE:${cfToken.path}" renewService.serviceConfig.LoadCredential
      && builtins.elem "${renewUnit}.service" cfToken.restartUnits
      && builtins.elem "v2raya.service" renewService.after
      && renewService.environment.HTTPS_PROXY == "http://127.0.0.1:10881";
    desktopUserOnly =
      desktopUser.home.username == "zhb"
      && !(desktopCfg.systemd.services ? pi-roam)
      && !(desktopUnit.Service ? User)
      && desktopUnit.Install.WantedBy == [ "default.target" ];
    desktopUsesPinnedPackage =
      builtins.any (p: p.outPath == package.outPath) desktopUser.home.packages
      && desktopUnit.Service.Type == "exec"
      && desktopUnit.Service.ExecStart == [ "${lib.getExe package} server --pi default --port 8799" ];
    desktopUserConfig =
      builtins.all (v: !(lib.hasPrefix "XDG_CONFIG_HOME=" v)) desktopUnit.Service.Environment
      && !(desktopUser.xdg.configFile ? "pi/server/default/pi.json");
    desktopSharesPiModelProfile =
      desktopUser.dotfiles.pi.modelProfile == "newapi"
      &&
        desktopUser.xdg.configFile."pi/server/default/models.json".source
        == desktopUser.home.file.".pi/agent/models.json".source;
    desktopRestart = desktopUnit.Service.Restart == "always" && desktopUnit.Service.UMask == "0077";
    pinnedRelease = package.version == "1.12.0-build.${package.release.build}";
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

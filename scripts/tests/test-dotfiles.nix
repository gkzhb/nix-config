# Pure module evaluation only; does not build packages or activate HOME.
# nix eval --accept-flake-config --impure --json --file scripts/tests/test-dotfiles.nix
let
  flake = builtins.getFlake (toString ../..);
  inherit (flake.inputs.nixpkgs) lib;
  mkHome =
    system: modules:
    flake.inputs.home-manager.lib.homeManagerConfiguration {
      pkgs = flake.inputs.nixpkgs.legacyPackages.${system};
      inherit modules;
    };
  common = {
    imports = [ ../../modules/home-manager/dotfiles.nix ];
    home = {
      username = "dotfiles-test";
      homeDirectory = "/tmp/dotfiles-test";
      stateVersion = "25.11";
    };
    dotfiles = {
      enable = true;
      root = "/tmp/editable-dotfiles";
    };
  };
  darwin = mkHome "aarch64-darwin" [
    common
    { programs.fish.enable = true; }
  ];
  linux = mkHome "x86_64-linux" [ common ];
  overridden = mkHome "aarch64-darwin" [
    common
    {
      dotfiles.configLinks.kitty = lib.mkForce null;
      dotfiles.configLinks.nvim = ".config/custom-nvim";
      dotfiles.homeLinks.".pi/agent/settings.json" = lib.mkForce null;
    }
  ];
  disabled = mkHome "aarch64-darwin" [
    common
    { dotfiles.enable = lib.mkForce false; }
  ];
  devbox = flake.systemConfigs.devbox.config;
  devboxHome = devbox.home-manager.users."zhanghaibin.zhb";
  zhbNixos = flake.nixosConfigurations.zhb-nixos.config;
  zhbHome = zhbNixos.home-manager.users.zhb;
  homeNixos = flake.nixosConfigurations.home-nixos.config;
  homeNixosHome = homeNixos.home-manager.users.zhb;
  mac = mkHome "aarch64-darwin" [
    ../../hosts/gkzhb-mbp/user.nix
    ({ pkgs, ... }: {
      home.homeDirectory = "/Users/bytedance";
      _module.args.darwinConfig.programs.fish.package = pkgs.fish;
    })
  ];
  profiled = mkHome "aarch64-darwin" [
    common
    {
      dotfiles.pi = {
        enable = true;
        modelProfile = "magpie";
        defaultProvider = "magpie";
        defaultModel = "auto/gpt-6.1-sol";
      };
    }
  ];
  syncPackages = home: lib.filter (package: package.name == "pi-sync-settings") home.home.packages;
  shepherdrPackages =
    home: lib.filter (package: package.name == "pi-sync-shepherdr") home.home.packages;
  profiledHomes = [
    {
      home = homeNixosHome;
      profile = "newapi";
      provider = "newapi";
      model = "gpt-6.2-sol";
      worker = "newapi/ds-v4-flash";
      scope = [
        "newapi/**"
        "magpie/**"
      ];
    }
    {
      home = mac.config;
      profile = "magpie";
      provider = "magpie";
      model = "auto/gpt-6.1-sol";
      worker = null;
      scope = [ "magpie/**" ];
    }
    {
      home = devboxHome;
      profile = "byte";
      provider = "byte";
      model = "gpt-6.1-sol";
      worker = "byte/ds-v4-flash";
      scope = [
        "newapi/**"
        "magpie/**"
        "byte/**"
      ];
    }
    {
      home = zhbHome;
      profile = "newapi";
      provider = "newapi";
      model = "gpt-6.2-sol";
      worker = "newapi/ds-v4-flash";
      scope = [ "newapi/**" ];
    }
  ];
  links = darwin.config.dotfiles;
  roots = builtins.mapAttrs (system: home: {
    config = home.config.dotfiles.configLinks;
    home = home.config.dotfiles.homeLinks;
  }) { inherit darwin linux; };
  checks = {
    homeNixosIntegrated =
      homeNixosHome.dotfiles.enable
      && homeNixosHome.dotfiles.root == "/home/zhb/nix-config/dotfiles"
      && homeNixosHome.home.stateVersion == "25.11"
      && homeNixosHome.programs.fish.enable
      && homeNixosHome.xdg.configFile ? "fish/config.fish"
      && homeNixos.home-manager.useGlobalPkgs
      && homeNixos.home-manager.useUserPackages
      && homeNixos.home-manager.backupFileExtension == "before-home-manager"
      && !homeNixos.home-manager.overwriteBackup;
    homeNixosCocStateUnmanaged =
      !(homeNixosHome.xdg.configFile ? coc)
      && homeNixosHome.dotfiles.configLinks."coc/ultisnips" == ".config/coc/ultisnips"
      && !homeNixosHome.xdg.configFile."coc/ultisnips".force;
    zhbNixosIntegrated =
      zhbHome.dotfiles.enable
      && zhbHome.dotfiles.root == "/home/zhb/nix-config/dotfiles"
      && zhbHome.home.homeDirectory == "/home/zhb"
      && zhbHome.home.stateVersion == "26.11"
      && zhbHome.programs.fish.enable
      && zhbNixos.home-manager.useGlobalPkgs
      && zhbNixos.home-manager.useUserPackages
      && zhbNixos.home-manager.backupFileExtension == "before-home-manager";
    zhbCocStateUnmanaged =
      zhbHome.dotfiles.configLinks.coc == null
      && !(zhbHome.xdg.configFile ? coc)
      && zhbHome.dotfiles.configLinks."coc/ultisnips" == ".config/coc/ultisnips"
      && !zhbHome.xdg.configFile."coc/ultisnips".force;
    zhbNoUnrelatedServices = builtins.attrNames zhbHome.systemd.user.services == [ ];
    devboxIntegrated =
      devboxHome.dotfiles.enable
      && devboxHome.dotfiles.root == "/home/zhanghaibin.zhb/nix-config/dotfiles"
      && devboxHome.programs.fish.enable
      && devbox.home-manager.useGlobalPkgs
      && !devbox.users.users."zhanghaibin.zhb".enable;
    directoryNotRecursive = !darwin.config.xdg.configFile.nvim.recursive;
    noForcedOverwrite = !darwin.config.xdg.configFile.nvim.force;
    fishKeepsGeneratedConfig =
      darwin.config.xdg.configFile."fish/config.fish".source != null
      && !(links.configLinks ? "fish/config.fish");
    fishFileLinked = links.configLinks."fish/conf.d/common.fish" == ".config/fish/conf.d/common.fish";
    fishWorktreeFunctions =
      lib.all
        (
          home:
          lib.all
            (
              name:
              home.dotfiles.configLinks."fish/functions/${name}.fish" == ".config/fish/functions/${name}.fish"
              &&
                lib.hasInfix "${home.dotfiles.root}/.config/fish/functions/${name}.fish"
                  home.xdg.configFile."fish/functions/${name}.fish".source.buildCommand
              && !home.xdg.configFile."fish/functions/${name}.fish".force
              && !home.xdg.configFile."fish/functions/${name}.fish".recursive
            )
            [
              "worktree-cd"
              "worktree-session"
            ]
          &&
            lib.all
              (
                name:
                !(home.dotfiles.configLinks ? "fish/functions/${name}.fish")
                && !(home.xdg.configFile ? "fish/functions/${name}.fish")
              )
              [
                "tv-worktree"
                "tvn"
                "tvw"
              ]
        )
        [
          darwin.config
          linux.config
          mac.config
          devboxHome
          zhbHome
          homeNixosHome
        ];
    darwinOnly =
      !(linux.config.dotfiles.configLinks ? aerospace)
      && links.configLinks.aerospace == ".config/aerospace";
    hammerspoonLocation = links.homeLinks.".hammerspoon" == ".config/hammerspoon";
    noAgentState =
      !(links.homeLinks ? ".pi") && !(links.homeLinks ? ".pi/agent") && !(links.homeLinks ? ".claude");
    piConfigEntries = lib.all (name: links.homeLinks.${name} == name) [
      ".pi/agent/settings.json"
      ".pi/agent/models.json"
      ".pi/agent/hud-footer.json"
      ".pi/agent/extensions"
      ".pi/agent/system-prompts"
      ".pi/agent/shepherdr"
    ];
    piOnlyImmediateChildren =
      let
        names = lib.filter (name: lib.hasPrefix ".pi/" name) (builtins.attrNames links.homeLinks);
      in
      builtins.length names == 6 && lib.all (name: builtins.match "[.]pi/agent/[^/]+" name != null) names;
    piHudFooterLinked =
      lib.all
        (
          home:
          home.dotfiles.homeLinks.".pi/agent/hud-footer.json" == ".pi/agent/hud-footer.json"
          &&
            lib.hasInfix "${home.dotfiles.root}/.pi/agent/hud-footer.json"
              home.home.file.".pi/agent/hud-footer.json".source.buildCommand
          && !home.home.file.".pi/agent/hud-footer.json".force
          && !home.home.file.".pi/agent/hud-footer.json".recursive
        )
        [
          darwin.config
          linux.config
          devboxHome
        ];
    piStampUnmanaged =
      lib.all
        (
          home:
          !(home.dotfiles.homeLinks ? ".pi/agent/pi-stamp.json")
          && !(home.home.file ? ".pi/agent/pi-stamp.json")
          && !(lib.hasInfix "pi-stamp.json" home.home.activation.checkDotfiles.data)
        )
        [
          darwin.config
          linux.config
          devboxHome
        ];
    piEntriesNotForcedOrRecursive = lib.all (
      name:
      let
        file = darwin.config.home.file.${name};
      in
      !file.force && !file.recursive
    ) (lib.filter (name: lib.hasPrefix ".pi/" name) (builtins.attrNames links.homeLinks));
    piLinuxConfig =
      linux.config.dotfiles.homeLinks.".pi/agent/settings.json" == ".pi/agent/settings.json";
    piOutOfStoreSource =
      lib.hasInfix "/tmp/editable-dotfiles/.pi/agent/settings.json"
        darwin.config.home.file.".pi/agent/settings.json".source.buildCommand;
    piDirectoryOutOfStoreSource =
      lib.hasInfix "/tmp/editable-dotfiles/.pi/agent/extensions"
        darwin.config.home.file.".pi/agent/extensions".source.buildCommand;
    piMappingCanBeDisabled = !(overridden.config.home.file ? ".pi/agent/settings.json");
    piHostProfiles = lib.all (
      {
        home,
        profile,
        provider,
        model,
        worker,
        scope,
      }:
      let
        source = ".pi/agent/model-profiles/${profile}.json";
        activation = home.home.activation.checkDotfiles.data;
        target = home.home.file.".pi/agent/models.json";
        inherit (home.home.activation)
          checkPiSettings
          syncPiSettings
          checkPiShepherdr
          syncPiShepherdr
          ;
        shepherdr = home.home.file.".pi/agent/shepherdr";
        shepherdrSync = builtins.head (shepherdrPackages home);
        configuredModels = builtins.toJSON {
          general = "${provider}/${model}";
          reviewer = "${provider}/${model}";
          explorer = if worker == null then "${provider}/${model}" else worker;
        };
      in
      home.dotfiles.pi.enable
      && home.dotfiles.pi.modelProfile == profile
      && home.dotfiles.pi.defaultProvider == provider
      && home.dotfiles.pi.defaultModel == model
      && home.dotfiles.pi.workerModel == worker
      && home.dotfiles.pi.enabledModels == scope
      && home.dotfiles.homeLinks.".pi/agent/models.json" == source
      && lib.hasInfix "${home.dotfiles.root}/${source}" target.source.buildCommand
      && !target.force
      && home.dotfiles.homeLinks.".pi/agent/settings.json" == null
      && !(home.home.file ? ".pi/agent/settings.json")
      && lib.hasInfix ".pi/agent/settings.shared.json" activation
      && lib.hasInfix source activation
      && checkPiSettings.before == [ "writeBoundary" ]
      && checkPiSettings.after == [ "checkDotfiles" ]
      && lib.hasInfix " --check " checkPiSettings.data
      && syncPiSettings.after == [ "linkGeneration" ]
      && lib.hasInfix "run " syncPiSettings.data
      && lib.hasInfix "/bin/pi-sync-settings " syncPiSettings.data
      && home.dotfiles.homeLinks.".pi/agent/shepherdr" == null
      && lib.hasInfix "${home.home.homeDirectory}/.pi/agent/.shepherdr-rendered" shepherdr.source.buildCommand
      && !shepherdr.force
      && !shepherdr.recursive
      && lib.hasInfix ".pi/agent/shepherdr" activation
      && checkPiShepherdr.before == [ "writeBoundary" ]
      && checkPiShepherdr.after == [ "checkDotfiles" ]
      && lib.hasInfix "/bin/pi-sync-shepherdr --check" checkPiShepherdr.data
      && syncPiShepherdr.before == [ "linkGeneration" ]
      && syncPiShepherdr.after == [ "writeBoundary" ]
      && lib.hasInfix "run " syncPiShepherdr.data
      && lib.hasInfix "/bin/pi-sync-shepherdr" syncPiShepherdr.data
      && lib.hasInfix configuredModels shepherdrSync.text
    ) profiledHomes;
    piShepherdrDefaultsToPiModel =
      profiled.config.dotfiles.pi.workerModel == null
      && lib.hasInfix ''"explorer":"magpie/auto/gpt-6.1-sol"'' (builtins.head (
        shepherdrPackages profiled.config
      )).text;
    piLegacyDoesNotSync =
      !(darwin.config.home.activation ? syncPiSettings)
      && !(darwin.config.home.activation ? syncPiShepherdr)
      && shepherdrPackages darwin.config == [ ];
    piSyncInstalled = builtins.length (syncPackages profiled.config) == 1;
    piSyncNotInstalledInLegacyConfig = syncPackages darwin.config == [ ];
    piEmptyDefaultScope = profiled.config.dotfiles.pi.enabledModels == [ ];
    piDisabledHasNoLinks = !(disabled.config.home.file ? ".pi/agent/settings.json");
    noOpenCode =
      !(lib.any (name: lib.hasPrefix "opencode" name) (builtins.attrNames links.configLinks));
    tuiosDirectory =
      lib.all
        (
          home:
          home.config.dotfiles.configLinks.tuios == ".config/tuios"
          && !home.config.xdg.configFile.tuios.recursive
          && !home.config.xdg.configFile.tuios.force
          && !(lib.any (name: lib.hasPrefix "tuios/" name) (
            builtins.attrNames home.config.dotfiles.configLinks
          ))
          && lib.hasInfix "/tmp/editable-dotfiles/.config/tuios" home.config.xdg.configFile.tuios.source.buildCommand
        )
        [
          darwin
          linux
        ];
    tuiosDisabledHasNoLinks = !(disabled.config.xdg.configFile ? tuios);
    uvSharedDirectory =
      lib.all
        (
          home:
          home.dotfiles.configLinks.uv == ".config/uv"
          && home.xdg.configFile ? uv
          && !home.xdg.configFile.uv.force
          && !home.xdg.configFile.uv.recursive
          && lib.hasInfix "${home.dotfiles.root}/.config/uv" home.xdg.configFile.uv.source.buildCommand
        )
        [
          darwin.config
          linux.config
          mac.config
          zhbHome
        ];
    uvDevboxOnlyOverride =
      devboxHome.dotfiles.configLinks.uv == null
      && !(devboxHome.xdg.configFile ? uv)
      && lib.hasInfix "/run/secrets/uv-config" devboxHome.xdg.configFile."uv/uv.toml".source.buildCommand;
    televisionDirectory =
      !darwin.config.xdg.configFile.television.recursive
      && !darwin.config.xdg.configFile.television.force
      && !(lib.any (name: lib.hasPrefix "television/" name) (builtins.attrNames links.configLinks));
    overrideSource = overridden.config.dotfiles.configLinks.nvim == ".config/custom-nvim";
    excludeMapping = !(overridden.config.xdg.configFile ? kitty);
    disabledHasNoLinks = !(disabled.config.xdg.configFile ? nvim);
    missingSourceCheck = builtins.elem "checkLinkTargets" darwin.config.home.activation.checkDotfiles.before;
    outOfStoreSource = darwin.config.xdg.configFile.nvim.source != null;
    aliasUsesCheckout = lib.hasInfix "git -C /tmp/editable-dotfiles" darwin.config.programs.fish.interactiveShellInit;
  };
  failures = builtins.attrNames (lib.filterAttrs (_: passed: !passed) checks);
in
assert lib.assertMsg (
  failures == [ ]
) "Failed dotfiles checks: ${lib.concatStringsSep ", " failures}";
{
  inherit checks roots;
  # Forcing the activation derivation checks Home Manager assertions as well.
  activationDrv = darwin.activationPackage.drvPath;
  homeNixosActivationDrv = homeNixosHome.home.activationPackage.drvPath;
  profiledActivationDrv = profiled.activationPackage.drvPath;
  syncSettingsDrv = (builtins.head (syncPackages profiled.config)).drvPath;
  symlink = {
    drvPath = darwin.config.xdg.configFile.nvim.source.drvPath;
    target = darwin.config.xdg.configFile.nvim.source.target or null;
  };
}

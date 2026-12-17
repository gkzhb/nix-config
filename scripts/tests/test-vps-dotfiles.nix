# Evaluate the integrated VPS Home Manager config without activating it.
# nix eval --accept-flake-config --impure --json --file scripts/tests/test-vps-dotfiles.nix
let
  flake = builtins.getFlake (toString ../..);
  inherit (flake.inputs.nixpkgs) lib;
  system = flake.systemConfigs.gkzhb-vps.config;
  manager = system.home-manager;
  home = manager.users.zhb;
  inherit (home.dotfiles) root;
  checks = {
    existingIntegration =
      manager.useGlobalPkgs
      && !manager.useUserPackages
      && manager.enableLegacyProfileManagement
      && !manager.startAsUserService
      && !system.users.users.zhb.enable
      && home.home.stateVersion == "25.11"
      && system.systemd.services.home-manager-zhb.serviceConfig.User == "zhb"
      && home.systemd.user.services ? magpie;
    nonDestructiveBackup =
      manager.backupFileExtension == "before-home-manager" && !manager.overwriteBackup;
    checkout =
      home.dotfiles.enable
      && root == "/home/zhb/nix-config/dotfiles"
      && lib.hasInfix "${root}/.config/nvim" home.xdg.configFile.nvim.source.buildCommand
      && !home.xdg.configFile.nvim.force;
    fishUsesCheckout =
      home.programs.fish.enable
      && home.xdg.configFile ? "fish/config.fish"
      && lib.hasInfix "git -C ${root}" home.programs.fish.interactiveShellInit
      && !(home.xdg.configFile ? "fish/functions/tvn.fish");
    cocOnlyLinksSnippets =
      !(home.xdg.configFile ? coc)
      &&
        lib.hasInfix "${root}/.config/coc/ultisnips"
          home.xdg.configFile."coc/ultisnips".source.buildCommand;
    hudFooterUsesCheckout =
      let
        target = home.home.file.".pi/agent/hud-footer.json";
      in
      lib.hasInfix "${root}/.pi/agent/hud-footer.json" target.source.buildCommand
      && !target.force
      && !target.recursive;
    piStateStaysLocal =
      !home.dotfiles.pi.enable
      && !(home.home.activation ? syncPiSettings)
      && lib.all (name: !(home.home.file ? ${name})) [
        ".pi/agent"
        ".pi/agent/settings.json"
        ".pi/agent/models.json"
        ".pi/agent/auth.json"
        ".pi/agent/pi-stamp.json"
      ]
      &&
        lib.hasInfix "${root}/.pi/agent/extensions"
          home.home.file.".pi/agent/extensions".source.buildCommand;
  };
  failures = builtins.attrNames (lib.filterAttrs (_: passed: !passed) checks);
in
assert lib.assertMsg (
  failures == [ ]
) "Failed VPS dotfiles checks: ${lib.concatStringsSep ", " failures}";
{
  inherit checks;
  activationDrv = home.home.activationPackage.drvPath;
}

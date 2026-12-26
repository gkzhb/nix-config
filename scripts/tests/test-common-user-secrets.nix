# Real Home Manager / sops-nix module evaluation, without decrypting or activating.
# nix eval --accept-flake-config --impure --json --file scripts/tests/test-common-user-secrets.nix
let
  flake = builtins.getFlake (toString ../..);
  inherit (flake.inputs.nixpkgs) lib;
  pkgs = flake.inputs.nixpkgs.legacyPackages.aarch64-darwin;
  mkHome =
    ntfy:
    flake.inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      modules = [
        ../../modules/home-manager/dotfiles.nix
        {
          home = {
            username = "ntfy-test";
            homeDirectory = "/Users/ntfy-test";
            stateVersion = "25.11";
          };
          dotfiles = {
            enable = true;
            pi.ntfy = ntfy;
          };
        }
      ];
    };
  enabled = (mkHome { enable = true; }).config;
  disabled = (mkHome { enable = false; }).config;
  custom =
    (mkHome {
      enable = true;
      secretPath = "/run/secrets/custom-ntfy";
    }).config;
  system = flake.inputs.nix-darwin.lib.darwinSystem {
    system = "aarch64-darwin";
    modules = [
      flake.inputs.sops-nix.darwinModules.sops
      (import ../../modules/sops/common-user-secrets.nix { user = "ntfy-test"; })
      {
        system.stateVersion = 6;
        users.users.ntfy-test.home = "/Users/ntfy-test";
      }
    ];
  };
  # Import the working-tree host entry directly so newly created, untracked
  # modules are visible during validation without changing the Git index.
  mac =
    (import ../../flake/hosts/darwin.nix {
      inputs = flake.inputs;
      self = flake;
    }).flake.darwinConfigurations.gkzhb-MBP.config;
  devbox =
    (import ../../flake/hosts/system.nix { inputs = flake.inputs; }).flake.systemConfigs.devbox.config;
  devboxHome = devbox.home-manager.users."zhanghaibin.zhb";
  devboxSecret = devbox.sops.secrets.common-ntfy;
  devboxFile = devboxHome.home.file.".pi/agent/ntfy.json";
  devboxService = devbox.systemd.services."home-manager-zhanghaibin.zhb";
  local = flake.nixosConfigurations.zhb-nixos.config;
  localHome = local.home-manager.users.zhb;
  localSecret = local.sops.secrets.common-ntfy;
  localFile = localHome.home.file.".pi/agent/ntfy.json";
  localService = local.systemd.services.home-manager-zhb;
  secret = system.config.sops.secrets.common-ntfy;
  file = enabled.home.file.".pi/agent/ntfy.json";
  bad = mkHome {
    enable = true;
    secretPath = "/nix/store/not-a-runtime-secret";
  };
  checks = {
    macBacksUpExistingFiles =
      mac.home-manager.backupFileExtension == "before-home-manager" && !mac.home-manager.overwriteBackup;
    devboxNtfyEnabled = devboxHome.dotfiles.pi.ntfy.enable;
    devboxSharedSecret =
      builtins.baseNameOf devboxSecret.sopsFile == "common.yaml"
      && devboxSecret.key == "ntfy"
      && devboxSecret.format == "yaml";
    devboxPrivateRuntimeSecret =
      devboxSecret.path == "/run/secrets/common-ntfy"
      && devboxSecret.owner == "zhanghaibin.zhb"
      && devboxSecret.mode == "0400";
    devboxExistingAgeIdentity =
      devbox.sops.age.keyFile == "/home/zhanghaibin.zhb/.config/sops/age/keys.txt";
    devboxRuntimeLink = lib.hasInfix devboxSecret.path devboxFile.source.buildCommand;
    devboxNoPlaintextOrForcedOverwrite =
      devboxFile.text == null
      && !devboxFile.force
      && !devboxFile.recursive
      && !(devboxHome.dotfiles.homeLinks ? ".pi/agent/ntfy.json");
    devboxBacksUpExistingFile =
      devbox.home-manager.backupFileExtension == "before-home-manager"
      && !devbox.home-manager.overwriteBackup;
    devboxDecryptionBeforeHome =
      builtins.elem "sops-install-secrets.service" devboxService.after
      && builtins.elem "sops-install-secrets.service" devboxService.requires;
    devboxChecksReadableSecret =
      builtins.elem "checkLinkTargets" devboxHome.home.activation.checkNtfyConfig.before
      && lib.hasInfix "! -r /run/secrets/common-ntfy" devboxHome.home.activation.checkNtfyConfig.data;
    devboxModelProfilePreserved = devboxHome.dotfiles.pi.modelProfile == "byte";
    localNtfyEnabled = localHome.dotfiles.pi.ntfy.enable;
    localPrivateSharedSecret =
      builtins.baseNameOf localSecret.sopsFile == "common.yaml"
      && localSecret.key == "ntfy"
      && localSecret.path == "/run/secrets/common-ntfy"
      && localSecret.owner == "zhb"
      && localSecret.mode == "0400"
      && local.sops.age.keyFile == "/home/zhb/.config/sops/age/keys.txt";
    localSafeRuntimeLink =
      lib.hasInfix localSecret.path localFile.source.buildCommand
      && localFile.text == null
      && !localFile.force
      && local.home-manager.backupFileExtension == "before-home-manager"
      && !local.home-manager.overwriteBackup;
    localDecryptionBeforeHome =
      if local.sops.useSystemdActivation then
        builtins.elem "sops-install-secrets.service" localService.after
        && builtins.elem "sops-install-secrets.service" localService.requires
      else
        lib.hasInfix "sops-install-secrets" local.system.activationScripts.setupSecrets.text
        && !(builtins.elem "sops-install-secrets.service" localService.requires);
    localChecksReadableSecret =
      builtins.elem "checkLinkTargets" localHome.home.activation.checkNtfyConfig.before
      && lib.hasInfix localSecret.path localHome.home.activation.checkNtfyConfig.data;
    macNtfyEnabled = mac.home-manager.users.bytedance.dotfiles.pi.ntfy.enable;
    macSecretOwner = mac.sops.secrets.common-ntfy.owner == "bytedance";
    encryptedSharedSource = builtins.baseNameOf secret.sopsFile == "common.yaml";
    intactJsonSecret = secret.key == "ntfy" && secret.format == "yaml";
    restrictedRuntimeSecret =
      secret.path == "/run/secrets/common-ntfy" && secret.owner == "ntfy-test" && secret.mode == "0400";
    userAgeKey = system.config.sops.age.keyFile == "/Users/ntfy-test/.config/sops/age/keys.txt";
    runtimeHomeLink = lib.hasInfix "/run/secrets/common-ntfy" file.source.buildCommand;
    noForcedOverwrite = !file.force && !file.recursive;
    noPlaintextInStore = file.text == null && !(enabled.dotfiles.homeLinks ? ".pi/agent/ntfy.json");
    independentOfModelProfiles = !enabled.dotfiles.pi.enable;
    disabledLeavesFileUnmanaged = !(disabled.home.file ? ".pi/agent/ntfy.json");
    customRuntimePath =
      lib.hasInfix "/run/secrets/custom-ntfy"
        custom.home.file.".pi/agent/ntfy.json".source.buildCommand;
    # Home Manager validates assertions before exposing config. Catch the
    # expected failure rather than trying to inspect the rejected config.
    rejectStorePath = !(builtins.tryEval bad.activationPackage.drvPath).success;
  };
  failures = builtins.attrNames (lib.filterAttrs (_: passed: !passed) checks);
in
assert lib.assertMsg (
  failures == [ ]
) "Failed common secret checks: ${lib.concatStringsSep ", " failures}";
{
  inherit checks;
  activationDrv = (mkHome { enable = true; }).activationPackage.drvPath;
}

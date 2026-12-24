{ config, ... }:
let
  user = "zhanghaibin.zhb";
  secret = config.sops.secrets.common-ntfy;
in
{
  imports = [
    (import ../../../modules/sops/common-user-secrets.nix { inherit user; })
  ];

  # Match MBP: preserve the existing local ntfy.json on first takeover, and
  # never overwrite an earlier backup. No plaintext is rendered in Nix store.
  home-manager.backupFileExtension = "before-home-manager";
  home-manager.overwriteBackup = false;
  home-manager.users.${user} =
    { lib, ... }:
    {
      home.activation.checkNtfyConfig = lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
        if [[ ! -r ${lib.escapeShellArg secret.path} ]]; then
          echo "Decrypted ntfy config is unavailable; check sops-install-secrets.service." >&2
          exit 1
        fi
      '';
    };

  systemd.services."home-manager-${user}" = {
    after = [ "sops-install-secrets.service" ];
    requires = [ "sops-install-secrets.service" ];
  };
}

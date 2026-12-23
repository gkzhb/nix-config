# Import from a NixOS, nix-darwin or System Manager host with sops-nix enabled:
#   (import ../../modules/sops/common-user-secrets.nix { user = "bytedance"; })
# Each host key is a recipient of common.yaml; host-specific files stay separate.
{ user }:
{ config, lib, ... }:
let
  home = config.users.users.${user}.home;
in
{
  sops = {
    age.keyFile = lib.mkDefault "${home}/.config/sops/age/keys.txt";
    secrets.common-ntfy = {
      sopsFile = ../../secrets/common.yaml;
      format = "yaml";
      # Keep the complete JSON document encrypted as one string. No secret
      # interpolation or JSON escaping is performed during Nix evaluation.
      key = "ntfy";
      path = "/run/secrets/common-ntfy";
      owner = user;
      mode = "0400";
    };
  };
}

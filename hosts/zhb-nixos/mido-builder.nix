{ config, pkgs, ... }:

let
  builder = "nix-builder-mido";
in
{
  # NixOS adds aarch64-linux to extra-platforms and maps QEMU into the sandbox.
  boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

  users.groups.${builder} = { };
  users.users.${builder} = {
    isSystemUser = true;
    group = builder;
    shell = pkgs.bash;
    openssh.authorizedKeys.keys = [
      ''restrict,from="100.64.0.15",command="${config.nix.package}/bin/nix-daemon --stdio" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAID46B8S9Y4tyeyhKoK+TnPIzWKzvtAVLQdpRnTP0ri+D mido-nix-builder''
    ];
  };

  services.openssh.settings.AllowUsers = [ "${builder}@100.64.0.15" ];
  # A Nix trusted user is effectively root-equivalent, even with forced SSH commands.
  nix.settings.trusted-users = [ builder ];
}

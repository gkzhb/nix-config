{ config, ... }:

{
  # Only mido's existing host key can decrypt this dedicated SSH identity.
  sops.age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
  sops.gnupg.sshKeyPaths = [ ];
  sops.secrets.mido-builder-ssh = {
    sopsFile = ../../../secrets/mido-builder.json;
    # The JSON envelope was produced by SOPS in binary mode; install raw key bytes.
    format = "binary";
    key = "";
    owner = "root";
    group = "root";
    mode = "0400";
  };

  # Keep the nix.buildMachines-generated content, but allow root to edit the
  # local copy between switches. Each switch reinstalls the declared contents.
  environment.etc."nix/machines" = {
    mode = "0644";
    replaceExisting = true;
  };

  nix = {
    distributedBuilds = true;
    settings = {
      builders = "@/etc/nix/machines";
      builders-use-substitutes = true;
    };
    buildMachines = [
      {
        protocol = "ssh-ng";
        hostName = "100.64.0.16";
        sshUser = "nix-builder-mido";
        sshKey = config.sops.secrets.mido-builder-ssh.path;
        systems = [ "aarch64-linux" ];
        maxJobs = 2;
        supportedFeatures = [ "big-parallel" ];
        # Base64-encoded SSH host public key of zhb-nixos, verified locally.
        publicHostKey = "c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSUNOVVZCanJPZ3lkK095S3N0azlBRSsxZG1CWi9xNkNwQnZKWXZncjh6ejc=";
      }
    ];
  };
}

{ ... }:

{
  home = {
    username = "zhb";
    homeDirectory = "/home/zhb";
    stateVersion = "25.11";
  };

  imports = [
    ../../modules/home-manager/dotfiles.nix
    ./new-api.nix
    ./user-systemd.nix
  ];

  dotfiles = {
    enable = true;
    configLinks = {
      # Leave CoC extensions and runtime state in HOME.
      coc = null;
      "coc/ultisnips" = ".config/coc/ultisnips";
      # Not enabled on the VPS.
      "fish/functions/tvn.fish" = null;
    };
    homeLinks = {
      # Keep this host's Pi model catalog and settings writable and local.
      ".pi/agent/settings.json" = null;
      ".pi/agent/models.json" = null;
    };
  };

  programs.home-manager.enable = true;
  programs.fish.enable = true;
}

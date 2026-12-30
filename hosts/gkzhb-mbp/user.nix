{
  config,
  pkgs,
  darwinConfig,
  ...
}:

{
  imports = [ ../../modules/home-manager/dotfiles.nix ];

  dotfiles = {
    enable = true;
    root = "${config.home.homeDirectory}/nix-config/dotfiles";
    pi = {
      enable = true;
      ntfy.enable = true;
      modelProfile = "magpie";
      defaultProvider = "magpie";
      defaultModel = "auto/gpt-6.1-sol";
      # workerModel = "magpie/auto/deepseek-v4.1-flash-1214";
      enabledModels = [ "magpie/**" ];
    };
  };

  # Home Manager needs a bit of information about you and the
  # paths it should manage.
  home = {
    username = "bytedance";
    sessionVariables.XDG_CONFIG_HOME = "${config.home.homeDirectory}/.config";
    packages = [ pkgs.pi-roam ];

    # This value determines the Home Manager release that your
    # configuration is compatible with. This helps avoid breakage
    # when a new Home Manager release introduces backwards
    # incompatible changes.
    #
    # You can update Home Manager without changing this value. See
    # the Home Manager release notes for a list of state version
    # changes in each release.
    stateVersion = "25.11";
  };

  # Roam and Pi CLI share the host's Magpie catalog, not login credentials.
  xdg.configFile."pi/server/default/models.json".source =
    config.home.file.".pi/agent/models.json".source;

  # Let Home Manager install and manage itself.
  programs = {
    home-manager.enable = true;

    fish = {
      enable = true;
      package = darwinConfig.programs.fish.package;
      shellInit = ''
        set -gx LESSCHARSET utf-8
      '';
    };

    neovim = {
      enable = false;
      withPython3 = true;
      extraPython3Packages =
        ps: with ps; [
          pynvim
          # other required python packages
          ruff
          ty
        ];
    };
  };
}

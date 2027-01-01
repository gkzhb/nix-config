{
  config,
  pkgs,
  darwinConfig,
  ...
}:
let
  # Both npm archives are ready-to-load source trees; Roam supplies their peers.
  roamPlugin =
    name: version: hash:
    pkgs.fetchzip {
      name = "${name}-${version}";
      url = "https://registry.npmjs.org/@gkzhb/${name}/-/${name}-${version}.tgz";
      inherit hash;
    };
in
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

  xdg.configFile = {
    # Roam and Pi CLI share the host's Magpie catalog, not login credentials.
    "pi/server/default/models.json".source = config.home.file.".pi/agent/models.json".source;

    # Link each whole directory. Roam follows directory links, but expects the
    # manifest and facet files to live inside the plugin's resolved directory.
    "pi/server/default/plugins/gkzhb.sessiontitles".source =
      roamPlugin "pi-roam-session-titles" "0.1.0"
        "sha256-KeQh4cQfCqwukh50zJZD/o13kYUZBGvsDJQIdiggg8Y=";
    "pi/server/default/plugins/gkzhb.ntfy".source =
      roamPlugin "pi-roam-ntfy" "0.1.0"
        "sha256-xFYXSEGJA+JEbjg9J1aMClTcAEMN7OaA1EzHkkMVV0A=";
  };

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

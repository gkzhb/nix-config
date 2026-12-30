{ inputs, self, ... }:
let
  inherit (inputs) nix-darwin home-manager sops-nix;
  inherit (import ../overlays.nix { inherit inputs; })
    edge-overlay
    llm-agents-overlay
    local-packages
    ;
in
{
  flake.darwinConfigurations = {
    "gkzhb-MBP" = nix-darwin.lib.darwinSystem {
      modules = [
        {
          nixpkgs.overlays = [
            llm-agents-overlay
            edge-overlay
            local-packages
          ];
        }
        ../../hosts/gkzhb-mbp/configuration.nix
        ({ pkgs, ... }: {
          environment.systemPackages = [
            inputs.deslop-please.packages.${pkgs.stdenv.hostPlatform.system}.default
          ];
        })
        sops-nix.darwinModules.sops
        home-manager.darwinModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          # Preserve unmanaged targets (including the old ntfy.json) on takeover.
          # An existing backup is never overwritten; resolve that conflict first.
          home-manager.backupFileExtension = "before-home-manager";
          home-manager.users.bytedance = ../../hosts/gkzhb-mbp/user.nix;

          # Optionally, use home-manager.extraSpecialArgs to pass
          # arguments to home.nix
        }
      ];
      specialArgs = {
        inherit self; # codebase-memory-mcp;
      };
    };
  };
}

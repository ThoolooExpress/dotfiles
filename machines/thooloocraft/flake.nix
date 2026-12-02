{
  description = "thooloocraft (Personal Linux Server)";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hermes-agent = {
      url = "github:NousResearch/hermes-agent";
      # TODO: Switch back to follows when https://github.com/NousResearch/hermes-agent/pull/152542 merges and reaches unstable.
      inputs.nixpkgs.url = "github:NixOS/nixpkgs/f9a75f41be3a74eab55d3a7679d34ad6cc0da977"; # patchelf 0.19.2
    };
    modules.url = "path:../../modules";
    secrets = {
      url = "path:../../secrets";
      flake = false;
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      agenix,
      lanzaboote,
      modules,
      secrets,
      hermes-agent,
      ...
    }:
    let
      lib = nixpkgs.lib;
    in
    {
      homeConfigurations = {
        "thoolooexpress@thooloocraft" = home-manager.lib.homeManagerConfiguration {
          pkgs = import nixpkgs {
            system = "x86_64-linux";
            config.allowUnfree = true;
          };
          extraSpecialArgs = {
            inherit modules;
          };
          modules = [ ./home ];
        };
      };

      nixosConfigurations = {
        thooloocraft = lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = {
            inherit modules secrets;
          };
          modules = [
            ./host
            agenix.nixosModules.default
            {
              environment.systemPackages = [ agenix.packages.x86_64-linux.default ];
            }
            lanzaboote.nixosModules.lanzaboote
            hermes-agent.nixosModules.default
          ];
        };
      };
    };
}

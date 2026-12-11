{
  description = "thooloohive (gaming pc / workstation)";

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
    nix-vscode-extensions = {
      url = "github:nix-community/nix-vscode-extensions/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.0.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    modules.url = "path:../../modules";
    secrets = {
      url = "path:../../secrets";
      flake = false;
    };
    llm-agents = {
      url = "github:numtide/llm-agents.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      agenix,
      nix-vscode-extensions,
      modules,
      secrets,
      lanzaboote,
      llm-agents,
      ...
    }:
    let
      lib = nixpkgs.lib;
    in
    {
      nixosConfigurations = {
        thooloohive = lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = {
            inherit modules secrets;
          };
          modules = [
            ./host
            agenix.nixosModules.default
            {
              nixpkgs.overlays = [
                llm-agents.overlays.shared-nixpkgs
                nix-vscode-extensions.overlays.default
              ];
              environment.systemPackages = [ agenix.packages.x86_64-linux.default ];
            }
            lanzaboote.nixosModules.lanzaboote
            home-manager.nixosModules.default
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                extraSpecialArgs = { inherit modules; };
                users.thoolooexpress = ./home;
              };
            }
          ];
        };
      };
    };
}

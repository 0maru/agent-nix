{
  description = "Agent environments for Apple silicon and x86-64 Linux";

  inputs = {
    nixpkgs.url = "https://channels.nixos.org/nixos-26.05/nixexprs.tar.xz";
    home-manager = {
      url = "tarball+https://codeload.github.com/nix-community/home-manager/tar.gz/8427ce843886296bcba163ed3c6ed4368a676362";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/stable.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { nixpkgs, home-manager, rex, ... }:
    let
      inherit (nixpkgs) lib;
      systems = [ "aarch64-darwin" "x86_64-linux" ];
      profiles = [ "minimal" "frontend" "mobile" ];
      pkgsFor = system: import nixpkgs {
        inherit system;
        config.allowUnfreePredicate = pkg: lib.getName pkg == "claude-code";
      };
      mkHome = system: profile:
        home-manager.lib.homeManagerConfiguration {
          pkgs = pkgsFor system;
          modules = [
            rex.homeManagerModules.default
            ./home.nix
            {
              home.username = "agent";
              home.homeDirectory = if system == "aarch64-darwin" then "/Users/agent" else "/home/agent";
              home.stateVersion = "26.05";
              agent.profile = profile;
            }
          ];
        };
      homes = lib.genAttrs systems (system: lib.genAttrs profiles (mkHome system));
    in {
      homeModules.default = {
        imports = [ rex.homeManagerModules.default ./home.nix ];
      };
      homeConfigurations = lib.listToAttrs (lib.concatMap (system:
        map (profile: lib.nameValuePair "${profile}-${system}" homes.${system}.${profile}) profiles
      ) systems);
      devShells.x86_64-linux.ci = let pkgs = pkgsFor "x86_64-linux"; in
        pkgs.mkShellNoCC {
          packages = with pkgs; [ shellcheck actionlint gitleaks ];
        };
      checks = lib.genAttrs systems (system:
        lib.mapAttrs' (profile: home:
          lib.nameValuePair "home-${profile}" home.activationPackage
        ) homes.${system}
      );
    };
}

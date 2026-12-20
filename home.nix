{ config, lib, pkgs, ... }:
let
  profile = config.agent.profile;
  developer = profile != "minimal";
  mobile = profile == "mobile";
  sdk = "${config.home.homeDirectory}/.local/share/agent-nix/android-sdk";
in {
  options.agent.profile = lib.mkOption {
    type = lib.types.enum [ "minimal" "frontend" "mobile" ];
    default = "minimal";
    description = "Packages to install for the dedicated agent account.";
  };

  config = {
    programs.home-manager.enable = true;
    programs.rex = {
      enable = developer;
      sshGuard = false;
    };

    home.packages = with pkgs;
      [ git ripgrep fd jq ]
      ++ lib.optionals developer [ nodejs_24 pnpm codex claude-code ]
      ++ lib.optionals mobile [ jdk21_headless unzip ];

    # Keep the writable SDK and emulator images out of the Nix store.
    home.sessionVariables = lib.mkIf mobile {
      ANDROID_HOME = sdk;
      JAVA_HOME = pkgs.jdk21_headless.home;
    };
    home.sessionPath = lib.optionals mobile [
      "${sdk}/cmdline-tools/20.0/bin"
      "${sdk}/platform-tools"
      "${sdk}/emulator"
    ];
  };
}

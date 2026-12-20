{ config, lib, pkgs, ... }:
let
  profile = config.agent.profile;
  developer = profile != "minimal";
  mobile = profile == "mobile";
  mac = pkgs.stdenv.isDarwin;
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

    # Keep writable SDKs and per-project version selection outside the Nix store.
    programs.mise = lib.mkIf developer {
      enable = true;
      globalConfig.tools = {
        terraform = "1.17.3";
        opentofu = "1.13.2";
      } // lib.optionalAttrs mobile {
        flutter = "3.47.8"; # mise's HTTP backend downloads the stable SDK, including Dart.
      };
    };

    home.packages = with pkgs;
      [ git ripgrep fd jq ]
      ++ lib.optionals developer [
        gh ghq yq-go tmux tree unzip actionlint shellcheck gitleaks
        nodejs_24 pnpm codex claude-code agent-browser playwright-test
        python312 uv go awscli2 aws-cdk-cli google-cloud-sdk k9s
      ]
      ++ lib.optionals mobile [ jdk21_headless maestro ]
      ++ lib.optionals (mobile && mac) [ ruby (lib.hiPrio bundler) cocoapods ];

    home.sessionVariables = lib.optionalAttrs (developer && !mac) {
      # Reuse Playwright's Chromium on headless hosts without installing Chrome.
      AGENT_BROWSER_EXECUTABLE_PATH = "${pkgs.playwright-driver.components.chromium}/chrome-linux64/chrome";
    } // lib.optionalAttrs mobile {
      ANDROID_HOME = sdk;
      JAVA_HOME = pkgs.jdk21_headless.home;
    } // lib.optionalAttrs (mobile && mac) {
      DEVELOPER_DIR = "/Applications/Xcode.app/Contents/Developer";
    };
    home.sessionPath = lib.optional developer "${config.home.homeDirectory}/.local/share/mise/shims"
    ++ lib.optionals mobile [
      "${sdk}/cmdline-tools/20.0/bin"
      "${sdk}/platform-tools"
      "${sdk}/emulator"
    ];
    home.sessionVariablesExtra = lib.optionalString (developer && mac) ''
      export PATH="$PATH:/opt/homebrew/bin"
    '';
  };
}

# Focused macOS module checks for native agent launchers.
# Kept separately so the full x86_64-linux regression suite remains Linux-only.
{
  self,
  nixpkgs,
  home-manager,
  aiModule,
  src,
}:
let
  system = "aarch64-darwin";
  pkgs = import nixpkgs {
    inherit system;
    config.allowUnfree = true;
  };
  fixtures = import (src + "/lib/checks-fixtures.nix") {
    inherit pkgs home-manager aiModule;
  };
  hmConfig = fixtures.mkHmConfig [ { programs.ai.untrustedClis.enable = true; } ];
  hmConfigDarwinHerdr = fixtures.mkHmConfig [
    {
      programs.herdr.enable = true;
      services.herdr.hail = {
        enable = true;
        launchPrefix = [
          "runtime-secret-launcher"
          "run"
          "--"
        ];
        settings.slack.enabled = true;
      };
    }
  ];
  askAgentChecks =
    import (src + "/lib/checks/ask-agent.nix") {
      inherit pkgs src;
      inherit (fixtures) hmConfig hmConfigLitellmLocal;
    }
    // import (src + "/lib/checks/ask-agent-self-wiring.nix") {
      inherit pkgs src;
      inherit (fixtures) hmConfig hmConfigLitellmLocal;
    };
  mlxOmlxRuntimeChecks = import (src + "/lib/checks/mlx-omlx-runtime.nix") {
    inherit pkgs;
    inherit (fixtures) hmConfigStaticServing;
  };
  mlxCatalogChecks = import (src + "/lib/checks/mlx-catalog.nix") {
    inherit pkgs;
    inherit (fixtures) hmConfigCatalog;
  };
  mlxOmlxInstallSpecChecks = import (src + "/lib/checks/mlx-omlx-install-spec.nix") {
    inherit pkgs;
  };
  mlxCatalogRoleChecks = import (src + "/lib/checks/mlx-catalog-roles.nix") {
    inherit pkgs;
    inherit (fixtures) hmConfigSmallRole hmConfigDupRole;
  };
  antigravityCliChecks = import (src + "/lib/checks/antigravity-cli.nix") {
    inherit pkgs;
    inherit (fixtures) hmConfig mkHmConfig;
  };
in
{
  ${system} =
    askAgentChecks
    // (import (src + "/lib/checks/opencode.nix") { inherit pkgs hmConfig; })
    // (import (src + "/lib/checks/local-only-clis.nix") {
      inherit pkgs;
      inherit (fixtures) mkHmConfig;
    })
    // (import (src + "/lib/checks/codex-approvals.nix") {
      inherit pkgs;
      inherit (fixtures) hmConfig mkHmConfig;
    })
    // (import (src + "/lib/checks/litellm-local-subagents.nix") {
      inherit pkgs;
      inherit (fixtures) hmConfigLitellmSubagents;
    })
    // (import (src + "/lib/checks/copilot-settings.nix") {
      inherit pkgs;
      inherit (fixtures) mkHmConfig;
    })
    // (import (src + "/lib/checks/herdr.nix") {
      inherit pkgs hmConfig;
      hmConfigDarwin = hmConfigDarwinHerdr;
    })
    // (import (src + "/lib/checks/herdr-settings.nix") { inherit pkgs hmConfig; })
    // (import (src + "/lib/checks/orca.nix") {
      inherit pkgs hmConfig;
      hmConfigOrca = fixtures.mkHmConfig [ { programs.orca.enable = true; } ];
    })
    // (import (src + "/lib/checks/opencode-trusted.nix") {
      inherit pkgs hmConfig;
      inherit (fixtures) mkHmConfig;
    })
    // (import (src + "/lib/checks/qwen-code.nix") {
      inherit pkgs hmConfig;
      inherit (fixtures)
        hmConfigLitellmLocal
        hmConfigQwenRouter
        hmConfigQwenMissingResident
        hmConfigStaticServing
        ;
    })
    // (import (src + "/lib/checks/mcp-facade-default-off.nix") {
      inherit pkgs;
      inherit (fixtures) mkHmConfig;
    })
    // {
      mcp-gateway-key-launch-hook = import (src + "/lib/checks/mcp-gateway-key-launch-hook.nix") {
        inherit pkgs;
        inherit (fixtures) mkHmConfig;
      };
    }
    // (import (src + "/lib/checks/mcp-a2a-card-path.nix") { inherit pkgs; })
    // (import (src + "/lib/checks/mcp-a2a-card-refresh.nix") { inherit pkgs; })
    // (import (src + "/lib/checks/mcp-a2a-token-origin.nix") { inherit pkgs; })
    // (import (src + "/lib/checks/opencode-sandbox.nix") { inherit pkgs; })
    // (import (src + "/lib/checks/qwen-code-sandbox.nix") {
      inherit pkgs;
      inherit (fixtures) hmConfigLitellmLocal hmConfigQwenRouter;
      hmConfig = fixtures.hmConfigStaticServing;
    })
    // mlxCatalogChecks
    // mlxOmlxInstallSpecChecks
    // mlxCatalogRoleChecks
    // {
      inherit (mlxOmlxRuntimeChecks) mlx-omlx-runtime;
      inherit
        (import (src + "/lib/checks/antigravity-cli-model-policy-launcher.nix") {
          inherit pkgs;
          inherit (fixtures) hmConfig;
        }) antigravity-cli-model-policy-launcher;
      mcp-remote-build = self.packages.${system}.mcp-remote;
      acpx-build = pkgs.runCommand "acpx-runtime-smoke" { } ''
        ${pkgs.lib.getExe self.packages.${system}.acpx} --version
        touch $out
      '';
    };
}

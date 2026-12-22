# Cross-harness AGENTS.md fan-out: shared core, then localContextFiles for trusted
# harnesses, then the tool's own short files.
{
  config,
  lib,
  pkgs,
  ai-llm-prompts,
  ...
}:
let
  cfg = config.programs.agentInstructions;
  skillsCfg = config.programs.agentSkills;
  homeDir = config.home.homeDirectory;
  instructions = import ../lib/catalog-instructions.nix { inherit ai-llm-prompts pkgs; };
  sharedAgentsMd = import ../lib/shared-agent-instructions.nix { inherit pkgs instructions; };
  extraParts = map (n: cfg.localContextFiles.${n}) (
    lib.sort builtins.lessThan (builtins.attrNames cfg.localContextFiles)
  );
  trustedAgentsMd = lib.mapAttrs (
    tool: files:
    pkgs.concatText "${tool}-agent-instructions" (
      [ sharedAgentsMd ] ++ extraParts ++ map (file: "${instructions.pkg}/agentsmd/${file}.md") files
    )
  ) (import ../lib/tool-instruction-files.nix);
  toolFile = {
    antigravity = "antigravity";
    antigravity-cli = "antigravity";
    opencode = "local-model";
    qwen = "local-model";
  };
  harnesses = import ./agent-skills/harnesses.nix;
  agentsMdPaths = harnesses.agentsMd // {
    opencode = "${skillsCfg.opencodeConfigDir}/AGENTS.md";
  };
  untrustedClisEnabled = config.programs.ai.untrustedClis.enable or false;
  trustedHarnesses = {
    antigravity = true;
    antigravity-cli = true;
    opencode = (config.programs.opencode.localOnly.enable or false) && !untrustedClisEnabled;
    qwen = (config.programs.qwen-code.localOnly.enable or false) && !untrustedClisEnabled;
    zcode = false;
  };
  publicLink = config.lib.file.mkOutOfStoreSymlink "${homeDir}/.agents/AGENTS.md";
in
{
  options.programs.agentInstructions = {
    localContextFiles = lib.mkOption {
      type = lib.types.attrsOf lib.types.path;
      default = { };
      description = "Named local markdown files delivered to trusted local harnesses only.";
    };
    sharedAgentsMd = lib.mkOption {
      type = lib.types.package;
      internal = true;
      readOnly = true;
    };
    trustedAgentsMd = lib.mkOption {
      type = lib.types.attrsOf lib.types.package;
      description = "Complete instructions for trusted harnesses, by tool file.";
      internal = true;
      readOnly = true;
    };
  };

  config = lib.mkMerge [
    { programs.agentInstructions = { inherit sharedAgentsMd trustedAgentsMd; }; }
    (lib.mkIf (skillsCfg.enable or false) {
      home = {
        file = lib.mapAttrs' (name: relPath: {
          name = relPath;
          value =
            if trustedHarnesses.${name} or false then
              {
                source = trustedAgentsMd.${toolFile.${name}};
                force = true;
              }
            else
              { source = publicLink; };
        }) agentsMdPaths;

        activation.cleanupRetiredGeminiCli = lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
          for p in "${homeDir}/.gemini/skills" "${homeDir}/.gemini/GEMINI.md"; do
            if [ -L "$p" ]; then
              case "$(readlink "$p")" in
                /nix/store/*) $DRY_RUN_CMD rm -f "$p" ;;
              esac
            fi
          done
        '';
      };
    })
  ];
}

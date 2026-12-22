# Monitoring-first checks for generated harness instructions and skill delivery.
{
  pkgs,
  hmConfig,
  mkHmConfig,
  instructions,
}:
let
  inherit (pkgs) lib;
  inherit (hmConfig.config) home;
  cfg = hmConfig.config.programs.agentSkills;
  homeFileNames = builtins.attrNames home.file;
  harnesses = import ../../modules/agent-skills/harnesses.nix;
  sharedInstructionLinks = builtins.attrValues harnesses.agentsMd;
  sharedAgentsMd = home.file.".agents/AGENTS.md".source;
  codexAgentsMd = home.file.".codex/AGENTS.md".source;
  agyCliAgentsMd = home.file.".gemini/antigravity-cli/AGENTS.md".source;
  agyIdeAgentsMd = home.file.".gemini/AGENTS.md".source;
  inherit (hmConfig.config.programs.agentInstructions) trustedAgentsMd;
  sharedInstruction = import ../shared-agent-instructions.nix {
    inherit pkgs instructions;
  };
  skillIndex = home.file.".codex/skills/INDEX.md".text;
  skillDir = cfg.deployedSkillPaths.".codex/skills/monitoring-first";
in
{
  agent-skills-monitoring-first =
    assert builtins.elem ".gemini/AGENTS.md" sharedInstructionLinks;
    assert builtins.elem ".gemini/antigravity-cli/AGENTS.md" sharedInstructionLinks;
    assert builtins.elem ".zcode/AGENTS.md" sharedInstructionLinks;
    assert !(builtins.elem ".gemini/GEMINI.md" homeFileNames);
    assert !(builtins.elem ".gemini/skills" homeFileNames);
    assert builtins.elem ".gemini/antigravity/skills" homeFileNames;
    assert builtins.elem ".gemini/antigravity-cli/skills" homeFileNames;
    assert builtins.elem ".zcode/skills" homeFileNames;
    assert toString sharedAgentsMd == toString sharedInstruction;
    assert toString codexAgentsMd == toString trustedAgentsMd.codex;
    assert toString agyCliAgentsMd == toString trustedAgentsMd.antigravity;
    assert toString agyIdeAgentsMd == toString trustedAgentsMd.antigravity;
    assert lib.hasInfix "- monitoring-first" skillIndex;
    assert builtins.pathExists "${skillDir}/SKILL.md";
    pkgs.runCommand "check-agent-skills-monitoring-first" { } ''
      rule_count=$(grep -Fc 'Check system state with monitoring first;' \
        "${instructions.pkg}/agentsmd/rules/operating-core.md" || true)
      if [ "$rule_count" -ne 1 ]; then
        echo "expected exactly one monitoring-first line in operating-core.md, found $rule_count" >&2
        exit 1
      fi
      delivered_count=$(grep -Fc 'Check system state with monitoring first;' "${sharedInstruction}" || true)
      if [ "$delivered_count" -ne 1 ]; then
        echo "expected exactly one monitoring-first line in shared AGENTS.md, found $delivered_count" >&2
        exit 1
      fi
      touch "$out"
    '';

  # The core and each tool file keep their size limit, and no line of 40+ characters stands twice.
  agent-instruction-layers =
    let
      paths = map (file: "${instructions.pkg}/${file}");
      core = toString (paths (import ../core-instruction-files.nix));
      tools = toString (
        paths (
          map (file: "agentsmd/${file}.md") (
            lib.unique (
              [ "claude-code" ] ++ lib.concatLists (lib.attrValues (import ../tool-instruction-files.nix))
            )
          )
        )
      );
    in
    pkgs.runCommand "check-agent-instruction-layers" { } ''
      test "$(cat ${core} | wc -c)" -le 14000
      for file in ${tools}; do test "$(wc -c < "$file")" -le 2500; done
      if grep -q '^# Soul' ${home.file.".claude/CLAUDE.md".source}; then exit 1; fi
      grep -q '^# Operating core' ${home.file.".claude/CLAUDE.md".source}
      repeats=$(cat ${core} ${tools} | sed 's/^ *//' | grep -E '.{40}' | sort | uniq -d)
      if [ -n "$repeats" ]; then
        printf 'repeated lines:\n%s\n' "$repeats" >&2
        exit 1
      fi
      touch "$out"
    '';

  agent-instructions-delivery-and-isolation =
    let
      marker = "LOCAL-CONTEXT-FIXTURE-987654";
      fixture = pkgs.writeText "fixture-role-map.md" "# Fixture\n\nMarker: ${marker}\n";
      mk =
        extra:
        (mkHmConfig [
          extra
          { programs.agentInstructions.localContextFiles.role-map = fixture; }
        ]).config;
      trusted = mk { };
      localOnly = mk {
        programs = {
          ai.untrustedClis.enable = false;
          opencode.localOnly.enable = true;
          qwen-code.localOnly.enable = true;
        };
      };
      untrusted = mk { programs.ai.untrustedClis.enable = true; };
      expectedPublic = "${untrusted.home.homeDirectory}/.agents/AGENTS.md";
    in
    assert !(trusted.home.file ? ".gemini/GEMINI.md");
    assert !(trusted.home.file ? ".gemini/skills");
    pkgs.runCommand "check-agent-instructions-delivery-and-isolation" { } ''
      set -e
      for f in ${
        lib.concatMapStringsSep " " (p: lib.escapeShellArg (toString p)) [
          trusted.home.file.".claude/rules/role-map.md".source
          trusted.home.file.".codex/AGENTS.md".source
          trusted.home.file.".gemini/antigravity-cli/AGENTS.md".source
          trusted.home.file.".gemini/AGENTS.md".source
          localOnly.home.file.".config/opencode/AGENTS.md".source
          localOnly.home.file.".qwen/AGENTS.md".source
        ]
      }; do grep -Fq ${lib.escapeShellArg marker} "$f"; done
      for f in ${
        lib.concatMapStringsSep " " (p: lib.escapeShellArg (toString p)) [
          untrusted.home.file.".config/opencode/AGENTS.md".source
          untrusted.home.file.".qwen/AGENTS.md".source
          untrusted.home.file.".zcode/AGENTS.md".source
        ]
      }; do test "$(readlink "$f")" = ${lib.escapeShellArg expectedPublic}; done
      # A leading "!" would not stop the build under errexit.
      if grep -Fq ${lib.escapeShellArg marker} ${
        lib.concatMapStringsSep " " (p: lib.escapeShellArg (toString p)) [
          trusted.home.file.".agents/AGENTS.md".source
          untrusted.home.file.".agents/AGENTS.md".source
        ]
      }; then exit 1; fi
      touch "$out"
    '';
}

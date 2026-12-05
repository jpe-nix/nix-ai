# agentops skills reach the shared skill root and win the names they share.
{ pkgs, hmConfig }:
let
  helpers = import ./helpers.nix { inherit pkgs; };
  agentSkills = hmConfig.config.programs.agentSkills;
  deployedPaths = agentSkills.deployedSkillPaths;
  groups = builtins.fromJSON (
    builtins.unsafeDiscardStringContext hmConfig.config.home.file.".codex/skills/GROUPS.json".text
  );
  sdlcGroup = groups.sdlc or { };
  sdlcCategory = agentSkills.categories.sdlc or [ ];
  sdlcUndeployed = builtins.filter (
    name: !(builtins.hasAttr ".codex/skills/${name}" deployedPaths)
  ) sdlcCategory;
  requiredSdlcNames = [
    "craft-goal"
    "goal-prompt"
    "plan"
  ];
  authoringMetaSkills = [
    "skill-builder"
    "skill-eval"
    "skill-creator"
    "claude-skill-authoring"
    "writing-rules"
  ];
  # Names agentops shares with mattpocock-skills and project-standards.
  sharedNames = [
    "implement"
    "research"
    "skill-builder"
    "triage"
  ];
  agentopsGlobal = [
    "agy-native"
    "codex-exec"
    "doc"
    "orchestrate"
    "plan"
    "skill-eval"
  ];
  marketplaces = hmConfig.config.programs.claude.plugins.marketplaces;
  trailofbitsMarketplace = marketplaces.trailofbits.flakeInput;
  agentopsMarketplace = marketplaces."agentops-marketplace".flakeInput;
in
{
  agentops-skills =
    # Only the agentops SKILL.md carries `skill_api_version`.
    assert
      builtins.all (
        name:
        pkgs.lib.hasInfix "skill_api_version" (
          builtins.readFile "${deployedPaths.".codex/skills/${name}"}/SKILL.md"
        )
      ) sharedNames
      || throw "Skills shared with another input must deploy from agentops: ${builtins.toJSON sharedNames}";
    assert
      builtins.all (name: builtins.hasAttr ".codex/skills/${name}" deployedPaths) agentopsGlobal
      || throw "agentops skills missing from the skill root: ${builtins.toJSON agentopsGlobal}";
    assert
      builtins.all (name: builtins.hasAttr name sdlcGroup) requiredSdlcNames
      || throw "Agent Skills GROUPS.json sdlc group must include: ${builtins.toJSON requiredSdlcNames}";
    assert
      builtins.all (name: builtins.hasAttr name sdlcGroup) sdlcCategory
      || throw "Agent Skills GROUPS.json sdlc group must include every sdlc category skill";
    assert
      sdlcUndeployed == [ ]
      || throw "Agent Skills sdlc skills missing from the default shared skill root: ${builtins.toJSON sdlcUndeployed}";
    assert
      builtins.all (name: !(builtins.elem name sdlcCategory)) authoringMetaSkills
      || throw "Authoring meta-skills must stay out of the Agent Skills sdlc category: ${builtins.toJSON authoringMetaSkills}";
    helpers.mkMarker "check-agentops-skills" "agentops skills deploy to the skill root and win the names they share";

  agentops-sdlc-marketplace-invocation =
    pkgs.runCommand "agentops-sdlc-marketplace-invocation"
      {
        nativeBuildInputs = [
          pkgs.findutils
          pkgs.gnugrep
        ];
      }
      ''
        check_skill() {
          marketplace="$1"
          skill="$2"
          skill_file="$(find "$marketplace" -type f -path "*/$skill/SKILL.md" -print -quit)"
          if [ -z "$skill_file" ]; then
            echo "Missing rendered marketplace SKILL.md for $skill in $marketplace" >&2
            exit 1
          fi
          if grep -Fq -- 'disable-model-invocation: true' "$skill_file"; then
            echo "Rendered marketplace SKILL.md disables model invocation for $skill: $skill_file" >&2
            exit 1
          fi
        }

        check_skill ${pkgs.lib.escapeShellArg (toString trailofbitsMarketplace)} goal-prompt
        check_skill ${pkgs.lib.escapeShellArg (toString agentopsMarketplace)} plan
        check_skill ${pkgs.lib.escapeShellArg (toString agentopsMarketplace)} craft-goal
        check_skill ${pkgs.lib.escapeShellArg (toString agentopsMarketplace)} orchestrate
        touch "$out"
      '';
}

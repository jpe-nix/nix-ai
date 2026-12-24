# Cross-harness agent policy hooks.
#
# One script, wired to both Claude Code and Codex, so a policy that must hold
# regardless of which CLI is driving doesn't need a second implementation.
{
  config,
  lib,
  pkgs,
  marketplaceInputs,
  ...
}:

let
  cfg = config.programs.agentHooks;

  inherit (import ../claude/plugins { inherit lib marketplaceInputs; }) enabledPlugins;

  # Plan mode requires a command or waiver the operator typed, as a user message or
  # as one queued while Claude works. Other agents' messages and notifications use
  # the same entry types, so an entry counts only when its origin is human. A Skill
  # tool call is not evidence that the manual-only plan skill ran.
  planSkillGate = ''f="$(${pkgs.jq}/bin/jq -r .transcript_path)"; ${pkgs.jq}/bin/jq -e -s 'any(.[]; (if .type == "user" then {origin: (.origin.kind? // "human"), text: .message.content} elif .attachment.type? == "queued_command" then .attachment | {origin: (if .mayNotBeTyped // .textNotTyped // .fromConnector then "untyped" else .origin.kind? end), text: .prompt} else {} end) | select(.origin == "human") | (.text | if type == "string" then . elif type == "array" then map(select(.type == "text") | .text // "") | join("\n") else "" end | test("<command-name>/agentops:plan<|skip agentops:plan|/agentops:plan skip")))' "$f" >/dev/null || { echo "Plan gate: ask the operator to type /agentops:plan, or to type 'skip agentops:plan' to waive it for this plan." >&2; exit 2; }'';

  # Claude Code shows `systemMessage` to the user and starts anyway. On macOS pgrep leaves out its own
  # ancestors, so the count holds the other sessions only.
  sessionCountWarning = ''n=$(pgrep -x claude | wc -l | tr -d ' '); [ "$n" -lt 6 ] || printf '{"systemMessage":"🚨🚨🚨 TOO MANY CLAUDE SESSIONS 🚨🚨🚨 %s others already run on this machine; the limit is 6 in total. Pause or close one before you start work here: each session reads its whole history again on every turn."}' "$n"'';

  guardPolicy = pkgs.writeShellApplication {
    name = "worktree-add-guard-policy";
    # gnused/gnugrep: the script's `sed -E 's/…/\n/g'` needs a GNU sed (BSD
    # sed inserts a literal `n`, not a newline) and its `\b` word boundaries
    # need GNU grep. Codex's own PATH when it invokes this hook is
    # unverified, so every tool the script calls must ship with it rather
    # than be assumed present.
    runtimeInputs = [
      pkgs.jq
      pkgs.git
      pkgs.gnused
      pkgs.gnugrep
    ];
    text = builtins.readFile ./worktree-add-guard.sh;
  };

  # The registered hook: the policy under an 8-second limit, below the
  # harnesses' 10-second hook timeout; a hung or failing policy denies.
  guard = import ./fail-closed.nix {
    inherit pkgs;
    name = "worktree-add-guard";
    policy = "${guardPolicy}/bin/worktree-add-guard-policy";
    # The two commands the policy judges. In JSON a space stays a space, and a
    # tab or newline starts with a backslash.
    relevant = "(worktree|codex)[ \\\\]";
  };

  codexQuota = pkgs.writeShellApplication {
    name = "codex-quota";
    runtimeInputs = [
      config.programs.codex.package
      pkgs.jq
      pkgs.findutils
      pkgs.gnugrep
    ];
    text = builtins.readFile ./codex-quota.sh;
  };

in
{
  options.programs.agentHooks.worktreeAddGuard.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Deny `codex exec` without a prompt file on stdin, and deny
      `git worktree add` (Claude Code and Codex both run this through a
      PreToolUse hook) when the new worktree starts from a local base: no
      start point, `HEAD`, `main`, `master` or `develop`. A repository
      without a remote is exempt. On by default: it only restricts these
      specific shell commands.
    '';
  };

  options.programs.agentHooks.planSkillGate.enable = lib.mkOption {
    type = lib.types.bool;
    default = enabledPlugins."agentops@agentops-marketplace" or false;
    defaultText = lib.literalMD "whether the `agentops@agentops-marketplace` plugin is enabled";
    description = ''
      Block Claude Code's `ExitPlanMode` until the session has run the
      agentops `plan` skill, so every plan starts from it.
    '';
  };

  config = lib.mkMerge [
    # `codex-quota` is the one quota check; the ai-delegation plugin's router
    # and judge call it to decide whether Codex answers.
    { home.packages = [ codexQuota ]; }

    # Same Bash matcher and timeout as the Codex registration below. The
    # wrapper's own 8-second limit fires first and denies, so a hung guard
    # blocks one Bash call for at most 8 seconds instead of letting it through.
    (lib.mkIf (config.programs.claude.enable && cfg.worktreeAddGuard.enable) {
      programs.claude.hooks.events.PreToolUse = [
        {
          matcher = "Bash";
          hooks = [
            {
              type = "command";
              command = "${guard}/bin/worktree-add-guard";
              timeout = 10;
            }
          ];
        }
      ];
    })

    (lib.mkIf (config.programs.claude.enable && cfg.planSkillGate.enable) {
      programs.claude.hooks.events.PreToolUse = [
        {
          matcher = "ExitPlanMode";
          hooks = [
            {
              type = "command";
              command = planSkillGate;
              timeout = 10;
            }
          ];
        }
      ];
    })

    (lib.mkIf config.programs.claude.enable {
      programs.claude.hooks.events.SessionStart = [
        {
          matcher = "startup|resume";
          hooks = [
            {
              type = "command";
              command = sessionCountWarning;
              timeout = 10;
            }
          ];
        }
      ];
    })

    (lib.mkIf (cfg.worktreeAddGuard.enable && config.programs.codex.enable) {
      programs.codex.hooks.events.PreToolUse = [
        {
          matcher = "Bash";
          hooks = [
            {
              type = "command";
              command = "${guard}/bin/worktree-add-guard";
              timeout = 10;
            }
          ];
        }
      ];
    })
  ];
}

# Runs the rendered ExitPlanMode hook against user-typed commands and waivers,
# plus transcripts that must remain blocked.
{ pkgs, hmConfig }:
let
  gated = hmConfig.extendModules {
    modules = [ { programs.agentHooks.planSkillGate.enable = true; } ];
  };
  entries = builtins.filter (entry: (entry.matcher or "") == "ExitPlanMode") (
    gated.config.programs.claude.hooks.events.PreToolUse or [ ]
  );
  hook = pkgs.writeShellScript "plan-skill-gate" (builtins.head (builtins.head entries).hooks)
  .command;
in
{
  plan-skill-gate =
    assert builtins.length entries == 1 || throw "expected one ExitPlanMode PreToolUse entry";
    pkgs.runCommand "check-plan-skill-gate" { } ''
      set -u
      run() { printf '{"transcript_path":"%s"}' "$1" | ${hook}; }
      printf '%s\n' '{"type":"user","message":{"role":"user","content":"<command-name>/agentops:plan</command-name>"}}' > command.jsonl
      printf '%s\n' '{"type":"user","message":{"content":"skip agentops:plan"}}' > waiver.jsonl
      printf '%s\n' '{"type":"user","message":{"content":"/agentops:plan skip"}}' > command-waiver.jsonl
      printf '%s\n' '{"skill":"agentops:plan"}' > refused-skill.jsonl
      printf '%s\n' '{"type":"assistant","message":{"content":"<command-name>/agentops:plan<"}}' > assistant-mention.jsonl
      : > empty.jsonl
      # The builder runs with errexit, so a blocked call's exit code is captured, not left to end the script.
      rc=0; run "$PWD/empty.jsonl" 2>/dev/null || rc=$?
      [ "$rc" -eq 2 ] || { echo "ExitPlanMode was allowed with an empty transcript (exit $rc)" >&2; exit 1; }
      rc=0; run "$PWD/refused-skill.jsonl" 2>/dev/null || rc=$?
      [ "$rc" -eq 2 ] || { echo "ExitPlanMode was allowed by a refused Skill call (exit $rc)" >&2; exit 1; }
      rc=0; run "$PWD/assistant-mention.jsonl" 2>/dev/null || rc=$?
      [ "$rc" -eq 2 ] || { echo "ExitPlanMode was allowed by assistant text quoting the slash command (exit $rc)" >&2; exit 1; }
      run "$PWD/command.jsonl" || { echo "ExitPlanMode was blocked after a user-typed /agentops:plan" >&2; exit 1; }
      run "$PWD/waiver.jsonl" || { echo "ExitPlanMode was blocked after a user-typed waiver" >&2; exit 1; }
      run "$PWD/command-waiver.jsonl" || { echo "ExitPlanMode was blocked after a user-typed /agentops:plan skip" >&2; exit 1; }
      touch "$out"
    '';
}

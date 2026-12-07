# Wraps a PreToolUse policy so it fails closed: the policy runs under a time
# limit below the harnesses' hook timeout, and a policy that times out or
# exits non-zero produces a deny decision instead of no decision.
{
  pkgs,
  name,
  policy,
  limitSeconds ? 8,
}:
pkgs.writeShellApplication {
  inherit name;
  runtimeInputs = [
    pkgs.coreutils
    pkgs.jq
  ];
  text = ''
    input="$(cat)"
    if out="$(printf '%s' "$input" | timeout ${toString limitSeconds} ${policy} "$@")"; then
      printf '%s' "$out"
    else
      rc=$?
      jq -n --arg reason "${name}: the policy check failed or timed out (exit $rc); denying" \
        '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$reason}}'
    fi
  '';
}

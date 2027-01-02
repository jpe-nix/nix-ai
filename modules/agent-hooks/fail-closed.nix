# Wraps a PreToolUse policy so it fails closed: the policy runs under a time
# limit below the harnesses' hook timeout, and a policy that times out or
# exits non-zero produces a deny decision instead of no decision.
#
# `relevant` is a Bash regex over the raw event JSON. An event without a match
# is allowed before the policy starts, so an unrelated command costs one
# process. The regex must match every event the policy can deny.
#
# `policy` is a Bash script. The shell reads it, so the operating system does
# not vet it as a new program before its first run, inside the time limit.
{
  pkgs,
  name,
  policy,
  limitSeconds ? 8,
  relevant ? ".",
}:
pkgs.writeShellApplication {
  inherit name;
  runtimeInputs = [
    pkgs.coreutils
    pkgs.jq
  ];
  text = ''
    input="$(</dev/stdin)"
    relevant=${pkgs.lib.escapeShellArg relevant}
    [[ "$input" =~ $relevant ]] || exit 0
    if out="$(printf '%s' "$input" | timeout ${toString limitSeconds} ${pkgs.runtimeShell} ${policy} "$@")"; then
      printf '%s' "$out"
    else
      rc=$?
      jq -n --arg reason "${name}: the policy check failed or timed out (exit $rc); denying" \
        '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$reason}}'
    fi
  '';
}

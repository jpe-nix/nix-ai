# shellcheck shell=bash
# mac-cluster on|off|status: share one large model between both Macs, or go back.
# Each Mac answers check, versions, leftovers and profile for itself; the coordinator asks the other one over SSH.
# The worker has no PEER, so its `off` changes only itself.

state="$HOME/Library/Application Support/mlx-cluster"
logs="$HOME/Library/Logs/mlx-cluster"
mkdir -p "$logs"
api=http://127.0.0.1:11440
rank="gui/$UID/dev.mlx-cluster.rank"
return_port="$state/return-port"
# Every cluster process, but no shell whose command only mentions the name.
ranks='^[^ ]*(python[0-9.]*|ssh) .*omlx\.cluster\.'

log() { echo "$(date -u +%H:%M:%SZ) $*" | tee -a "$logs/mac-cluster.log"; }
peer() { ssh -o BatchMode=yes -o ConnectTimeout=8 -o ServerAliveInterval=15 "$PEER" mac-cluster "$@"; }
versions() { (cd "$OMLX"/lib/python*/site-packages && echo omlx-*.dist-info mlx*.dist-info "$(sw_vers -buildVersion)"); }
wired_gb() { vm_stat | awk '/page size of/{p=$8} /wired down/{print int($4 * p / 1e9)}'; }
deployments() { curl -fsS -m 10 "$api/admin/api/cluster/deployments" | jq -r ".deployments[] | $1"; }

# The memory in MB that a load can use here: what oMLX measures now, plus what the normal model servers hold.
available_mb() {
  local pids
  pids=$(launchctl list | awk '$3 ~ /^dev\.mlx-model-server/ && $1 + 0 {print $1}')
  # shellcheck disable=SC2046,SC2086 # one word per process
  "$OMLX/bin/python" -c 'import sys
from omlx.cluster.memory_guard import ceiling_breakdown
from omlx.utils.proc_memory import get_phys_footprint
print(ceiling_breakdown()["dynamic"] + sum(get_phys_footprint(int(pid)) for pid in sys.argv[1:]) >> 20)' \
    $pids $(pgrep -P "$(echo $pids | tr ' ' ,)" . 2>/dev/null)
}

check() {
  local counts available pattern='ProtectionDomain = ([0-9]+).*Port = ([0-9]+)'
  counts=$(ioclasscount AppleThunderboltRDMAProtectionDomain AppleThunderboltRDMAPort | tr '\n' ' ')
  if ! [[ $counts =~ $pattern ]]; then
    echo "refuse: the RDMA count is unreadable"
  # The kernel itself holds one domain per port. A restart returns the others.
  elif ((BASH_REMATCH[1] - BASH_REMATCH[2] + 1 + RDMA_RESERVE > RDMA_LIMIT)); then
    echo "refuse: $((BASH_REMATCH[1] - BASH_REMATCH[2])) RDMA domains are lost; restart"
  fi
  if diskutil apfs listSnapshots / | grep MSUPrepareUpdate >/dev/null; then
    echo "refuse: a macOS update waits for a restart"
  fi
  if [ "$(cat "$state/failed-boot" 2>/dev/null)" = "$(sysctl -n kern.bootsessionuuid)" ]; then
    echo "refuse: a start failed since the last restart"
  fi
  df -Pk /System/Volumes/Data | awk 'NR == 2 && $4 / $2 < 0.05 {print "refuse: less than 5 % of the disk is free"}'
  if [ "${1:-}" != pre-start ]; then
    sysctl -n vm.swapusage | awk '$6 + 0 > 8000 {print "warning: more than 8 GB of swap in use"}'
    sysctl -n kern.boottime | awk -v now="$(date +%s)" 'now - $4 > 14 * 86400 {print "warning: last restart more than 14 days ago"}'
    # oMLX asks only for the finished size before a start and stops a load whose peak goes higher.
    # 12 loads peaked at 98.6 GiB at most with a wired limit of 100 GiB.
    available=$(available_mb)
    if ((available < CLUSTER_WIRED_MB - 1024)); then
      echo "refuse: loading needs $((CLUSTER_WIRED_MB / 1024 - 1)) GB, only $((available / 1024)) GB are available; close apps"
    fi
  fi
}

# Waits up to 150 seconds: a rank that lost the other Mac ends by itself after 120 seconds without data.
leftovers() {
  local i reason
  for ((i = 0; i < 50; i++)); do
    if pgrep -qf "$ranks"; then
      reason="refuse: a cluster process still runs"
    # Outside cluster mode the normal model servers keep memory wired.
    elif [ "$(cat "$state/link-state")" = up ] && (($(wired_gb) > 12)); then
      reason="refuse: $(wired_gb) GB stay wired without a model; restart"
    else
      return 0
    fi
    sleep 3
  done
  echo "$reason"
}

# --force overrides every refusal but a living cluster process: a second large model beside it can freeze a Mac.
forced() { [ "$1" = --force ] && [[ $2 != *"cluster process"* ]]; }

# Asks both Macs, logs every reason, and fails on a refusal unless --force is given.
both() {
  local reasons
  reasons=$({ "$0" "$1" "${3:-}" || echo "refuse: no answer"; } | sed 's/^/this Mac: /')
  reasons+=$'\n'$({ peer "$1" "${3:-}" || echo "refuse: no answer"; } | sed 's/^/other Mac: /')
  if [ "$1" = check ] && [ "$(versions)" != "$(peer versions)" ]; then
    reasons+=$'\n'"both Macs: refuse: different versions of oMLX or macOS"
  fi
  while read -r reason; do [ -z "$reason" ] || log "$reason"; done <<<"$reasons"
  if grep -q ': refuse: ' <<<"$reasons"; then
    forced "${2:-}" "$reasons" || return 1
    log "going on because of --force"
  fi
}

profile() {
  local generation=/etc/mac-cluster/home limit=$NORMAL_WIRED_MB
  if [ "$1" = cluster ]; then generation+=/specialisation/cluster limit=$CLUSTER_WIRED_MB; fi
  sudo -n /usr/sbin/sysctl -w "iogpu.wired_limit_mb=$limit"
  "$generation/activate" --driver-version 1
  launchctl kickstart "gui/$UID/dev.mlx-cluster.maintenance-window" 2>/dev/null || true
  if [ "$1" = normal ]; then
    curl -fsS --retry 100 --retry-delay 3 --retry-connrefused -o /dev/null "$NORMAL_API/models"
  fi
}

# Asks each app to quit, as its menu does, and prints the ones still open after 30 seconds.
quit_apps() {
  # shellcheck disable=SC2086 # one word per bundle identifier
  osascript -l JavaScript - $QUIT_APPS <<'JXA'
ObjC.import('AppKit')
function run(ids) {
  const open = () => ids.flatMap(id => $.NSRunningApplication.runningApplicationsWithBundleIdentifier(id).js)
  open().forEach(app => app.terminate)
  for (let i = 0; i < 30 && open().length; i++) delay(1)
  return open().map(app => app.localizedName.js).join(', ')
}
JXA
}

quit_apps_and_log() {
  local open
  open=$(quit_apps)
  [ -z "$open" ] || log "still open: $open"
}

# One real question at a low level, so the answer fits the token limit. Only the right tool call counts.
ask() {
  jq -n --arg model "$1" '{model: $model, temperature: 0, max_tokens: 4000, reasoning_effort: "low",
    messages: [{role: "user", content: "Use the tool to multiply 17 by 23."}],
    tools: [{type: "function", function: {name: "multiply", parameters: {type: "object",
      properties: {a: {type: "integer"}, b: {type: "integer"}}, required: ["a", "b"]}}}]}' |
    curl -fsS -m 1800 "$api/v1/chat/completions" -H 'content-type: application/json' --data-binary @- |
    jq -e '.choices[0].message.tool_calls[0].function
      | .name == "multiply" and (.arguments | fromjson | [.a, .b] | sort) == [17, 23]' >/dev/null
}

start() {
  local model
  if [ "${MAC_CLUSTER_APPS_CLOSED:-}" != 1 ]; then quit_apps_and_log; fi
  peer profile cluster
  profile cluster
  both leftovers "$@"
  curl -fsS --retry 200 --retry-delay 3 --retry-connrefused -o /dev/null "$api/health"
  # The plan's .model is a file path, which the server does not take as a model name.
  model=$(deployments .deployment_id | head -1)
  log "loading ${model:?oMLX has no saved cluster plan}"
  ask "$model"
  # A crash leaves the socket file behind, and ssh would then run without one.
  rm -f "$return_port"
  # While this connection lives, the gate on the other Mac reaches the model at its own port 11442.
  ssh -fNM -S "$return_port" -o BatchMode=yes -o ConnectTimeout=8 -o ServerAliveInterval=15 \
    -o ExitOnForwardFailure=yes -R 127.0.0.1:11442:127.0.0.1:11440 "$PEER" >/dev/null 2>>"$logs/return-port.log" ||
    log "warning: the gate on the other Mac does not reach the model"
  log "on: the model answered with the right tool call"
}

case "${1:-}" in
check) check "${2:-}" ;;
versions | leftovers) "$1" ;;
profile) profile "$2" ;;
start) start "${@:2}" ;;
on)
  both check "${2:-}" pre-start || exit 1
  quit_apps_and_log
  both check "${2:-}" || exit 1
  MAC_CLUSTER_APPS_CLOSED=1 "$0" start "${2:-}" && exit
  sysctl -n kern.bootsessionuuid >"$state/failed-boot"
  # The newest job of the server names the reason; no log does.
  reason=$(curl -fsS -m 10 "$api/admin/api/cluster/runtime" | jq -r '.jobs // [] | max_by(.updated_at).error // empty') || true
  log "the start failed: ${reason:-no reason given}; going back"
  "$0" off
  exit 1
  ;;
off)
  failed=0
  if [ -n "$PEER" ]; then
    ssh -S "$return_port" -O exit "$PEER" 2>/dev/null || true
    for id in $(deployments .deployment_id); do
      curl -fsS -m 120 -o /dev/null -X POST "$api/admin/api/cluster/deployments/$id/unload" ||
        log "the model is busy; stopping the server ends it"
    done
    launchctl bootout --wait "$rank" 2>/dev/null || true
  fi
  # TERM lets a rank give its RDMA domain back.
  if [ "${2:-}" = --force ]; then pkill -TERM -f "$ranks" || true; fi
  # This Mac goes first, so trouble on the other one never holds it up.
  reason=$("$0" leftovers || echo "refuse: no answer")
  [ -z "$reason" ] || log "$reason"
  if [ -z "$reason" ] || forced "${2:-}" "$reason"; then
    "$0" profile normal || failed=1
  else
    failed=1
  fi
  if [ -n "$PEER" ] && ! peer off "${2:-}"; then
    log "the other Mac is not back to normal"
    failed=1
  fi
  ((failed)) || log "off: the normal model servers answer"
  exit "$failed"
  ;;
status)
  echo "cluster link: $(cat "$state/link-state")"
  echo "this Mac: $(memory_pressure -Q | tail -1)"
  echo "other Mac: $(ssh -o BatchMode=yes -o ConnectTimeout=8 "$PEER" memory_pressure -Q | tail -1)"
  curl -fsS -m 10 "$api/admin/api/cluster/runtime" 2>/dev/null |
    jq -r '[.. | objects | .aggregate_decode_tps // empty] | max // 0 | "tokens per second: \(.)"' || true
  ;;
*)
  echo "usage: mac-cluster on [--force] | off [--force] | status" >&2
  exit 64
  ;;
esac

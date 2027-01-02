#!/usr/bin/env bash
# Runs mac-cluster with stand-ins for every system command: each refusal, --force, a good start,
# a failed start that goes back, and the way back.
# shellcheck disable=SC2016 # the stand-ins expand their variables themselves
set -o errexit -o nounset -o pipefail

script=$(realpath "${1:?path to mac-cluster.sh}")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/home/Library/Application Support/mlx-cluster"
export HOME="$work/home" CALLS="$work/calls" LATE="$work/late" QUIT_DONE="$work/quit-done" PATH="$work/bin:$PATH"
link="$HOME/Library/Application Support/mlx-cluster/link-state"
mkdir -p "$work/omlx/lib/python3/site-packages/omlx-1.dist-info" "$work/omlx/bin"
export PEER=peer OMLX="$work/omlx" RDMA_LIMIT=6 RDMA_RESERVE=5 CLUSTER_WIRED_MB=4096 NORMAL_WIRED_MB=1
export NORMAL_API=http://normal QUIT_APPS=app.example

stub() { printf '#!%s\n%s\n' "$BASH" "$2" >"$work/bin/$1" && chmod +x "$work/bin/$1"; }
# The script under test, with the generation path moved into the work folder.
stub mac-cluster "set -euo pipefail"$'\n'"$(sed "s|/etc/mac-cluster/home|$work/generation|" "$script")"
mkdir -p "$work/generation/specialisation/cluster"
stub ../generation/activate 'echo "activate normal" >>"$CALLS"'
stub ../generation/specialisation/cluster/activate 'echo "activate cluster" >>"$CALLS"'
# The other Mac runs the same commands, with PEER_* values and without a peer of its own.
stub ssh 'case "$*" in *" -R "*) echo "open port" >>"$CALLS"; exit "${NO_PORT:-0}" ;; *" -O exit "*) echo "close port" >>"$CALLS"; exit ;; esac
[ -n "$PEER" ] && [ -z "${PEER_DOWN:-}" ] || exit 255
while [ "$1" != peer ]; do shift; done; shift
export PEER= DOMAINS=${PEER_DOMAINS:-3} BUILD=${PEER_BUILD:-A} WIRED=${PEER_WIRED:-100000} AVAILABLE=${PEER_AVAILABLE:-3072}; exec "$@"'
stub ../omlx/bin/python 'if [ "${PEER:-}" = peer ] && [ -e "$QUIT_DONE" ]; then echo "${AFTER_QUIT_AVAILABLE:-${AVAILABLE:-3072}}"; else echo "${AVAILABLE:-3072}"; fi'
stub ioclasscount '[ -z "${BROKEN:-}" ] || exit 1
echo "AppleThunderboltRDMAProtectionDomain = ${DOMAINS:-3}, AppleThunderboltRDMAPort = 3"'
stub diskutil 'echo "Name: com.apple.os.update-${SNAPSHOT:-ABC}"'
stub sysctl 'case $2 in kern.bootsessionuuid) echo BOOT ;; kern.boottime) echo "{ sec = ${BOOTED:-$(date +%s)}, usec = 0 }" ;;
vm.swapusage) echo "total = 1.00M  used = ${SWAP:-1.00}M  free = 1.00M" ;; esac'
stub df 'printf "Filesystem 1024-blocks Used Available\n/dev/disk 100 1 %s\n" "${DISK:-50}"'
stub vm_stat 'printf "Mach Virtual Memory Statistics: (page size of 16384 bytes)\nPages wired down: %s.\n" "${WIRED:-100000}"'
stub sw_vers 'echo "${BUILD:-A}"'
stub pgrep '[ -n "${RANK:-}" ] || [ -e "$LATE" ]'
stub pkill 'echo "pkill $1" >>"$CALLS"'
stub sleep 'rm -f "$LATE"'
stub osascript 'cat >/dev/null; touch "$QUIT_DONE"; [ -z "${RECORD_QUIT:-}" ] || echo "quit apps" >>"$CALLS"; echo'
stub sudo 'echo "sudo ${*: -1}" >>"$CALLS"; [ -z "${NO_SUDO:-}" ]'
stub launchctl '[ "$1" = list ] || echo "launchctl $1" >>"$CALLS"'
stub memory_pressure 'echo free'
stub curl 'case "$*" in
*/chat/completions*) # The server knows a saved plan by its id, not by the path of its model.
  [ "$(jq -r "[.model, .reasoning_effort] | join(\" \")")" = "d low" ] || exit 22
  echo "{\"choices\":[{\"message\":{\"tool_calls\":[{\"function\":{\"name\":\"multiply\",\"arguments\":\"{\\\"a\\\":${ANSWER:-17},\\\"b\\\":23}\"}}]}}]}" ;;
*/unload*) echo unload >>"$CALLS" ;;
*/deployments*) echo "{\"deployments\":[{\"model\":\"m\",\"deployment_id\":\"d\"}]}" ;;
*/runtime*) echo "{\"model\":{\"aggregate_decode_tps\":7.5},\"jobs\":[{\"updated_at\":\"2\",\"error\":\"newest\"},{\"updated_at\":\"1\",\"error\":\"older\"}]}" ;;
esac'
echo down >"$link"

fails=0
# expect <name> <exit code> <text in the output> <last calls> <command...>
expect() {
  local name=$1 want=$2 text=$3 calls=$4 rc=0 out
  shift 4
  : >"$CALLS"
  rm -f "$QUIT_DONE"
  out=$(env "$@" 2>&1) || rc=$?
  if [ "$rc" = "$want" ] && [[ $out == *"$text"* ]] && [[ "$(tr '\n' ',' <"$CALLS")" == "$calls" ]]; then
    echo "ok: $name"
  else
    echo "FAILED: $name (exit $rc)"$'\n'"$out"$'\n'"calls: $(tr '\n' ',' <"$CALLS")"
    fails=1
  fi
}
# A refusal changes nothing, so no call may be recorded.
refuse() {
  local calls=
  if [[ $1 == "too little memory"* ]]; then calls='quit apps,'; fi
  expect "refuses: $1" 1 "$2" "$calls" RECORD_QUIT=1 "${@:3}" mac-cluster on
}

refuse "lost RDMA domain" "this Mac: refuse: 1 RDMA domains are lost" DOMAINS=4
refuse "lost RDMA domain on the other Mac" "other Mac: refuse: 1 RDMA domains are lost" PEER_DOMAINS=4
refuse "unreadable RDMA count" "RDMA count is unreadable" DOMAINS=none
refuse "failing check" "this Mac: refuse: no answer" BROKEN=1
refuse "waiting macOS update" "update waits for a restart" SNAPSHOT=MSUPrepareUpdate
refuse "full disk" "less than 5 % of the disk" DISK=4
refuse "different versions" "different versions" PEER_BUILD=B
refuse "no answer from the other Mac" "other Mac: refuse: no answer" PEER_DOWN=1

refuse "too little memory for the load" "this Mac: refuse: loading needs 3 GB, only 2 GB" AVAILABLE=3071
refuse "too little memory on the other Mac" "other Mac: refuse: loading needs 3 GB, only 2 GB" PEER_AVAILABLE=3071

cluster='sudo iogpu.wired_limit_mb=4096,activate cluster,launchctl kickstart,'
normal='sudo iogpu.wired_limit_mb=1,activate normal,launchctl kickstart,'
going=$cluster$cluster
on="${going}open port,"
start_with_quit="quit apps,$on"
stop='close port,unload,launchctl bootout,'
back=$stop$normal$normal
expect "starts on both Macs" 0 "right tool call" "$on" mac-cluster on
expect "check reports low memory without quitting apps" 0 "loading needs 3 GB, only 2 GB" '' RECORD_QUIT=1 AVAILABLE=3071 mac-cluster check
expect "checks memory after quitting apps" 0 "right tool call" "quit apps,$start_with_quit" RECORD_QUIT=1 AVAILABLE=3071 AFTER_QUIT_AVAILABLE=4096 mac-cluster on
expect "starts directly" 0 "right tool call" "$start_with_quit" RECORD_QUIT=1 mac-cluster start
expect "starts without a way for the gate" 0 "does not reach the model" "$on" NO_PORT=255 mac-cluster on
expect "warns and starts" 0 "warning: more than 8 GB of swap" "$on" SWAP=9000.00 mac-cluster on
expect "warns about a long uptime" 0 "warning: last restart" "$on" BOOTED=1 mac-cluster on
expect "--force goes on and is logged" 0 "going on because of --force" "$on" DISK=4 mac-cluster on --force
expect "off keeps normal servers that never stopped" 0 "servers answer" "$back" WIRED=900000 mac-cluster off
echo up >"$link"
expect "off starts the normal profile" 0 "the normal model servers answer" "$back" mac-cluster off
expect "off on the worker changes only the worker" 0 "servers answer" "$normal" PEER= mac-cluster off
expect "off goes back here without the other Mac" 1 "other Mac is not back" "$stop$normal" PEER_DOWN=1 mac-cluster off
expect "off goes back here while memory stays wired there" 1 "GB stay wired" "$stop$normal" PEER_WIRED=900000 mac-cluster off
expect "off refuses while a rank runs" 1 "a cluster process still runs" "$stop" RANK=1 mac-cluster off
end='pkill -TERM,'
expect "off --force ends a rank but never goes on beside it" 1 "a cluster process still runs" "$stop$end$end" RANK=1 mac-cluster off --force
expect "off --force goes on with stuck memory" 0 "GB stay wired" "$stop$end$normal$end$normal" WIRED=900000 mac-cluster off --force
touch "$LATE"
expect "off waits for a rank that ends late" 0 "servers answer" "$back" mac-cluster off
expect "off stops at a refused memory limit" 1 "" "$stop${normal%%,*},${normal%%,*}," NO_SUDO=1 mac-cluster off
expect "status" 0 "tokens per second: 7.5" '' mac-cluster status
expect "unknown word" 64 "usage" '' mac-cluster maybe
expect "a wrong answer goes back" 1 "the start failed: newest; going back" "$going$back" ANSWER=18 mac-cluster on
refuse "earlier failed start" "a start failed since the last restart"
expect "on --force never goes on beside a rank" 1 "going back" "$going$stop" RANK=1 mac-cluster on --force

exit "$fails"

#!/bin/sh
# Play the shards of a local tournament, a few at a time, each on a core of its own.
#
#     scripts/shards.sh OUT N SECONDS -- TOURNAMENT-OPTIONS...
#
# Runs `skat-league tournament TOURNAMENT-OPTIONS --shard K/N --json OUT/K.json` for the
# shards K without a result in OUT yet, JOBS (default 2) at a time on the cores 0, 1, ...
# (taskset), and starts no shard after SECONDS seconds: call it again until it prints
# "all N shards done". The submissions' stderr goes to OUT/K.err (missed deadlines and
# decisions without solved worlds are reported there). SKAT_LEAGUE is the harness binary
# (default skat-league on the PATH).
set -eu
out=$1; n=$2; secs=$3; shift 3
[ "$1" = "--" ] && shift
jobs=${JOBS:-2}
league=${SKAT_LEAGUE:-skat-league}
mkdir -p "$out"
start=$(date +%s)
# when killed: stop the shards started by this call and remove their locks and cores, so that
# the next call plays them again. Each shard runs in a process group of its own (pid in OUT/K.pid),
# so that the submissions the harness starts die too; the files of other calls on OUT stay.
pids=""
mine=""
cleanup() {
  trap - INT TERM HUP
  for k in $pids; do
    # the pid file holds the process group of the shard (setsid forks when it is not a leader)
    g=$(cat "$out/$k.pid" 2>/dev/null || true)
    [ -n "$g" ] && { kill -TERM "-$g" 2>/dev/null || true; }
  done
  wait 2>/dev/null || true
  for f in $mine; do rm -f "$out/$f"; done
  exit 130
}
trap cleanup INT TERM HUP
k=0
running=0
while [ $k -lt "$n" ]; do
  if [ -e "$out/$k.json" ] || [ -e "$out/$k.lock" ]; then k=$((k + 1)); continue; fi
  if [ $(( $(date +%s) - start )) -ge "$secs" ]; then break; fi
  while [ "$(ls "$out" | grep -c '\.lock$' || true)" -ge "$jobs" ]; do sleep 2; done
  # the first free core
  core=0
  while [ -e "$out/core$core" ]; do core=$((core + 1)); done
  touch "$out/$k.lock" "$out/core$core"
  mine="$mine $k.lock core$core $k.json.tmp $k.pid"
  setsid sh -c '
    out=$1; k=$2; n=$3; core=$4; league=$5; shift 5
    echo $$ >"$out/$k.pid"
    if taskset -c "$core" "$league" tournament "$@" --shard "$k/$n" --json "$out/$k.json.tmp" \
        >/dev/null 2>"$out/$k.err"; then
      mv "$out/$k.json.tmp" "$out/$k.json"
    else
      echo "shard $k failed, see $out/$k.err" >&2
    fi
    rm -f "$out/$k.lock" "$out/core$core" "$out/$k.pid"
  ' sh "$out" "$k" "$n" "$core" "$league" "$@" &
  pids="$pids $k"
  sleep 1
  k=$((k + 1))
done
wait
done_=$(ls "$out" | grep -c '^[0-9]*\.json$' || true)
if [ "$done_" -eq "$n" ]; then echo "all $n shards done"; else echo "$done_ of $n shards done"; fi

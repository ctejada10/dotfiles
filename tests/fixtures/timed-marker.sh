# shellcheck shell=bash
# A watchdog that fails open, rebuilt from the review finding of 2026-12-25
# against worktree-ttl: it tells a timeout by a marker file, so when the
# marker cannot be written and the call exits 0 on TERM, a timed-out call
# returns success. tests/timed.sh must fail on it:
#
#   bash tests/timed.sh tests/fixtures/timed-marker.sh
timed() {
  local limit=$1 out=$2 err=$3 pid rc mark
  shift 3
  mark="${TMPDIR:-/tmp}/timed.$$"
  "$@" </dev/null >"$out" 2>"$err" &
  pid=$!
  (sleep "$limit"; kill -0 "$pid" && { : >"$mark"; kill "$pid"; }) 2>/dev/null &
  wait "$pid"
  rc=$?
  if [ -e "$mark" ]; then
    rm -f "$mark"
    echo "${1##*/} timed out after ${limit}s" >"$err"
    return 1
  fi
  return "$rc"
}

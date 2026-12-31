#!/usr/bin/env bash
# Every timed() watchdog in home/ must fail a call it stopped at the deadline,
# whatever the call exits with and whether or not a side write (a marker file,
# a status shared with another signal) works. Twice a review found one that
# classified the timeout by such a side channel and returned success.
#
#   bash tests/timed.sh                  every timed() in home/
#   bash tests/timed.sh <file>...        also these, with worktree-ttl's
#                                        signature (timed SECONDS OUT ERR CMD...)

set -uo pipefail
. "$(dirname "$0")/lib.sh"

T="$(mktemp -d "${TMPDIR:-/tmp}/timed.XXXXXX")" || exit 1
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf -- "$T"' EXIT
mkdir -p "$T/ro"
chmod 555 "$T/ro"

# A call that ignores the deadline and exits 0 once it is stopped, leaving
# $T/termed behind so the test knows it ran and was stopped.
cat >"$T/slow.pl" <<'EOF'
$SIG{TERM} = sub { open(my $f, ">", $ARGV[0]) && close($f); exit 0 };
sleep 30;
EOF

# The signature each known timed() takes, by file. A new one must be added here.
kind() {
  case $1 in
  home/dot_local/bin/executable_worktree-ttl) echo out-err ;;
  home/dot_local/share/dotfiles/hermes/storage-watch.sh) echo input ;;
  esac
}

# call <kind> <timed.sh> <tmpdir> <command...>: one timed call, with a 1s limit, in a
# fresh bash; prints its exit status.
call() {
  local k=$1 src=$2 tmp=$3; shift 3
  TMPDIR="$tmp" TMP="$T" /bin/bash -c '
    k=$1 src=$2 t=$3; shift 3
    unset STORAGE_WATCH_TIMEOUT
    . "$src"
    if [ "$k" = input ]; then timed 1 /dev/null "$@"; else timed 1 "$t/out" "$t/err" "$@"; fi
    echo "$?"
  ' _ "$k" "$src" "$T" "$@" 2>/dev/null | tail -n 1
}

contract() {
  local name=$1 k=$2 file=$3 src rc
  src="$T/${name//\//_}.timed.sh"
  sed -n '/^timed() {/,/^}/p' "$file" >"$src"
  [ -s "$src" ] || { fail "$name: has timed()"; return; }
  rc=$(call "$k" "$src" "$T" /bin/sh -c 'exit 7')
  [ "$rc" = 7 ] && pass "$name: a call that ends in time keeps its exit code" \
    || fail "$name: a call that ends in time keeps its exit code" "exit $rc, wanted 7"
  rm -f "$T/termed"
  rc=$(call "$k" "$src" "$T" perl "$T/slow.pl" "$T/termed")
  [ -n "$rc" ] && [ "$rc" != 0 ] && [ -e "$T/termed" ] && pass "$name: a call stopped at the deadline fails, though it exits 0" \
    || fail "$name: a call stopped at the deadline fails, though it exits 0" "exit ${rc:-none}, termed: $([ -e "$T/termed" ] && echo yes || echo no)"
  rm -f "$T/termed"
  rc=$(call "$k" "$src" "$T/ro" perl "$T/slow.pl" "$T/termed")
  [ -n "$rc" ] && [ "$rc" != 0 ] && [ -e "$T/termed" ] && pass "$name: it still fails when TMPDIR is read-only" \
    || fail "$name: it still fails when TMPDIR is read-only" "exit ${rc:-none}, termed: $([ -e "$T/termed" ] && echo yes || echo no)"
}

section "every timed() is a known one"
found=$(cd "$REPO" && grep -rlE '^timed\(\) \{' home | sort)
for f in $found; do
  [ -n "$(kind "$f")" ] && pass "$f" || fail "$f defines timed(): add it to kind in tests/timed.sh"
done

section "each stops and fails a call that runs past its deadline"
for f in $found; do
  k=$(kind "$f")
  [ -n "$k" ] && contract "$f" "$k" "$REPO/$f"
done
for f in "$@"; do
  contract "$f" out-err "$f"
done

summary

#!/bin/bash
#
# storage-watch: keep development sessions from filling the mini's disk.
#
# A Hermes cron job runs it every 3 hours with no agent and sends what it
# prints to Telegram as it is, so stdout holds the message and nothing else,
# and empty stdout sends nothing. Each run does two things, and a failure in
# one never skips the other:
#
# 1. Colima's upkeep, only while Colima is running, which it never starts,
#    stops or restarts: cut the build cache down to 15GB, then trim the
#    Docker disk. Colima's own weekly fstrim only reads /etc/fstab, so it
#    never trims that disk. Images, containers, volumes and Colima's config
#    are never touched.
# 2. One message when free space is under 50 GiB, or the per-user temp folder
#    or ~/agent-drafts is over 20 GiB, measured after the upkeep. A step that
#    failed is a condition of its own, keyed by its step, and the message
#    names only the step: what a tool said goes to the log alone. A condition
#    prints at once when it is new, a failed step included, or has come back
#    after it cleared. One already sent prints again only when it got worse
#    (a folder 5 GiB past the size last sent, free space 10 GiB below the
#    value last sent, or under 20 GiB from above it) or after 7 days, and
#    daily while free space is under 20 GiB or a measurement fails. A record
#    with no size to compare, as an older version wrote, counts as worse.
#    What was sent is kept for the conditions that still hold.
#
# Hermes can run it on demand while the cron run is going, so only one real
# run goes at a time: another that starts meanwhile logs that it skipped and
# prints nothing.
#
# It exits 0 after any run it could make, so Hermes delivers the message, and
# non-zero only when it can't run at all, for Hermes's own failure notice. It
# deletes nothing on the Mac.
#
# Usage: storage-watch.sh [--dry-run]

set -u
umask 077

PROG=storage-watch
# Hermes can hand its scripts a profile's HOME; colima, docker and the
# folders measured here are in the real one.
HOME=${HERMES_REAL_HOME:-$HOME}
export HOME
DRY_RUN=0
STATE_DIR="$HOME/Library/Logs/storage-watch"
LOG_FILE="$STATE_DIR/storage-watch.log"
SENT_FILE="$STATE_DIR/sent"
LOCK_DIR="$STATE_DIR/lock"
# Longer than any run lasts, so a lock this old is left from one that died.
LOCK_STALE_MIN=120
LOG_MAX_LINES=5000
FREE_MIN_GIB=50
FOLDER_MAX_GIB=20
KIB_PER_GIB=1048576
FREE_URGENT_GIB=20
FOLDER_GROWTH_GIB=5
FREE_DROP_GIB=10
RESEND_AFTER=604800
RESEND_URGENT_AFTER=86400
TAB=$(printf '\t')

# System tools come first, as in worktree-ttl. colima needs limactl and
# docker its plugins, which are in Homebrew's bin.
PATH=${STORAGE_WATCH_PATH:-/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin}
LC_ALL=C
export PATH LC_ALL

usage() {
  cat <<'EOF'
Usage: storage-watch.sh [options]

  -n, --dry-run   Print each measurement and the message it would send: no
                  upkeep, no state, no log.
  -h, --help      Show this help.

It logs to ~/Library/Logs/storage-watch/storage-watch.log.
EOF
}

while [ $# -gt 0 ]; do
  case $1 in
    -n | --dry-run) DRY_RUN=1 ;;
    -h | --help) usage; exit 0 ;;
    *) printf '%s: unknown option: %s\n' "$PROG" "$1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

# ---------------------------------------------------------------- helpers

# The log goes to its file, or to stdout on a dry run, never both: a real
# run's stdout is the message.
log() {
  local line
  line="$(date '+%Y-%m-%dT%H:%M:%S%z') $*"
  if [ "$DRY_RUN" = 1 ]; then printf '%s\n' "$line"; else printf '%s\n' "$line" >>"$LOG_FILE"; fi
}

# failed KEY STEP [DETAIL]: a step that broke. The message names the step
# only; DETAIL, which tools write, goes to the log printable and cut short.
failed() {
  # What a failed measurement leaves unknown, so its last record is kept.
  case $1 in df) echo free ;; du-*) echo "${1#du-}" ;; getconf) echo temp ;; esac >>"$TMP/unknown"
  printf 'failed-%s\tfailed: %s (see the storage log)\t\n' "$1" "${2//$TAB/ }" >>"$TMP/over"
  log "FAILED  $2${3+: $(printf '%s' "$3" | tr -cd '[:print:]' | cut -c 1-200)}"
}

# timed SECONDS INPUT COMMAND...: the command with worktree-ttl's watchdog,
# its output in $TMP/out and $TMP/err. Exit 124 when it ran out of time.
timed() {
  local limit=${STORAGE_WATCH_TIMEOUT:-$1} input=$2 pid ticks=0
  shift 2
  "$@" <"$input" >"$TMP/out" 2>"$TMP/err" &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$ticks" -ge $((limit * 5)) ]; then
      kill "$pid" 2>/dev/null
      sleep 1
      kill -9 "$pid" 2>/dev/null
      wait "$pid" 2>/dev/null
      echo "timed out after ${limit}s" >"$TMP/err"
      return 124
    fi
    sleep 0.2
    ticks=$((ticks + 1))
  done
  wait "$pid"
}

said() { tail -n 1 "$TMP/$1" 2>/dev/null; }
gib() { awk -v k="$1" -v g="$KIB_PER_GIB" 'BEGIN { printf "%.1f", k / g }'; }

# replace FILE SOURCE: FILE becomes a copy of SOURCE in one step, through a
# temp file of this run's own beside it.
replace() {
  local tmp
  tmp=$(mktemp "$1.XXXXXX" 2>/dev/null) || return 1
  cat -- "$2" >"$tmp" 2>/dev/null && mv -- "$tmp" "$1" 2>/dev/null && return 0
  rm -f -- "$tmp"
  return 1
}

# lock: whether this run may go. A lock whose run is gone, or older than any
# run lasts, is taken over. One that can't be made at all, as on a full disk,
# is no reason to stay quiet, so the run goes on without it.
lock() {
  local pid
  if ! mkdir -- "$LOCK_DIR" 2>/dev/null; then
    [ -d "$LOCK_DIR" ] || return 0
    if [ -z "$(find "$LOCK_DIR" -maxdepth 0 -mmin +"$LOCK_STALE_MIN" 2>/dev/null)" ]; then
      pid=$(cat -- "$LOCK_DIR/pid" 2>/dev/null)
      case $pid in '' | *[!0-9]*) return 1 ;; esac
      ! kill -0 "$pid" 2>/dev/null || return 1
    fi
    rm -r -- "$LOCK_DIR" 2>/dev/null
    if ! mkdir -- "$LOCK_DIR" 2>/dev/null; then
      [ -d "$LOCK_DIR" ] || return 0
      return 1
    fi
  fi
  LOCKED=1
  echo $$ >"$LOCK_DIR/pid" 2>/dev/null
  return 0
}

cleanup() {
  [ -z "$TMP" ] || rm -r -- "$TMP" 2>/dev/null
  [ "$LOCKED" = 0 ] || rm -r -- "$LOCK_DIR" 2>/dev/null
}

# ----------------------------------------------------------------- upkeep

upkeep() {
  if ! timed 60 /dev/null colima status; then
    # Stopped and broken both exit 1, so only its own words say stopped.
    if grep -q 'is not running' "$TMP/err"; then log "SKIP    upkeep: Colima isn't running"
    else failed status "colima status" "$(said err)"; fi
    return
  fi
  # docker builder is buildx's alias, which prunes the builder buildx has
  # selected unless one is named.
  if timed 900 /dev/null docker --context colima builder prune --builder colima --all --force --max-used-space 15GB; then
    log "PRUNED  build cache: $(said out)"
  else
    failed prune "docker builder prune" "$(said err)"
  fi
  if timed 600 /dev/null colima ssh -- sudo -n fstrim -v /mnt/lima-colima; then
    log "TRIMMED $(said out)"
  else
    failed trim "fstrim in Colima" "$(said err)"
  fi
}

# ------------------------------------------------------------------ alert

# over KEY TEXT VALUE: one condition, for the message and for what was last
# sent. VALUE is the measurement in KiB, to tell whether it got worse.
over() {
  printf '%s\t%s\t%s\n' "$1" "$2" "$3" >>"$TMP/over"
  log "OVER    $2"
}

measure_free() {
  local free
  if ! timed 30 /dev/null df -kP /System/Volumes/Data; then
    failed df df "$(said err)"
    return
  fi
  free=$(awk 'NR == 2 { print $4 }' "$TMP/out")
  case $free in '' | *[!0-9]*) failed df df "it printed no free space"; return ;; esac
  log "SIZE    $(gib "$free") GiB free"
  if [ "$free" -lt $((FREE_MIN_GIB * KIB_PER_GIB)) ]; then
    over free "$(gib "$free") GiB free on the Data volume, under $FREE_MIN_GIB" "$free"
  fi
}

# du exits 1 for a file that went while it ran, with its total all the same,
# so only a missing total is a failure.
measure_folder() {
  local key=$1 dir=$2 used
  [ -e "$dir" ] || return 0
  # Every limit together stays under Hermes's cron.script_timeout_seconds, 3600.
  timed 900 /dev/null du -skxH "$dir"
  used=$(awk 'END { print $1 }' "$TMP/out")
  case $used in '' | *[!0-9]*) failed "du-$key" "du $dir" "$(said err)"; return ;; esac
  log "SIZE    $dir holds $(gib "$used") GiB"
  if [ "$used" -gt $((FOLDER_MAX_GIB * KIB_PER_GIB)) ]; then
    over "$key" "$dir holds $(gib "$used") GiB, over $FOLDER_MAX_GIB" "$used"
  fi
}

measure() {
  local dir
  measure_free
  if timed 30 /dev/null getconf DARWIN_USER_TEMP_DIR && dir=$(said out) && [ -n "$dir" ]; then
    measure_folder temp "${dir%/}"
  else
    failed getconf "getconf DARWIN_USER_TEMP_DIR" "$(said err)"
  fi
  measure_folder drafts "$HOME/agent-drafts"
}

# resend KEY VALUE LAST LASTVALUE: whether a condition already sent goes
# again: it is stale, or it got worse than the value last sent. A size with
# no usable value last sent can't show that it held steady, so it goes.
resend() {
  local key=$1 value=$2 last=$3 lastvalue=$4 window=$RESEND_AFTER urgent=$((FREE_URGENT_GIB * KIB_PER_GIB))
  case $last in '' | *[!0-9]* | 0?*) return 0 ;; esac
  case $key in
    free) [ "$value" -ge "$urgent" ] || window=$RESEND_URGENT_AFTER ;;
    failed-df | failed-du-* | failed-getconf) window=$RESEND_URGENT_AFTER ;;
  esac
  if [ "$last" -gt "$NOW" ] || [ $((NOW - last)) -ge "$window" ]; then return 0; fi
  case $key in free | temp | drafts) ;; *) return 1 ;; esac
  case $lastvalue in '' | *[!0-9]* | 0?*) return 0 ;; esac
  case $key in
    free) [ "$value" -le $((lastvalue - FREE_DROP_GIB * KIB_PER_GIB)) ] || { [ "$value" -lt "$urgent" ] && [ "$lastvalue" -ge "$urgent" ]; } ;;
    *) [ "$value" -ge $((lastvalue + FOLDER_GROWTH_GIB * KIB_PER_GIB)) ] ;;
  esac
}

# Whether any current condition goes: one with no record is new.
due() {
  local key value last lastvalue
  while IFS="$TAB" read -r key _ value; do
    IFS="$TAB" read -r last lastvalue <<<"$(awk -F '\t' -v k="$key" '$1 == k { t = $2; v = $3 } END { print t "\t" v }' "$SENT_FILE" 2>/dev/null)"
    resend "$key" "$value" "$last" "$lastvalue" && return 0
  done <"$TMP/over"
  return 1
}

message() {
  echo "The Mac mini's storage needs a look:"
  cut -f2 "$TMP/over" | sed 's/^/- /'
}

# record SEND: what is kept after this run, in $TMP/next. A message
# re-baselines every condition in it to now and its value. Without one each
# condition keeps its record, and a condition that cleared loses it, so it is
# new when it comes back, except one whose measurement failed this run.
record() {
  local sent=$SENT_FILE
  [ -f "$sent" ] || sent=/dev/null
  awk -F '\t' -v now="$NOW" -v send="$1" '
    FILENAME == ARGV[1] { held[$1] = 1; value[$1] = $3; next }
    FILENAME == ARGV[2] { unknown[$1] = 1; next }
    { old[$1] = $0 }
    END {
      for (k in held) print (send ? k "\t" now "\t" value[k] : old[k])
      for (k in unknown) if (!(k in held) && (k in old)) print old[k]
    }' "$TMP/over" "$TMP/unknown" "$sent" >"$TMP/next"
}

notify() {
  local send=0
  if [ "$DRY_RUN" = 1 ]; then
    if [ -s "$TMP/over" ]; then
      echo "WOULD   send this, unless it was sent already and has not got worse:"
      message
    else
      echo "WOULD   send nothing: nothing to send"
    fi
    return 0
  fi
  due && send=1
  # Recorded before it prints: a record that fails, as on a full disk, is
  # said in the message, which then may repeat every run.
  if record "$send" 2>/dev/null && { cmp -s "$TMP/next" "$SENT_FILE" 2>/dev/null || replace "$SENT_FILE" "$TMP/next"; }; then
    [ "$send" = 0 ] || message
  elif [ "$send" = 1 ]; then
    log "FAILED  could not record what was sent, so it may repeat"
    message
    echo "This alert couldn't be recorded, so it may repeat."
  fi
  [ "$send" = 0 ] || log "SENT    $(cut -f1 "$TMP/over" | sort -u | tr '\n' ' ')"
}

# ------------------------------------------------------------------- main

TMP=
LOCKED=0
trap cleanup EXIT
if [ "$DRY_RUN" = 0 ]; then
  # With nowhere to log or to keep what was sent, every run would repeat
  # itself, so it is a run it can't make.
  mkdir -p -- "$STATE_DIR" || exit 1
  lock || { log "SKIP    another run is in progress"; exit 0; }
fi
TMP=$(mktemp -d "${TMPDIR:-/tmp}/$PROG.XXXXXX") || exit 1
: >"$TMP/over"
: >"$TMP/unknown"
if [ "$DRY_RUN" = 0 ] && [ -f "$LOG_FILE" ] && [ "$(wc -l <"$LOG_FILE")" -gt "$LOG_MAX_LINES" ]; then
  tail -n $((LOG_MAX_LINES / 2)) "$LOG_FILE" >"$TMP/log" && replace "$LOG_FILE" "$TMP/log"
fi

[ "$DRY_RUN" = 1 ] || upkeep
measure
# Read after measuring, which can take most of an hour, so what is recorded
# is when it was sent.
NOW=${STORAGE_WATCH_NOW:-$(date +%s)}
notify
exit 0

# Shared by the scripts that load LaunchAgents. Included with
# {{ "{{" }} template "launch-agent.sh" . {{ "}}" }} after script-lib.sh, with
# domain set to the GUI domain, gui/<uid>.

# load NAME WHAT WHEN STOPS: loads com.carlosetejada.NAME from its plist, or
# reloads it when the plist is newer than the job's own marker,
# ~/Library/Logs/NAME/.loaded. STOPS says what doesn't happen while it is
# not loaded. Returns 0 when it loaded the job, 2 when the job was already
# loaded from that plist, and 1 when there is no plist or the load failed.
load() {
  local name=$1 what=$2 when=$3 stops=$4 label plist marker tries
  label="com.carlosetejada.$name"
  plist="$HOME/Library/LaunchAgents/$label.plist"
  marker="$HOME/Library/Logs/$name/.loaded"
  [ -f "$plist" ] || return 1
  if launchctl print "$domain/$label" >/dev/null 2>&1; then
    [ -e "$marker" ] && [ ! "$plist" -nt "$marker" ] && return 2
    launchctl bootout "$domain/$label" 2>/dev/null || true
    # Bootout returns before launchd has let go of a job that is running, and
    # bootstrap fails while the label is still loaded. launchd kills the job
    # 20 seconds after asking it to stop, so 30 seconds is enough.
    tries=0
    while launchctl print "$domain/$label" >/dev/null 2>&1 && [ "$tries" -lt 30 ]; do
      sleep 1
      tries=$((tries + 1))
    done
  fi
  if launchctl bootstrap "$domain" "$plist"; then
    mkdir -p "$(dirname "$marker")" && touch "$marker"
    say "loaded the $what ($when)"
  else
    warn "couldn't load $plist, so the $what is not loaded and $stops until the next apply, which tries again"
    return 1
  fi
}

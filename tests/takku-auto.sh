#!/usr/bin/env bash
# arnor's Takku auto-recorder: managed on arnor alone, its plist valid, and its
# start and stop rules run against stand-ins for `takku status`, the meeting
# check and the shortcut. Never presses a key or reads this Mac's microphone.
#
#   bash tests/takku-auto.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

others=("ci")
[ "$(uname)" = Darwin ] && others=("ci" "agent-mini" "agent-mini arnor" "laptop test-laptop")

section "only arnor"
for who in "${others[@]}"; do
  # shellcheck disable=SC2086
  sandbox $who >/dev/null 2>&1
  grep -q 'takku-auto' < <(cz managed --include=files 2>/dev/null) \
    && fail "manages nothing of it as $who" "$(cz managed --include=files | grep takku-auto)" || pass "manages nothing of it as $who"
  rm -rf "$SANDBOX"
done

if [ "$(uname)" != Darwin ]; then
  echo "takku-auto: arnor is a Mac; nothing more to check here"
  summary
  exit
fi

sandbox laptop arnor arnor >/dev/null 2>&1
grep -qx '.local/bin/takku-auto' < <(cz managed 2>/dev/null) \
  && pass "arnor gets the script in ~/.local/bin" || fail "arnor gets the script in ~/.local/bin"
plist="$SANDBOX/takku-auto.plist"
cz execute-template < "$REPO/home/private_Library/LaunchAgents/com.carlosetejada.takku-auto.plist.tmpl" > "$plist"
plutil -lint "$plist" >/dev/null 2>&1 && pass "its plist is valid" || fail "its plist is valid" "$(plutil -lint "$plist")"
[ "$(plutil -extract StartInterval raw -o - "$plist")" = 60 ] && [ "$(plutil -extract RunAtLoad raw -o - "$plist")" = true ] \
  && pass "it runs at load and every 60 seconds" || fail "it runs at load and every 60 seconds"
grep -q '^load takku-auto ' < <(cz execute-template < "$REPO/home/.chezmoiscripts/run_after_59-launch-agents.sh.tmpl") \
  && pass "the launch-agents script loads it" || fail "the launch-agents script loads it"

PY="${TAKKU_AUTO_PY:-/opt/homebrew/opt/python@3.14/bin/python3.14}"
if [ ! -x "$PY" ]; then
  echo "takku-auto: no $PY here, so the rules aren't run"
  rm -rf "$SANDBOX"
  summary
  exit
fi

section "start and stop rules"
out=$(TAKKU_AUTO="$REPO/home/dot_local/bin/executable_takku-auto" "$PY" -I - <<'PYEOF'
import importlib.machinery, importlib.util, os, sys
sys.dont_write_bytecode = True
loader = importlib.machinery.SourceFileLoader("ta", os.environ["TAKKU_AUTO"])
spec = importlib.util.spec_from_loader("ta", loader)
ta = importlib.util.module_from_spec(spec)
sys.modules["ta"] = ta
loader.exec_module(ta)

def check(name, ok):
    print(("ok   " if ok else "FAIL ") + name)

def run_steps(steps, started=False):
    """steps: (meeting, recording) per run, a minute apart; returns the moves."""
    state, moves, clock = ta.State(started=started), [], 1000.0
    for meeting, recording in steps:
        move = ta.decide(state, meeting, recording, clock)
        if move:
            state.toggled_at, state.started = clock, move == "start"
        moves.append(move)
        clock += 60
    return moves

check("one run in a meeting starts nothing", run_steps([(True, False)]) == [""])
check("two runs in a meeting start it", run_steps([(True, False)] * 2) == ["", "start"])
check("it doesn't start over a recording that is running",
      run_steps([(True, True)] * 4) == ["", "", "", ""])
check("a recording it started stops after three runs out of the meeting",
      run_steps([(True, False)] * 2 + [(True, True)] + [(False, True)] * 3)[-3:] == ["", "", "stop"])
check("a short gap doesn't stop it",
      "stop" not in run_steps([(True, False)] * 2 + [(False, True)] * 2 + [(True, True)] * 3 + [(False, True)] * 2))
check("a recording you started is never stopped", run_steps([(False, True)] * 6) == [""] * 6)
check("a recording that ended on its own clears 'started'",
      run_steps([(False, False), (False, True)] * 3, started=True)[-1] == "")
check("it waits out the cooldown after a press, then tries again if Takku still isn't recording",
      run_steps([(True, False)] * 4) == ["", "start", "", "start"])

import contextlib, io, json, tempfile, pathlib
d = pathlib.Path(tempfile.mkdtemp())
state = ta.State(on=2, off=0, started=True, toggled_at=5.0)
ta.save_state(state, d / "s" / "state.json")
check("state round-trips", ta.load_state(d / "s" / "state.json") == state)
check("a missing or broken state file means a fresh state",
      ta.load_state(d / "nope.json") == ta.State()
      and ta.load_state((d / "b.json").write_text("{") and d / "b.json") == ta.State())
check("only a status line starting with 'recording' counts",
      ta.is_recording(lambda a: "recording · Meeting · Notes\n    ABC\n")
      and not ta.is_recording(lambda a: "processing · Meeting\n    ABC\n")
      and not ta.is_recording(lambda a: ""))

from types import SimpleNamespace

def main_sends(status):
    """Runs main() as a Mac in a meeting for a while; True when it pressed the shortcut."""
    sent = []
    home = pathlib.Path(tempfile.mkdtemp())
    ta.save_state(ta.State(on=5), home / "state.json")
    ta.TAKKU = "/bin/sh"
    def read(args):
        return "123\n" if args[0].endswith("pgrep") else status
    signal = SimpleNamespace(DEFAULT_PROCESSES=("zoom",), read_signal=lambda p: SimpleNamespace(state="on"))
    with contextlib.redirect_stdout(io.StringIO()):
        rc = ta.main([], read=read, signal=signal, send=lambda: sent.append(1) or "",
                     now=lambda: 10000.0, state_path=home / "state.json")
    return rc == 0 and bool(sent)

check("in a meeting with Takku not recording, it presses the shortcut", main_sends(""))
check("in a meeting with Takku already recording, it presses nothing", not main_sends("recording · Meeting\n"))
check("when `takku status` can't be read, it presses nothing", not main_sends(None))
check("run() reports a failed command as None, not as empty output",
      ta.run(["/usr/bin/false"]) is None and ta.run(["/nonexistent/x"]) is None and ta.run(["/bin/echo", "hi"]) == "hi\n")
PYEOF
)
rc=$?
while IFS= read -r line; do
  case "$line" in
    "ok   "*) pass "${line#ok   }" ;;
    "FAIL "*) fail "${line#FAIL }" ;;
    *) fail "the rules ran" "$line" ;;
  esac
done <<< "$out"
[ "$rc" = 0 ] && pass "the rules script ran to the end" || fail "the rules script ran to the end" "exit $rc"
rm -rf "$SANDBOX"

summary

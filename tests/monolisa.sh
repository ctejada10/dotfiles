#!/usr/bin/env bash
# The MonoLisa installer, rendered for the laptop and run in a fake HOME with a
# stand-in op that serves a zip of two fake fonts. Reads no 1Password and
# touches no real font folder.
#
#   bash tests/monolisa.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

if [ "$(uname)" != Darwin ]; then
  echo "monolisa: the script runs on the Macs only; nothing to check here"
  exit 0
fi

sandbox laptop
src="$REPO/home/.chezmoiscripts/run_after_40-monolisa.sh.tmpl"
script="$SANDBOX/monolisa.sh"
cz execute-template < "$src" > "$script"
H="$SANDBOX/home"
mkdir -p "$SANDBOX/bin" "$SANDBOX/zipsrc" "$H/Library/Fonts"
printf 'regular' > "$SANDBOX/zipsrc/MonoLisa-Regular.ttf"
printf 'bold' > "$SANDBOX/zipsrc/MonoLisa-Bold.ttf"
(cd "$SANDBOX/zipsrc" && zip -q "$SANDBOX/monolisa.zip" MonoLisa-Regular.ttf MonoLisa-Bold.ttf)
# whoami succeeds; `document get` copies the zip to --out-file.
cat > "$SANDBOX/bin/op" <<STUB
#!/bin/sh
case "\$1" in
  whoami) exit 0 ;;
  document) while [ \$# -gt 0 ]; do [ "\$1" = --out-file ] && cp "$SANDBOX/monolisa.zip" "\$2"; shift; done ;;
esac
STUB
# cp that fails for the bold font while FAIL_BOLD is set, as a full disk would.
cat > "$SANDBOX/bin/cp" <<'STUB'
#!/bin/sh
if [ -n "${FAIL_BOLD:-}" ]; then
  for a; do case "$a" in *Bold*) echo "cp: No space left on device" >&2; exit 1 ;; esac; done
fi
exec /bin/cp "$@"
STUB
# Spotlight reads every installed file as this version, as it does a font a
# failed copy left behind.
version=$(sed -n "s/^version='\(.*\)'$/\1/p" "$script")
cat > "$SANDBOX/bin/mdls" <<STUB
#!/bin/sh
echo "Version $version"
STUB
# With a brew on PATH the script's library doesn't put Homebrew's own bin, and
# any real op in it, ahead of the stand-in.
printf '#!/bin/sh\nexit 0\n' > "$SANDBOX/bin/brew"
chmod +x "$SANDBOX/bin/op" "$SANDBOX/bin/cp" "$SANDBOX/bin/brew" "$SANDBOX/bin/mdls"
marker="$H/.local/state/dotfiles/fonts/monolisa.version"
run() { HOME="$H" XDG_STATE_HOME="$H/.local/state" PATH="$SANDBOX/bin:/usr/bin:/bin:/usr/sbin:/sbin" bash "$script" </dev/null 2>&1; }

section "a copy that fails"
out=$(FAIL_BOLD=1 run)
[ ! -e "$marker" ] && pass "writes no version marker, so the next apply tries again" \
  || fail "writes no version marker, so the next apply tries again" "marker says $(cat "$marker"); $out"
grep -q "couldn't copy" <<< "$out" && pass "and says so" || fail "and says so" "$out"
ls "$H"/Library/Fonts/MonoLisa* >/dev/null 2>&1 && fail "leaves no half-installed family" "$(ls "$H/Library/Fonts")" \
  || pass "leaves no half-installed family, which a later apply would take for the right version"

section "the retry"
out=$(run)
[ -f "$H/Library/Fonts/MonoLisa-Regular.ttf" ] && [ -f "$H/Library/Fonts/MonoLisa-Bold.ttf" ] \
  && pass "installs the whole family" || fail "installs the whole family" "$out"
[ -f "$marker" ] && pass "and writes the marker" || fail "and writes the marker" "$out"
rm -rf "$SANDBOX"

summary

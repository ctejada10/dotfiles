#!/usr/bin/env bash
# mac-freeze, the weekly job that captures a Mac's settings, packages and apps
# and turns them into a draft PR on this public repo. Everything runs in a
# throwaway HOME with stand-ins for defaults, brew, chezmoi, gh and hermes, and
# a local bare repo for GitHub: it never reads this Mac's settings, never
# touches Dropbox or the network, and sends nothing.
#
#   bash tests/mac-freeze.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

JOB="$REPO/home/dot_local/bin/executable_mac-freeze"
FREEZE_YAML="$REPO/home/.chezmoidata/freeze.yaml"
SETTINGS_TMPL="$REPO/home/.chezmoiscripts/run_after_30-macos-settings.sh.tmpl"

section "the starter allowlist"
data=$(sandbox ci >/dev/null 2>&1 && cz data --format json; cleanup_sandbox)
python3 -I -c '
import json, sys
f = json.loads(sys.argv[1])["freeze"]
doms, hosts, ign = f["domains"], f["host_domains"], f["ignore"]
bad = []
if len(doms) != len(set(doms)): bad.append("duplicate domain")
if not set(hosts) <= set(doms): bad.append("a host domain is not also a domain")
for d in doms:
    if d != "NSGlobalDomain" and not d.startswith("com.apple."): bad.append("not Apple: " + d)
# Sandboxed apps and the domains the settings script reaches through a variable.
no = {"com.apple.Safari", "com.apple.mail", "com.apple.Notes", "com.apple.Preview", "com.apple.TextEdit",
      "com.apple.loginwindow", "com.apple.spaces", "com.apple.Accessibility", "com.apple.universalaccess",
      "com.apple.SoftwareUpdate", "com.apple.timezone.auto", "com.apple.messageshelper.MessageController",
      "com.apple.symbolichotkeys"}
bad += ["sandboxed or root domain: " + d for d in doms if d in no]
if not {"com.apple.dock persistent-apps", "com.apple.spaces app-bindings"} <= set(ign): bad.append("the other writers are not in ignore")
if not f["hosts"]: bad.append("no expected hosts")
print("\n".join(bad)); sys.exit(1 if bad else 0)
' "$data" >"${TMPDIR:-/tmp}/mf-config.$$" 2>&1 \
  && pass "holds only Apple user-facing domains, none sandboxed or already reached through a variable" \
  || fail "holds only Apple user-facing domains, none sandboxed or already reached through a variable" "$(cat "${TMPDIR:-/tmp}/mf-config.$$")"
rm -f "${TMPDIR:-/tmp}/mf-config.$$"
# A domain the settings script names through a shell variable is root or
# already managed: none may be on the list.
vars=$(grep -oE '^[a-z_]+=(/Library/Preferences/)?com\.apple\.[A-Za-z.]+' "$SETTINGS_TMPL" | sed -E 's/^[a-z_]+=//; s#.*/##')
clash=""
for d in $vars; do grep -qx "    - $d" "$FREEZE_YAML" && clash="$clash $d"; done
[ -z "$clash" ] && pass "names no domain the settings script reaches through a variable" || fail "names no domain the settings script reaches through a variable" "$clash"

# Everything below drives a Mac's own tools, which stand-ins replace.
if [ "$(uname)" != Darwin ]; then
  summary
  exit
fi

PY=/usr/bin/python3
T="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/mac-freeze.XXXXXX")" && pwd -P)"
trap 'chmod -R u+rwx "$T" 2>/dev/null; rm -rf -- "$T"' EXIT
mkdir -p "$T/bin" "$T/fixture/host" "$T/src/.chezmoidata" "$T/src/.chezmoiscripts" "$T/src/.chezmoitemplates" "$T/tmp"
export HOME="$T/home" TMPDIR="$T/tmp"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$T/gitconfig"
unset GIT_DIR GIT_WORK_TREE
printf '[user]\n    name = Test\n    email = test@example.com\n[init]\n    defaultBranch = main\n[protocol "file"]\n    allow = always\n' >"$GIT_CONFIG_GLOBAL"
DBX="$HOME/Library/CloudStorage/Dropbox"
DEST="$DBX/backups/mac-freeze"
mkdir -p "$DBX/backups" "$HOME/Library/Containers/com.example.Boxed" "$HOME/.local/bin" "$T/Applications"
export MAC_FREEZE_PATH="$T/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export MAC_FREEZE_NOW=2026-12-19T12:00:00Z

# The fixture source: what a chezmoi source folder holds that the job reads.
cat >"$T/src/.chezmoidata/freeze.yaml" <<'YAML'
# Comments and quotes are fine.
freeze:
  hosts:
    - frodo-box
    - ghost
  domains:
    - NSGlobalDomain
    - com.apple.dock
    - com.apple.finder
    - com.apple.AppleMultitouchTrackpad
    - com.apple.screensaver
    - com.apple.menuextra.clock
    - com.example.Allowed
  host_domains:
    - com.apple.screensaver
  ignore:
    - "NSGlobalDomain IgnoredKey"
YAML
cat >"$T/src/.chezmoiscripts/run_after_30-macos-settings.sh.tmpl" <<'TMPL'
{{- if and .isMac (not .ci) -}}
#!/bin/bash
SCRIPT=macos-settings
defaults_set NSGlobalDomain AppleShowScrollBars string WhenScrolling
defaults_set NSGlobalDomain com.apple.mouse.scaling float 2.5
defaults_set com.apple.dock tilesize int 36
defaults_set com.apple.dock show-recents bool true
defaults_set com.apple.finder NewWindowTarget string PfHm
defaults_set com.apple.finder NewWindowTargetPath string "file://$HOME/"
defaults_unset com.apple.LaunchServices LSQuarantine
defaults_set_root /Library/Preferences/com.apple.windowserver DisplayResolutionEnabled bool true
defaults_set "$su" AutomaticDownload bool true
{{- if eq .role "laptop" }}
defaults_set com.apple.dock orientation string left
{{- else }}
defaults_set com.apple.dock orientation string bottom
{{- end }}
{{- if .isAgent }}
defaults_set com.apple.dock launchanim bool false
{{- end }}
restart_touched
defaults_summary
exit 0
{{ end -}}
TMPL
cat >"$T/src/.chezmoitemplates/finder-view.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>FXPreferredViewStyle</key><string>clmv</string><key>ShowStatusBar</key><true/></dict></plist>
PLIST

# The Mac's own tools. defaults serves the fixture plists and refuses every
# write; its calls are logged so the tests can see what was read.
cat >"$T/bin/defaults" <<EOF
#!/bin/bash
echo "\$*" >>"$T/defaults.log"
dir="$T/fixture"
if [ "\$1" = -currentHost ]; then dir="$T/fixture/host"; shift; fi
case \$1 in
  domains) cat "$T/fixture/domains" ;;
  export)
    if [ -f "\$dir/\$2.plist" ]; then cat "\$dir/\$2.plist"
    else echo '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict/></plist>'; fi ;;
  read)
    [ -f "\$dir/\$2.plist" ] && /usr/bin/python3 -I -c '
import plistlib, sys
d = plistlib.load(open(sys.argv[1], "rb"))
if sys.argv[2] not in d: sys.exit(1)
v = d[sys.argv[2]]
print(int(v) if isinstance(v, bool) else v)' "\$dir/\$2.plist" "\$3" ;;
  *) echo "defaults: this stand-in only reads" >&2; exit 64 ;;
esac
EOF
cat >"$T/bin/brew" <<EOF
#!/bin/bash
echo "\$*" >>"$T/brew.log"
case "\$*" in
  "bundle dump --file=-"*) cat "$T/fixture/brewdump" ;;
  "info --cask --json=v2 --installed") cat "$T/fixture/caskinfo" ;;
  *) exit 1 ;;
esac
EOF
cat >"$T/bin/chezmoi" <<EOF
#!/bin/bash
echo "\$*" >>"$T/chezmoi.log"
[ "\$1" = status ] && { cat "$T/fixture/status"; exit 0; }
exit 1
EOF
chmod +x "$T/bin/defaults" "$T/bin/brew" "$T/bin/chezmoi"

# What this Mac holds. Every value that must not reach the repo is built here
# at run time, so this file carries no token-looking text of its own.
FIXTURE_HOME="$HOME" "$PY" -I - "$T/fixture" <<'PYEOF'
import base64, datetime, hashlib, os, plistlib, sys
out, home = sys.argv[1], os.environ["FIXTURE_HOME"]
blob = base64.b64encode(hashlib.sha256(b"fixture").digest()).decode()
def put(domain, d, host=False):
    with open(os.path.join(out, "host" if host else "", domain + ".plist"), "wb") as f:
        plistlib.dump(d, f)
put("NSGlobalDomain", {
    "AppleShowScrollBars": "WhenScrolling", "com.apple.mouse.scaling": 2.5,
    "NSAutomaticQuoteSubstitutionEnabled": False, "KeyRepeat": 2, "com.apple.trackpad.scaling": 1.5,
    "DocsFolder": home + "/Documents",
    "AKLastLocale": "en_US", "apiToken": "sometext", "NSWindow Frame Foo": "10 10 100 100",
    "LastSyncDate": datetime.datetime(2026, 1, 1), "NestedThing": {"a": 1}, "ListThing": [1, 2],
    "ContactNote": "write to someone@example.com", "Blob": blob,
    "SomeURL": "https://example.com/p?x=1", "CredURL": "https://user:pw@example.com/",
    "Handle": "123e4567-e89b-12d3-a456-426614174000", "LongText": "x" * 250,
    "Greeting": "hello frodo-box", "Templ": "a {{ b }}", "Multi": "one\ntwo",
    "IgnoredKey": "gone"})
put("com.apple.dock", {"tilesize": 36, "show-recents": False, "orientation": "left", "autohide": True, "magnification": True, "largesize": 64,
                       "persistent-apps": [{"a": 1}], "trash-full": True, "mod-count": 5})
put("com.apple.finder", {"NewWindowTargetPath": "file://" + home + "/", "ShowPathbar": True, "ShowStatusBar": True, "NewWindowTarget": "PfHm",
                         "FXPreferredViewStyle": "clmv", "GoToField": "~/x"})
put("com.apple.AppleMultitouchTrackpad", {"Clicking": 1})
put("com.apple.menuextra.clock", {"ShowAMPM": True, "ShowDate": 0})
put("com.apple.screensaver", {"idleTime": 600, "moduleDict": {"a": 1}}, host=True)
put("com.apple.Unlisted", {"Foo": True})
put("com.example.Allowed", {"Theme": "dark", "Token": "x"})
put("com.example.App", {"Opt": True, "Name": "x"})
put("com.example.OnlyDict", {"D": {}})
put("com.example.Boxed", {"Opt": True})
PYEOF
echo "com.apple.dock, com.apple.finder, com.apple.Unlisted, com.example.Allowed, com.example.App, com.example.OnlyDict, com.example.Boxed, com.apple.menuextra.clock, group.com.example.Shared, pbs, .Hidden" >"$T/fixture/domains"
cat >"$T/fixture/brewdump" <<'EOF'
tap "carlocab/personal"
tap "newtap/x"
# Simple, modern, secure file encryption
brew "git"
brew "sshpass", restart_service: :changed
brew "unrar"
brew "ripgrep"
brew "foo", args: ["HEAD"]
cask "ghostty"
cask "newcask"
cask "claude"
mas "Numbers", id: 361304891
mas "NewApp", id: 111
vscode "vscodevim.vim"
vscode "new.ext"
uv "ruff"
EOF
cat >"$T/fixture/caskinfo" <<'EOF'
{"casks":[{"token":"claude","artifacts":[{"app":["Claude.app"]},{"zap":[{"trash":["~/x"]}]}]},{"token":"ghostty","artifacts":[{"app":["Ghostty.app"]}]}]}
EOF
printf ' M .zshrc\nA  .config/new\n' >"$T/fixture/status"
mkdir -p "$T/Applications/Claude.app" "$T/Applications/Numbers.app/Contents/_MASReceipt" "$T/Applications/Manual.app"
: >"$T/Applications/Numbers.app/Contents/_MASReceipt/receipt"
: >"$T/Applications/notes.txt"

# state_of DIR...: every path and the checksum of every file, for comparing.
state_of() { find "$@" 2>/dev/null | LC_ALL=C sort | while IFS= read -r p; do if [ -f "$p" ]; then shasum "$p"; else echo "$p"; fi; done; }
capture() { "$PY" -B "$JOB" capture --source "$T/src" --role laptop --hostname frodo-box --display "Frodo's Box" --apps "$T/Applications" --dest "$DEST" "$@" >"$T/out" 2>&1; RC=$?; }
J="$DEST/frodo-box.json"
# jq_py CODE: runs CODE with the capture as d.
jq_py() { "$PY" -I -c 'import json, sys
d = json.load(open(sys.argv[1]))
exec(sys.argv[2])' "$J" "$1"; }

section "capture: what is kept"
capture
[ "$RC" = 0 ] && [ -f "$J" ] && pass "writes <hostname>.json into the backups folder" || fail "writes <hostname>.json into the backups folder" "$(cat "$T/out")"
want='NSGlobalDomain DocsFolder string "$HOME/Documents" False
NSGlobalDomain KeyRepeat int 2 False
NSGlobalDomain NSAutomaticQuoteSubstitutionEnabled bool false False
NSGlobalDomain com.apple.trackpad.scaling float 1.5 False
com.apple.AppleMultitouchTrackpad Clicking int 1 False
com.apple.dock autohide bool true False
com.apple.dock largesize int 64 False
com.apple.dock magnification bool true False
com.apple.finder ShowPathbar bool true False
com.apple.menuextra.clock ShowAMPM bool true False
com.apple.menuextra.clock ShowDate int 0 False
com.apple.screensaver idleTime int 600 True
com.example.Allowed Theme string "dark" False'
got=$(jq_py 'for s in sorted(d["settings"], key=lambda s: (s["domain"], s["key"])): print(s["domain"], s["key"], s["type"], json.dumps(s["value"]), s["host"])')
[ "$got" = "$want" ] \
  && pass "only plain values of listed domains, a home path as \$HOME, host domains read with -currentHost" \
  || fail "only plain values of listed domains, a home path as \$HOME, host domains read with -currentHost" "$(diff <(echo "$want") <(echo "$got"))"
leaks=""
for leak in someone@example.com 123e4567 example.com/p user:pw '{{' apiToken AKLastLocale Unlisted; do
  grep -qF -- "$leak" "$J" && leaks="$leak $leaks"
done
[ -z "$leaks" ] && pass "the file holds nothing that was filtered out" || fail "the file holds nothing that was filtered out" "$leaks"
counts=$(jq_py 'print(*(k + "=" + str(v) for k, v in sorted(d["skipped"].items())))')
[ "$counts" = "Apple domain not on the list=1 ignored=1 key on the denylist=7 managed=9 not a plain value=5 sandboxed domain=1 value filtered=9" ] \
  && pass "every drop is counted under its reason" || fail "every drop is counted under its reason" "$counts"
cands=$(jq_py 'print(*d["candidates"])')
[ "$cands" = "com.example.App" ] \
  && pass "a third-party domain with plain values is a candidate, by name; one with only nested values or a sandbox is not" \
  || fail "a third-party domain with plain values is a candidate, by name; one with only nested values or a sandbox is not" "$cands"
! grep -q 'export com.apple.Unlisted\|export com.example.Boxed\|export group\|export pbs\|export .Hidden' "$T/defaults.log" \
  && pass "an unlisted Apple domain, a sandboxed one, a group container and a bare daemon name are never read" || fail "an unlisted Apple domain, a sandboxed one, a group container and a bare daemon name are never read" "$(cat "$T/defaults.log")"
! grep -qvE '^(-currentHost )?(export|read|domains)( |$)' "$T/defaults.log" \
  && pass "defaults is only ever asked to read" || fail "defaults is only ever asked to read" "$(grep -vE '^(-currentHost )?(export|read|domains)( |$)' "$T/defaults.log")"

section "capture: settings the script already sets"
jq_py 'import sys
keys = {(s["domain"], s["key"]) for s in d["settings"]}
gone = [("NSGlobalDomain", "AppleShowScrollBars"), ("com.apple.dock", "tilesize"), ("com.apple.finder", "NewWindowTarget"),
        ("com.apple.finder", "ShowStatusBar"), ("com.apple.finder", "FXPreferredViewStyle"), ("NSGlobalDomain", "IgnoredKey"),
        ("NSGlobalDomain", "com.apple.mouse.scaling")]
sys.exit(any(g in keys for g in gone))' \
  && pass "a defaults_set line, a finder-view.plist key and an ignore line each keep a key out" || fail "a defaults_set line, a finder-view.plist key and an ignore line each keep a key out"
drift=$(jq_py 'print(*sorted(d["drift"]))')
[ "$drift" = "com.apple.dock show-recents" ] \
  && pass "a managed setting whose live value differs is named, and matching ones are not" || fail "a managed setting whose live value differs is named, and matching ones are not" "$drift"
"$PY" -B "$JOB" capture --source "$T/src" --role agent-mini --hostname frodo-box --display "Frodo's Box" --apps "$T/Applications" --dest "$DBX/backups/mini" >"$T/out2" 2>&1
drift2=$("$PY" -I -c 'import json, sys; print(*sorted(json.load(open(sys.argv[1]))["drift"]))' "$DBX/backups/mini/frodo-box.json")
[ "$drift2" = "com.apple.dock launchanim com.apple.dock orientation com.apple.dock show-recents" ] \
  && pass "and each role is checked against its own branch of the template" || fail "and each role is checked against its own branch of the template" "$drift2"
rm -rf "$DBX/backups/mini"

section "capture: packages, apps and dotfiles"
pk=$(jq_py 'print(len(d["brew"]), d["brew"][0], sorted(d["cask_apps"]))')
[ "$pk" = "15 tap \"carlocab/personal\" ['Claude.app', 'Ghostty.app']" ] \
  && pass "the Brewfile dump, minus its comments, and the apps the installed casks provide" || fail "the Brewfile dump, minus its comments, and the apps the installed casks provide" "$pk"
apps=$(jq_py 'print(*(a["name"] + ":" + str(a["mas"]) for a in d["apps"]))')
[ "$apps" = "Claude.app:False Manual.app:False Numbers.app:True" ] \
  && pass "the .app names, and which came from the App Store" || fail "the .app names, and which came from the App Store" "$apps"
st=$(jq_py 'print(*("%s|%s" % tuple(x) for x in d["chezmoi"]))')
[ "$st" = " M|.zshrc A |.config/new" ] && pass "chezmoi status as letters and paths only" || fail "chezmoi status as letters and paths only" "$st"
who=$(jq_py 'print(d["host"]["hostname"], d["host"]["role"], d["host"]["displayName"], d["captured_at"])')
[ "$who" = "frodo-box laptop Frodo's Box 2026-12-19T12:00:00Z" ] && pass "who captured it, and when" || fail "who captured it, and when" "$who"

section "capture: where it writes"
cp "$J" "$T/first.json"
capture
cmp -s "$T/first.json" "$J" && [ -z "$(find "$DEST" -name '.*' -o -name '*.tmp*' | head -1)" ] \
  && pass "a second run at the same time is byte-identical and leaves no temporary file" || fail "a second run at the same time is byte-identical and leaves no temporary file"
state_of "$HOME" >"$T/before"
capture --dry-run
state_of "$HOME" >"$T/after"
cmp -s "$T/before" "$T/after" && [ "$RC" = 0 ] && grep -q 'settings' "$T/out" \
  && pass "a dry run writes nothing, no log included, and prints what it found" || fail "a dry run writes nothing, no log included, and prints what it found" "$(cat "$T/out"; diff "$T/before" "$T/after")"
! grep -qE 'Documents|dark|PfHm' "$T/out" && pass "and prints no setting value" || fail "and prints no setting value" "$(cat "$T/out")"
state_of "$DBX" >"$T/before"
"$PY" -B "$JOB" capture --source "$T/src" --role laptop --hostname frodo-box --display x --apps "$T/Applications" --dest "$DBX/nobackups/mac-freeze" >"$T/out" 2>&1
RC=$?
state_of "$DBX" >"$T/after"
[ "$RC" = 1 ] && cmp -s "$T/before" "$T/after" && grep -q 'nobackups' "$HOME/Library/Logs/mac-freeze/mac-freeze.log" \
  && pass "with no backups folder it makes nothing in Dropbox and logs why" || fail "with no backups folder it makes nothing in Dropbox and logs why" "$(cat "$T/out")"
mv "$T/src/.chezmoidata/freeze.yaml" "$T/freeze.away"
capture --dest "$DEST.none"
mv "$T/freeze.away" "$T/src/.chezmoidata/freeze.yaml"
[ "$RC" = 1 ] && [ ! -e "$DEST.none" ] && pass "with no allowlist it captures nothing (fails closed)" || fail "with no allowlist it captures nothing (fails closed)" "$(cat "$T/out")"

summary

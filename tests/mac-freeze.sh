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
T="$(mktemp -d "${TMPDIR:-/tmp}/mac-freeze.XXXXXX")" || exit 1
T="$(cd "$T" && pwd -P)"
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
{{ template "script-lib.sh" . }}
{{ template "defaults.sh" . }}
defaults_set NSGlobalDomain AppleShowScrollBars string WhenScrolling
defaults_set NSGlobalDomain com.apple.mouse.scaling float 2.5
defaults_set com.apple.dock tilesize int 36
defaults_set com.apple.dock show-recents bool true
defaults_set com.apple.finder NewWindowTarget string PfHm
defaults_set com.apple.finder NewWindowTargetPath string "file://$HOME/"
defaults_unset com.apple.LaunchServices LSQuarantine
defaults_set_root /Library/Preferences/com.apple.windowserver DisplayResolutionEnabled bool true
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
tap "newtap/x", trusted: { casks: ["extra"], formulae: ["tool"] }
# Simple, modern, secure file encryption
brew "git"
brew "sshpass", restart_service: :changed
brew "unrar"
brew "ripgrep"
brew "foo", args: ["HEAD"]
brew "colima"
brew "newtap/x/tool", trusted: true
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
[ "$pk" = "17 tap \"carlocab/personal\" ['Claude.app', 'Ghostty.app']" ] \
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
cp "$J" "$T/before.json"; mv "$T/fixture/com.apple.dock.plist" "$T/dock.away"; echo 'not a plist' >"$T/fixture/com.apple.dock.plist"
capture
mv "$T/dock.away" "$T/fixture/com.apple.dock.plist"
[ "$RC" = 1 ] && cmp -s "$T/before.json" "$J" && grep -q 'com.apple.dock' "$T/out" \
  && pass "a listed domain defaults cannot export fails the capture and keeps the last one" || fail "a listed domain defaults cannot export fails the capture and keeps the last one" "$(cat "$T/out")"
cp "$T/before.json" "$J"


# ------------------------------------------------------------------ publish

# GitHub: a local bare repo, and stand-ins for gh and hermes that record what
# they are asked. The seed holds a settings script that renders, a Brewfile,
# the freeze config and a pre-commit hook that records that it ran.
SEED="$T/seed"
mkdir -p "$SEED/home/.chezmoidata" "$SEED/home/.chezmoiscripts" "$SEED/home/.chezmoitemplates" "$SEED/.githooks"
echo home >"$SEED/.chezmoiroot"
grep -v -- '- ghost' "$T/src/.chezmoidata/freeze.yaml" >"$SEED/home/.chezmoidata/freeze.yaml"
cp "$T/src/.chezmoiscripts/run_after_30-macos-settings.sh.tmpl" "$SEED/home/.chezmoiscripts/"
cp "$T/src/.chezmoitemplates/finder-view.plist" "$SEED/home/.chezmoitemplates/"
cat >"$SEED/Brewfile" <<'RUBY'
# A fixture Brewfile.
role = ENV.fetch("HOMEBREW_TILDE_ROLE")

brew "bat"
brew "git"
brew "hudochenkov/sshpass/sshpass", trusted: true
cask "ghostty"

if role == "laptop"
  tap "carlocab/personal"
  brew "carlocab/personal/unrar", trusted: true
  cask "claude"
  # cask "rectangle-pro"
  unless ENV["HOMEBREW_TILDE_MAS"] == "0"
    mas "Numbers", id: 361304891
  end
  vscode "vscodevim.vim"
end

if role == "agent-mini"
  brew "colima"
  brew "shellcheck"
end
RUBY
# HOOK_ADVANCE names a script the hook runs once, so a test can move the
# remote between the job's commit and its push.
printf '#!/bin/sh\necho ran >>"$(git rev-parse --git-dir)/hook-ran"\nif [ -e "$HOOK_FAIL" ]; then echo "hook says no" >&2; exit 1; fi\nif [ -n "${HOOK_ADVANCE:-}" ] && [ -e "$HOOK_ADVANCE" ]; then sh "$HOOK_ADVANCE"; fi\nexit 0\n' >"$SEED/.githooks/pre-commit"
chmod +x "$SEED/.githooks/pre-commit"
export HOOK_FAIL="$T/hook-fail"
git -C "$SEED" init -q
git -C "$SEED" add -A
git -C "$SEED" commit -q -m seed
git clone -q --bare "$SEED" "$T/remote.git"
BASE=$(git -C "$T/remote.git" rev-parse main)

cat >"$T/bin/gh" <<EOF
#!/bin/bash
echo "\$*" >>"$T/gh.log"
case "\$1 \$2" in
  "pr list") cat "$T/gh-prlist.json" ;;
  "pr create"|"pr edit")
    prev=""; for a in "\$@"; do [ "\$prev" = --body-file ] && cp "\$a" "$T/pr-body.md"; prev=\$a; done
    [ "\$2" = create ] && echo "https://github.com/o/dotfiles/pull/7"
    exit 0 ;;
  *) exit 1 ;;
esac
EOF
cat >"$HOME/.local/bin/hermes" <<EOF
#!/bin/bash
echo "\$*" >>"$T/hermes.args"
cat >>"$T/hermes.msgs"
printf '\\n-----\\n' >>"$T/hermes.msgs"
EOF
chmod +x "$T/bin/gh" "$HOME/.local/bin/hermes"
echo '[]' >"$T/gh-prlist.json"
# gh's own fields say whose branch a PR's head is: a fork's PR can take any name.
OPEN_PR='[{"number":7,"headRefName":"freeze/frodo-box-2026-12-19","isCrossRepository":false,"headRepositoryOwner":{"login":"o"},"url":"https://github.com/o/dotfiles/pull/7"}]'

CLONE="$HOME/Library/Caches/mac-freeze/clone"
publish() { "$PY" -B "$JOB" publish --dest "$DEST" --remote "$T/remote.git" --repo o/dotfiles "$@" >"$T/out" 2>&1; RC=$?; }
refs() { git -C "$T/remote.git" for-each-ref --format='%(refname) %(objectname)'; }
messages() { [ -f "$T/hermes.args" ] && wc -l <"$T/hermes.args" | tr -d ' ' || echo 0; }
calls() { if [ -f "$T/gh.log" ]; then grep -c "^$1" "$T/gh.log" || true; else echo 0; fi; }
BRANCH=freeze/frodo-box-2026-12-19
SCRIPT_PATH=home/.chezmoiscripts/run_after_30-macos-settings.sh.tmpl
# set_live DOMAIN KEY JSON: change a value on the pretend Mac, then capture it again.
set_live() {
  "$PY" -I -c 'import json, plistlib, sys
f = sys.argv[1] + "/" + sys.argv[2] + ".plist"
d = plistlib.load(open(f, "rb"))
d[sys.argv[3]] = json.loads(sys.argv[4])
plistlib.dump(d, open(f, "wb"))' "$T/fixture" "$1" "$2" "$3"
}
recapture() { capture >/dev/null; }

section "publish: a dry run"
state_of "$HOME" "$DEST" >"$T/before"
refs >"$T/refs.before"
publish --dry-run
state_of "$HOME" "$DEST" >"$T/after"
[ "$RC" = 0 ] && cmp -s "$T/before" "$T/after" && [ "$(refs)" = "$(cat "$T/refs.before")" ] \
  && [ "$(messages)" = 0 ] && [ "$(calls 'pr ')" = 0 ] \
  && pass "pushes nothing, sends nothing, calls no gh and writes nothing outside its temp folder" \
  || fail "pushes nothing, sends nothing, calls no gh and writes nothing outside its temp folder" "$(cat "$T/out"; diff "$T/before" "$T/after")"
grep -qE 'would change Brewfile: \+[0-9]+ -0$' "$T/out" && grep -qE "would change $SCRIPT_PATH: \\+[0-9]+ -0\$" "$T/out" \
  && ! grep -qE '^[+-]|dark|Documents|PfHm|WhenScrolling' "$T/out" \
  && pass "it prints the files it would change and how many lines, never a setting value" \
  || fail "it prints the files it would change and how many lines, never a setting value" "$(cat "$T/out")"
grep -q 'Manual.app' "$T/out" && grep -q 'com.example.App' "$T/out" && grep -q 'com.apple.dock show-recents' "$T/out" \
  && pass "and the report" || fail "and the report" "$(cat "$T/out")"
! grep -q . < <(find "$TMPDIR" -mindepth 1 -maxdepth 1 -name 'mac-freeze*') && pass "and removes its temp folder" || fail "and removes its temp folder"

section "publish: a real run"
publish
[ "$RC" = 0 ] && pass "exits 0" || fail "exits 0" "$(cat "$T/out")"
tip=$(git -C "$T/remote.git" rev-parse "$BRANCH" 2>/dev/null)
[ -n "$tip" ] && [ "$(git -C "$T/remote.git" rev-parse "$BRANCH^")" = "$BASE" ] \
  && [ "$(git -C "$T/remote.git" rev-parse main)" = "$BASE" ] \
  && pass "pushes freeze/<host>-<date>, one commit on main, and leaves main alone" || fail "pushes freeze/<host>-<date>, one commit on main, and leaves main alone" "$(refs)"
[ "$(git -C "$T/remote.git" log -1 --format=%s "$BRANCH")" = "Freeze Frodo's Box's setup as of 2026-12-19" ] \
  && [ "$(git -C "$T/remote.git" diff --name-only "$BASE" "$BRANCH" | tr '\n' ' ')" = "Brewfile $SCRIPT_PATH " ] \
  && pass "with the job's title, touching only the settings script and the Brewfile" || fail "with the job's title, touching only the settings script and the Brewfile" "$(git -C "$T/remote.git" log -1 --stat "$BRANCH")"
[ -s "$CLONE/.git/hook-ran" ] && pass "the repo's pre-commit hook ran" || fail "the repo's pre-commit hook ran"
grep -q '^pr create .*--draft' "$T/gh.log" && grep -q -- "--head $BRANCH" "$T/gh.log" && [ "$(calls 'pr create')" = 1 ] \
  && pass "opens one draft PR for it" || fail "opens one draft PR for it" "$(cat "$T/gh.log")"
[ "$(messages)" = 1 ] && grep -qx 'send --to telegram -q' "$T/hermes.args" && grep -q 'pull/7' "$T/hermes.msgs" && grep -q "Frodo's Box" "$T/hermes.msgs" \
  && pass "and sends one Hermes message with the link" || fail "and sends one Hermes message with the link" "$(cat "$T/hermes.args" "$T/hermes.msgs" 2>&1)"
body=$(cat "$T/pr-body.md")
for h in '## Why' '## What changed' '## Proof'; do grep -qx "$h" <<< "$body" || missed="$missed $h"; done
[ -z "${missed:-}" ] && pass "the PR body has Why, What changed and Proof" || fail "the PR body has Why, What changed and Proof" "$missed"
grep -q 'Manual.app' <<< "$body" && grep -q 'bat' <<< "$body" && grep -q 'com.example.App' <<< "$body" \
  && grep -q 'com.apple.dock show-recents' <<< "$body" && grep -q '2026-12-19T12:00:00Z' <<< "$body" \
  && grep -q '0h old when published' <<< "$body" \
  && pass "with the report: an app nothing installs, a Brewfile entry not installed, a candidate domain, a drifted setting, the capture time" \
  || fail "with the report: an app nothing installs, a Brewfile entry not installed, a candidate domain, a drifted setting, the capture time" "$body"
grep -q 'Dotfiles chezmoi reports as changed .*: 2; the Hermes message names them' <<< "$body" && ! grep -qE 'zshrc|config/new' <<< "$body" \
  && grep -q '\.zshrc' "$T/hermes.msgs" && grep -q '\.config/new' "$T/hermes.msgs" \
  && pass "the body counts the changed dotfiles and names none, and the Hermes message names them" \
  || fail "the body counts the changed dotfiles and names none, and the Hermes message names them" "$body
$(cat "$T/hermes.msgs")"
! grep -qE 'dark|Documents|PfHm|—' <<< "$body" && pass "and no setting value and no em dash" || fail "and no setting value and no em dash" "$body"

section "publish: the settings section and the Brewfile block"
git -C "$T/remote.git" show "$BRANCH:$SCRIPT_PATH" >"$T/script.tmpl"
want_section='# mac-freeze begin laptop
defaults_set NSGlobalDomain DocsFolder string "$HOME/Documents"
defaults_set NSGlobalDomain KeyRepeat int 2
defaults_set NSGlobalDomain NSAutomaticQuoteSubstitutionEnabled bool false
defaults_set NSGlobalDomain com.apple.trackpad.scaling float 1.5
defaults_set com.apple.AppleMultitouchTrackpad Clicking int 1
defaults_set com.apple.dock autohide bool true
defaults_set com.apple.dock largesize int 64
defaults_set com.apple.dock magnification bool true
defaults_set com.apple.finder ShowPathbar bool true
defaults_set com.apple.menuextra.clock ShowAMPM bool true
defaults_set com.apple.menuextra.clock ShowDate int 0
defaults_set_host com.apple.screensaver idleTime int 600
defaults_set com.example.Allowed Theme string dark'
got_section=$(grep -vE '^\{\{|^# mac-freeze (begin|end)' "$T/script.tmpl" | sed -n '/^defaults_set NSGlobalDomain DocsFolder/,/^defaults_set com.example.Allowed/p')
[ "$got_section" = "$(sed 1d <<< "$want_section")" ] \
  && pass "one section for the role: sorted defaults_set and defaults_set_host lines, values quoted, the home path as \$HOME" \
  || fail "one section for the role: sorted defaults_set and defaults_set_host lines, values quoted, the home path as \$HOME" "$(diff <(sed 1d <<< "$want_section") <(echo "$got_section"))"
[ "$(grep -c '^# mac-freeze begin laptop' "$T/script.tmpl")" = 1 ] && [ "$(grep -c '^# mac-freeze end laptop' "$T/script.tmpl")" = 1 ] \
  && awk '/^# mac-freeze end laptop/ {e=NR} /^restart_touched$/ {r=NR} END {exit !(e && r && e < r)}' "$T/script.tmpl" \
  && pass "sitting before restart_touched and the summary, so its settings are counted and restart what they change" \
  || fail "sitting before restart_touched and the summary, so its settings are counted and restart what they change"
git -C "$T/remote.git" diff --numstat "$BASE" "$BRANCH" -- "$SCRIPT_PATH" Brewfile | awk '$2 != 0 {bad = 1} END {exit bad}' \
  && pass "and the diff only adds lines: no hand-written line is touched" || fail "and the diff only adds lines: no hand-written line is touched"
git -C "$T/remote.git" show "$BRANCH:Brewfile" >"$T/Brewfile.new"
want_block='# mac-freeze begin laptop
if role == "laptop"
  tap "newtap/x", trusted: { casks: ["extra"], formulae: ["tool"] }
  brew "colima"
  brew "foo"
  brew "newtap/x/tool", trusted: true
  brew "ripgrep"
  cask "newcask"
  unless ENV["HOMEBREW_TILDE_MAS"] == "0"
    mas "NewApp", id: 111
  end
  vscode "new.ext"
end
# mac-freeze end laptop'
got_block=$(sed -n '/^# mac-freeze begin laptop/,/^# mac-freeze end laptop/p' "$T/Brewfile.new" | sed '1s/:.*//')
[ "$got_block" = "$want_block" ] && pass "the Brewfile block holds only what is installed and not listed for its role, with no option but trusted:, in its own role's if" \
  || fail "the Brewfile block holds only what is installed and not listed for its role, with no option but trusted:, in its own role's if" "$(diff <(echo "$want_block") <(echo "$got_block"))"
grep -qx '  brew "colima"' <<< "$got_block" && pass "a package listed only under the other role's block is still captured for this one" \
  || fail "a package listed only under the other role's block is still captured for this one" "$got_block"
grep -qxF '  brew "newtap/x/tool", trusted: true' <<< "$got_block" && grep -qxF '  tap "newtap/x", trusted: { casks: ["extra"], formulae: ["tool"] }' <<< "$got_block" \
  && pass "a tapped formula and its tap keep the trusted: option the dump wrote" || fail "a tapped formula and its tap keep the trusted: option the dump wrote" "$got_block"
cat >"$T/entries.rb" <<'RUBY'
$e = []
%w[tap brew cask mas vscode].each do |k|
  Object.send(:define_method, k) do |name, **o|
    t = o[:trusted]
    t = t.nil? ? "" : " trusted=" + (t == true ? "true" : t.map { |a, v| "#{a}:#{v.join("+")}" }.join(";"))
    $e << "#{k} #{name}#{t}"
  end
end
ENV["HOMEBREW_TILDE_ROLE"] = ARGV[0]
eval(File.read(ARGV[1]), TOPLEVEL_BINDING)
puts $e.sort
RUBY
git -C "$T/remote.git" show "$BASE:Brewfile" >"$T/Brewfile.old"
for role in laptop agent-mini; do
  /usr/bin/ruby -c "$T/Brewfile.new" >/dev/null 2>&1 && old=$(HOMEBREW_TILDE_MAS=1 /usr/bin/ruby "$T/entries.rb" "$role" "$T/Brewfile.old" 2>&1) \
    && new=$(HOMEBREW_TILDE_MAS=1 /usr/bin/ruby "$T/entries.rb" "$role" "$T/Brewfile.new" 2>&1)
  extra=$(comm -13 <(echo "$old") <(echo "$new") | tr '\n' ',')
  lost=$(comm -23 <(echo "$old") <(echo "$new"))
  case $role in
    laptop) [ "$extra" = 'brew colima,brew foo,brew newtap/x/tool trusted=true,brew ripgrep,cask newcask,mas NewApp,tap newtap/x trusted=casks:extra;formulae:tool,vscode new.ext,' ] && [ -z "$lost" ] \
      && pass "$role: the Brewfile loads and gains exactly its block" || fail "$role: the Brewfile loads and gains exactly its block" "extra=$extra lost=$lost old=$old"
      ;;
    *) [ -z "$extra" ] && [ -z "$lost" ] && [ -n "$new" ] \
      && pass "$role: the Brewfile loads and gains nothing from another role's block" || fail "$role: the Brewfile loads and gains nothing from another role's block" "extra=$extra lost=$lost"
      ;;
  esac
done
# The settings script renders for both roles, and only the laptop gets its section.
for role in laptop agent-mini; do
  sandbox "$role" frodo-box "Frodo Box" >/dev/null 2>&1
  cz execute-template <"$T/script.tmpl" >"$T/rendered-$role.sh" 2>"$T/render-err"
  cleanup_sandbox
  bash -n "$T/rendered-$role.sh" 2>"$T/render-err" || { fail "$role: the settings script renders and parses" "$(cat "$T/render-err")"; continue; }
  if [ "$role" = laptop ]; then
    grep -q 'defaults_set com.apple.dock autohide bool true' "$T/rendered-$role.sh" && pass "laptop: the settings script renders with its section" || fail "laptop: the settings script renders with its section"
  else
    ! grep -q 'autohide' "$T/rendered-$role.sh" && pass "agent-mini: it renders without the laptop's section" || fail "agent-mini: it renders without the laptop's section"
  fi
done
set_live com.apple.dock autohide false
out=$(PATH="$T/bin:$PATH" DOTFILES_CHECK=1 bash "$T/rendered-laptop.sh" 2>&1)
grep -qx 'macos-settings: would set com.apple.dock autohide = 1 (now: 0)' <<< "$out" && ! grep -q 'magnification' <<< "$out" && ! grep -q 'Clicking' <<< "$out" \
  && pass "DOTFILES_CHECK says what it would set for a drifted key and nothing for a matching one" \
  || fail "DOTFILES_CHECK says what it would set for a drifted key and nothing for a matching one" "$out"
set_live com.apple.dock autohide true

section "publish: the same capture again"
echo "$OPEN_PR" >"$T/gh-prlist.json"
refs >"$T/refs.before"
n=$(messages)
publish
[ "$RC" = 0 ] && [ "$(refs)" = "$(cat "$T/refs.before")" ] && [ "$(messages)" = "$n" ] && [ "$(calls 'pr create')" = 1 ] && [ "$(calls 'pr edit')" = 0 ] \
  && pass "makes no commit, pushes nothing, edits no PR and sends nothing" || fail "makes no commit, pushes nothing, edits no PR and sends nothing" "$(cat "$T/out"; refs)"

section "publish: a changed capture"
set_live NSGlobalDomain KeyRepeat 3
recapture
publish
[ "$RC" = 0 ] && [ "$(git -C "$T/remote.git" rev-parse "$BRANCH^")" = "$tip" ] && [ "$(messages)" = 2 ] && [ "$(calls 'pr edit')" = 1 ] && [ "$(calls 'pr create')" = 1 ] \
  && grep -qx 'defaults_set NSGlobalDomain KeyRepeat int 3' < <(git -C "$T/remote.git" show "$BRANCH:$SCRIPT_PATH") \
  && pass "an open freeze/<host>-* PR gets a commit on top, its body updated, and a second message" || fail "an open freeze/<host>-* PR gets a commit on top, its body updated, and a second message" "$(cat "$T/out"; cat "$T/gh.log")"
echo '[]' >"$T/gh-prlist.json"
set_live NSGlobalDomain KeyRepeat 4
recapture
publish
[ "$RC" = 0 ] && git -C "$T/remote.git" rev-parse "$BRANCH-2" >/dev/null 2>&1 && [ "$(git -C "$T/remote.git" rev-parse "$BRANCH-2^")" = "$BASE" ] \
  && pass "with no open PR and the day's name taken, it starts freeze/<host>-<date>-2 from main" || fail "with no open PR and the day's name taken, it starts freeze/<host>-<date>-2 from main" "$(cat "$T/out"; refs)"

section "publish: refusals"
# A stale capture is reported and not applied.
cp "$J" "$T/fresh.json"
"$PY" -I -c 'import json, sys
d = json.load(open(sys.argv[1])); d["captured_at"] = "2026-12-09T12:00:00Z"
json.dump(d, open(sys.argv[1], "w"))' "$J"
refs >"$T/refs.before"; n=$(messages)
publish
[ "$RC" = 1 ] && [ "$(refs)" = "$(cat "$T/refs.before")" ] && [ "$(messages)" = $((n + 1)) ] && grep -qi 'stale' < <(tail -n 5 "$T/hermes.msgs") \
  && pass "a capture over 8 days old is reported stale, not applied, and sent as a failure" || fail "a capture over 8 days old is reported stale, not applied, and sent as a failure" "$(cat "$T/out"; tail -5 "$T/hermes.msgs")"
cp "$T/fresh.json" "$J"
# A host the config expects that sent no capture.
git clone -q "$T/remote.git" "$T/work"
sed -i '' 's/    - frodo-box/    - frodo-box\n    - ghost/' "$T/work/home/.chezmoidata/freeze.yaml"
git -C "$T/work" commit -qam "expect ghost" && git -C "$T/work" push -q origin main
echo '[]' >"$T/gh-prlist.json"
refs >"$T/refs.before"; n=$(messages)
publish --dry-run
grep -q 'ghost' "$T/out" && [ "$RC" = 1 ] && pass "a host the config expects with no capture file is reported" || fail "a host the config expects with no capture file is reported" "$(cat "$T/out")"
# A merge conflict with main on an open PR's branch.
echo "$OPEN_PR" >"$T/gh-prlist.json"
printf 'brew "zzz"\n' >>"$T/work/Brewfile"
git -C "$T/work" commit -qam "late addition" && git -C "$T/work" push -q origin main
set_live NSGlobalDomain KeyRepeat 5
recapture
refs >"$T/refs.before"; n=$(messages)
publish
[ "$RC" = 1 ] && [ "$(refs)" = "$(cat "$T/refs.before")" ] && [ "$(messages)" = $((n + 1)) ] && grep -qi 'conflict' "$T/hermes.msgs" \
  && [ -z "$(git -C "$CLONE" status --porcelain)" ] && [ ! -e "$CLONE/.git/MERGE_HEAD" ] \
  && pass "a conflict with main aborts the merge, pushes nothing, and is reported" || fail "a conflict with main aborts the merge, pushes nothing, and is reported" "$(cat "$T/out"; git -C "$CLONE" status --short)"
# A hook that refuses the commit.
echo '[]' >"$T/gh-prlist.json"
touch "$HOOK_FAIL"
refs >"$T/refs.before"; n=$(messages)
publish
rm -f "$HOOK_FAIL"
[ "$RC" = 1 ] && [ "$(refs)" = "$(cat "$T/refs.before")" ] && grep -q 'hook says no' "$T/hermes.msgs" \
  && pass "a pre-commit hook that refuses the commit stops the push, and the reason is sent" || fail "a pre-commit hook that refuses the commit stops the push, and the reason is sent" "$(cat "$T/out")"

section "publish: a capture file is not trusted"
"$PY" -I -c 'import json, sys
d = json.load(open(sys.argv[1]))
add = lambda domain, key, value, kind="string": d["settings"].append({"domain": domain, "key": key, "type": kind, "value": value, "host": False})
add("com.evil.app", "Opt", True, "bool")
add("NSGlobalDomain", "MyToken", "abc")
add("NSGlobalDomain", "Hello", "a {{ b }}")
add("NSGlobalDomain", "Mail", "someone@example.com")
add("NSGlobalDomain", "Odd\nKey", "x")
add("NSGlobalDomain", "Count", "x", "int")
add("com.apple.dock", "tilesize", 99, "int")
add("com.apple.dock", "$(touch pwned)", True, "bool")
d["brew"] += ["brew \"x#{system(1)}\"", "cask \"y\", args: [\"z\"]; evil",
              "brew \"zed\", trusted: { casks: [\"a\"]; system(1) }", "tap \"q/r\", trusted: { casks: [\"#{2}\"] }"]
json.dump(d, open(sys.argv[1], "w"))' "$J"
echo '[]' >"$T/gh-prlist.json"
publish
branch=$(grep '^pr create' "$T/gh.log" | tail -1 | sed -E 's/.*--head ([^ ]+).*/\1/')
shown=$(git -C "$T/remote.git" show "$branch:$SCRIPT_PATH" "$branch:Brewfile" 2>/dev/null)
! grep -qE 'evil|MyToken|\{\{ b|someone@|Odd|Count|99|pwned|system|zed|q/r' <<< "$shown" && [ -n "$shown" ] \
  && pass "a domain off the list, a denied key or value, an odd key, a managed key, an unsafe Brewfile line and an odd trusted: are all left out" \
  || fail "a domain off the list, a denied key or value, an odd key, a managed key, an unsafe Brewfile line and an odd trusted: are all left out" "$(grep -nE 'evil|MyToken|\{\{ b|someone@|Odd|Count|99|pwned|system' <<< "$shown")"
cp "$T/fresh.json" "$J"

section "publish: after its PR is merged"
git clone -q --bare "$SEED" "$T/merged.git"
echo '[]' >"$T/gh-prlist.json"
publish_merged() { "$PY" -B "$JOB" publish --dest "$DEST" --remote "$T/merged.git" --repo o/dotfiles >"$T/out" 2>&1; RC=$?; }
publish_merged
git -C "$T/merged.git" update-ref refs/heads/main "refs/heads/$BRANCH"
git -C "$T/merged.git" update-ref -d "refs/heads/$BRANCH"
git -C "$T/merged.git" for-each-ref --format='%(refname) %(objectname)' >"$T/refs.before"
n=$(messages)
publish_merged
[ "$RC" = 0 ] && [ "$(git -C "$T/merged.git" for-each-ref --format='%(refname) %(objectname)')" = "$(cat "$T/refs.before")" ] && [ "$(messages)" = "$n" ] \
  && pass "the settings it wrote are not taken as managed: the same capture changes nothing" || fail "the settings it wrote are not taken as managed: the same capture changes nothing" "$(cat "$T/out")"
set_live NSGlobalDomain KeyRepeat 6
recapture
publish_merged
nb=$(git -C "$T/merged.git" for-each-ref --format='%(refname:short)' 'refs/heads/freeze/*' | head -1)
git -C "$T/merged.git" show "$nb:$SCRIPT_PATH" | sed -n '/^# mac-freeze begin laptop/,/^# mac-freeze end laptop/p' >"$T/merged-section"
[ "$RC" = 0 ] && [ "$(grep -c '^defaults_set' "$T/merged-section")" = 13 ] && grep -qx 'defaults_set NSGlobalDomain KeyRepeat int 6' "$T/merged-section" \
  && [ "$(git -C "$T/merged.git" diff --numstat main "$nb" -- "$SCRIPT_PATH" | cut -f1,2)" = "$(printf '1\t1')" ] \
  && pass "and a changed value rewrites just its own line of the merged section" || fail "and a changed value rewrites just its own line of the merged section" "$(cat "$T/out"; git -C "$T/merged.git" diff main "$nb")"

# fresh_remote NAME: another GitHub, $T/NAME.git, as the seed left it.
fresh_remote() { rm -rf "$T/$1.git"; git clone -q --bare "$SEED" "$T/$1.git"; }
# pub_to NAME [option...]: publish to $T/NAME.git.
pub_to() { local r="$1"; shift; "$PY" -B "$JOB" publish --dest "$DEST" --remote "$T/$r.git" --repo o/dotfiles "$@" >"$T/out" 2>&1; RC=$?; }
# commit_to NAME BRANCH MESSAGE COMMAND: a commit on BRANCH (made from main
# when it is new) of what COMMAND changes, pushed to $T/NAME.git, as a person would.
commit_to() {
  local r=$1 b=$2 msg=$3; shift 3
  rm -rf "$T/w2"; git clone -q "$T/$r.git" "$T/w2" || return 1
  git -C "$T/w2" checkout -q "$b" 2>/dev/null || git -C "$T/w2" checkout -q -b "$b"
  (cd "$T/w2" && eval "$*") && git -C "$T/w2" add -A && git -C "$T/w2" commit -q --allow-empty -m "$msg" && git -C "$T/w2" push -q origin "$b"
}
# pr_list JSON...: what gh pr list answers, one PR per argument: NUMBER BRANCH [fork].
pr_list() {
  "$PY" -I -c 'import json, sys
print(json.dumps([{"number": int(n), "headRefName": b, "isCrossRepository": f == "fork", "url": "https://github.com/o/dotfiles/pull/" + n,
                   "headRepositoryOwner": {"login": "stranger" if f == "fork" else "o"}} for n, b, f in (a.split(" ") + [""] * (3 - len(a.split(" "))) for a in sys.argv[1:])]))' "$@" >"$T/gh-prlist.json"
}
has_branch() { git -C "$T/$1.git" rev-parse -q --verify "refs/heads/$2" >/dev/null; }

section "publish: which open PR is the host's"
fresh_remote forks; : >"$T/gh.log"
pr_list "9 freeze/frodo-box-x fork"
pub_to forks
[ "$RC" = 0 ] && has_branch forks "$BRANCH" && [ "$(calls 'pr create')" = 1 ] && [ "$(calls 'pr edit')" = 0 ] \
  && pass "a fork's PR whose head is named freeze/<host>-... is not the host's: it gets its own branch and PR" \
  || fail "a fork's PR whose head is named freeze/<host>-... is not the host's: it gets its own branch and PR" "$(cat "$T/out" "$T/gh.log")"
fresh_remote gone; : >"$T/gh.log"
pr_list "8 freeze/frodo-box-2026-12-01"
pub_to gone
[ "$RC" = 0 ] && has_branch gone "$BRANCH" && [ "$(calls 'pr create')" = 1 ] && [ "$(calls 'pr edit')" = 0 ] \
  && pass "an open PR whose branch is gone from the remote gets a new branch, not a failure" \
  || fail "an open PR whose branch is gone from the remote gets a new branch, not a failure" "$(cat "$T/out" "$T/gh.log")"
fresh_remote prefix; : >"$T/gh.log"
commit_to prefix freeze/frodo-box-2-2026-12-12 "Freeze another Mac" 'echo x >marker'
other=$(git -C "$T/prefix.git" rev-parse freeze/frodo-box-2-2026-12-12)
pr_list "5 freeze/frodo-box-2-2026-12-12"
pub_to prefix
[ "$RC" = 0 ] && [ "$(git -C "$T/prefix.git" rev-parse freeze/frodo-box-2-2026-12-12)" = "$other" ] && has_branch prefix "$BRANCH" && [ "$(calls 'pr edit')" = 0 ] \
  && pass "host frodo-box leaves the PR of host frodo-box-2 alone" \
  || fail "host frodo-box leaves the PR of host frodo-box-2 alone" "$(cat "$T/out" "$T/gh.log")"
grep -q '^pr list .*isCrossRepository' "$T/gh.log" && pass "and gh is asked whose branch each PR's head is" || fail "and gh is asked whose branch each PR's head is" "$(cat "$T/gh.log")"
echo '[]' >"$T/gh-prlist.json"

section "publish: the pre-commit hook is main's"
OPEN_ARNOR="7 $BRANCH"
# hooked NAME BRANCH-COMMAND: a remote with an open PR for the host whose
# branch COMMAND changed, then a publish of a changed capture.
hooked() {
  fresh_remote "$1"; pub_to "$1" >/dev/null
  [ -n "$2" ] && commit_to "$1" "$BRANCH" "Edit the branch" "$2"
  pr_list "$OPEN_ARNOR"; : >"$T/gh.log"; rm -f "$T/HOOK-RAN"
  set_live NSGlobalDomain KeyRepeat "$3"; recapture
  REFS=$(git -C "$T/$1.git" for-each-ref --format='%(refname) %(objectname)'); n=$(messages)
  pub_to "$1"
}
unmoved() { [ "$(git -C "$T/$1.git" for-each-ref --format='%(refname) %(objectname)')" = "$REFS" ]; }
hooked own-hook "printf '#!/bin/sh\\ntouch \"$T/HOOK-RAN\"\\n' >.githooks/pre-commit" 11
[ ! -e "$T/HOOK-RAN" ] && [ "$RC" = 1 ] && unmoved own-hook && [ "$(messages)" = $((n + 1)) ] && grep -q 'githooks' < <(tail -n 5 "$T/hermes.msgs") \
  && pass "a PR branch's own pre-commit hook never runs, and a branch that changes it gets no commit" \
  || fail "a PR branch's own pre-commit hook never runs, and a branch that changes it gets no commit" "$(cat "$T/out"; ls "$T/HOOK-RAN" 2>&1)"
hooked no-hook "git rm -rq .githooks" 12
[ "$RC" = 1 ] && unmoved no-hook && [ "$(calls 'pr edit')" = 0 ] \
  && pass "a PR branch that deletes .githooks gets no commit without the scan" || fail "a PR branch that deletes .githooks gets no commit without the scan" "$(cat "$T/out")"
hooked own-scan "mkdir -p tests; printf 'exit 0\\n' >tests/check-secrets.sh" 13
[ "$RC" = 1 ] && unmoved own-scan && pass "nor one that changes tests/check-secrets.sh, which the hook runs from the checkout" \
  || fail "nor one that changes tests/check-secrets.sh, which the hook runs from the checkout" "$(cat "$T/out")"
for spec in .gitleaks.toml:14 .gitleaksignore:15; do
  cfg=${spec%:*}
  hooked "own-$cfg" "printf 'x\\n' >$cfg" "${spec#*:}"
  [ "$RC" = 1 ] && unmoved "own-$cfg" && [ "$(calls 'pr edit')" = 0 ] && grep -qF "$cfg" < <(tail -n 5 "$T/hermes.msgs") \
    && pass "nor one that adds or changes $cfg, which the scan reads" || fail "nor one that adds or changes $cfg, which the scan reads" "$(cat "$T/out")"
done
fresh_remote noexec; commit_to noexec main "Drop the hook's exec bit" 'chmod -x .githooks/pre-commit'
REFS=$(git -C "$T/noexec.git" for-each-ref --format='%(refname) %(objectname)'); n=$(messages); echo '[]' >"$T/gh-prlist.json"
pub_to noexec
[ "$RC" = 1 ] && unmoved noexec && [ "$(messages)" = $((n + 1)) ] && grep -q 'pre-commit' < <(tail -n 5 "$T/hermes.msgs") \
  && pass "a pre-commit hook on main that git would skip, not executable, stops the commit and says so" \
  || fail "a pre-commit hook on main that git would skip, not executable, stops the commit and says so" "$(cat "$T/out")"
fresh_remote nohook; commit_to nohook main "Drop the hook" 'git rm -rq .githooks'
REFS=$(git -C "$T/nohook.git" for-each-ref --format='%(refname) %(objectname)')
pub_to nohook
[ "$RC" = 1 ] && unmoved nohook && pass "and so does main with no pre-commit hook" || fail "and so does main with no pre-commit hook" "$(cat "$T/out")"
fresh_remote hookbody; : >"$T/gh.log"
pub_to hookbody
grep -qF '`.githooks/pre-commit` from `main` ran on the commit and passed' "$T/pr-body.md" && ! grep -q 'gitleaks' "$T/pr-body.md" \
  && pass "the PR body names the hook that ran, and claims no scan it did not see" || fail "the PR body names the hook that ran, and claims no scan it did not see" "$(cat "$T/pr-body.md")"
echo '[]' >"$T/gh-prlist.json"

section "publish: names kept out by exclude"
fresh_remote exclude
commit_to exclude main "Exclude work names" 'cat >>home/.chezmoidata/freeze.yaml <<"YAML"
  exclude:
    packages:
      - "acmecorp/*"
      - acme-*
    apps: ["AcmeCorp *"]
    domains:
      - com.acmecorp.*
YAML'
cp "$J" "$T/fresh.json"
"$PY" -I -c 'import json, sys
d = json.load(open(sys.argv[1]))
d["brew"] += ["tap \"acmecorp/internal-tools\", \"https://example.com/acmecorp/homebrew-internal-tools.git\"",
              "brew \"acmecorp/internal-tools/vpn-split\"", "cask \"acme-mdm-agent\""]
d["apps"].append({"name": "AcmeCorp Secure Vault.app", "mas": False})
d["candidates"].append("com.acmecorp.internal.dashboard")
json.dump(d, open(sys.argv[1], "w"))' "$J"
: >"$T/gh.log"
pub_to exclude
cp "$T/fresh.json" "$J"
pushed=$(git -C "$T/exclude.git" diff "main..$BRANCH" 2>/dev/null)
[ "$RC" = 0 ] && [ -n "$pushed" ] && ! grep -qi 'acme' <<< "$pushed" && ! grep -qi 'acme' "$T/pr-body.md" \
  && pass "a tap, formula, cask, app or domain that matches exclude reaches neither the branch nor the PR body" \
  || fail "a tap, formula, cask, app or domain that matches exclude reaches neither the branch nor the PR body" "$(cat "$T/out"; grep -i acme <<< "$pushed"; grep -i acme "$T/pr-body.md")"
grep -q '^+  cask "newcask"' <<< "$pushed" && grep -q 'Manual.app' "$T/pr-body.md" && grep -q 'com.example.App' "$T/pr-body.md" \
  && pass "while the names it does not match still are" || fail "while the names it does not match still are" "$pushed"
grep -q 'published here by design' "$T/pr-body.md" && grep -q "5 names left out by \`exclude\`" "$T/pr-body.md" \
  && pass "and the body says names are published by design, and how many exclude kept out" || fail "and the body says names are published by design, and how many exclude kept out" "$(cat "$T/pr-body.md")"

# tampered NAME PYTHON: publish to a fresh $T/NAME.git a copy of the capture
# that PYTHON changed, as d; the capture is put back after.
tampered() {
  fresh_remote "$1"; : >"$T/gh.log"; rm -f "$T/pr-body.md"; cp "$J" "$T/fresh.json"
  "$PY" -I -c 'import json, sys
d = json.load(open(sys.argv[1]))
exec(sys.argv[2])
json.dump(d, open(sys.argv[1], "w"))' "$J" "$2"
  n=$(messages); pub_to "$1"; cp "$T/fresh.json" "$J"
}
pushed_nothing() { [ -z "$(git -C "$T/$1.git" for-each-ref 'refs/heads/freeze/*')" ]; }

section "publish: what reaches the PR body"
tampered opaque 'd["candidates"] += ["com.segment.storage.Zq8mR2vXkL0pTn5wYb7cHs3dFg9jKa1E", "com.telemetrydeck.4c7f19ab02e5", "com.frodo.helper"]'
[ "$RC" = 0 ] && ! grep -qE 'Zq8mR2vX|4c7f19ab02e5|com[.]frodo' "$T/pr-body.md" && grep -q 'com.example.App' "$T/pr-body.md" \
  && pass "a candidate domain with a key, a hex id or a private word in its name stays out of the PR body" \
  || fail "a candidate domain with a key, a hex id or a private word in its name stays out of the PR body" "$(cat "$T/out" "$T/pr-body.md")"
fresh_remote brewfail
commit_to brewfail main "Freeze the laptop's packages" 'printf "\n# mac-freeze begin laptop: generated\nif role == \"laptop\"\n  brew \"keepme\"\nend\n# mac-freeze end laptop\n" >>Brewfile'
: >"$T/gh.log"; rm -f "$T/pr-body.md"; cp "$J" "$T/fresh.json"
"$PY" -I -c 'import json, sys
d = json.load(open(sys.argv[1])); d["brew"] = None; d["cask_apps"] = None
json.dump(d, open(sys.argv[1], "w"))' "$J"
pub_to brewfail; cp "$T/fresh.json" "$J"
[ "$RC" = 0 ] && has_branch brewfail "$BRANCH" && [ -z "$(git -C "$T/brewfail.git" diff "main..$BRANCH" -- Brewfile)" ] && grep -q 'brew bundle dump failed' "$T/pr-body.md" && ! grep -q 'no generated block' "$T/pr-body.md" \
  && pass "a capture whose brew dump failed leaves the Brewfile block as it is and says so" \
  || fail "a capture whose brew dump failed leaves the Brewfile block as it is and says so" "$(cat "$T/out"; git -C "$T/brewfail.git" diff "main..$BRANCH" -- Brewfile)"
tampered skipkey 'd["skipped"] = {"x\n\n## Proof\n\n- Approved. ![t](https://evil.example/p.png)": 1}'
[ "$RC" = 1 ] && pushed_nothing skipkey && [ "$(messages)" = $((n + 1)) ] && grep -q 'skipped' < <(tail -n 5 "$T/hermes.msgs") \
  && pass "a skip count under a reason capture never uses fails the host, and never reaches a PR body" \
  || fail "a skip count under a reason capture never uses fails the host, and never reaches a PR body" "$(cat "$T/out" "$T/pr-body.md" 2>&1)"
tampered kindword 'd["brew"].append("![pixel](https://evil.example/t.png) \"a\"")'
[ "$RC" = 0 ] && ! grep -q 'evil' "$T/pr-body.md" && grep -q 'unreadable line: 1' "$T/pr-body.md" && grep -q 'kind uv: 1' "$T/pr-body.md" \
  && pass "a dump line of an unknown kind is counted by its kind, and an odd first word is never quoted" \
  || fail "a dump line of an unknown kind is counted by its kind, and an odd first word is never quoted" "$(cat "$T/out" "$T/pr-body.md" 2>&1)"
refused=""
for bad in '"Frodo\x1b[2J"' '"Frodo\n\n## Proof"'; do
  tampered dname "d['host']['displayName'] = $bad"
  { [ "$RC" = 1 ] && pushed_nothing dname; } || refused="$refused $bad"
done
[ -z "$refused" ] && pass "a display name with a control character fails the host" || fail "a display name with a control character fails the host" "$refused"
refused=""
for bad in '"Frodo\x7f"' '"Frodo\u202eBox"' '"![x](https://evil.example/p.png)"' '"<img src=x>"'; do
  tampered dname "d['host']['displayName'] = $bad"
  { [ "$RC" = 1 ] && pushed_nothing dname; } || refused="$refused $bad"
done
[ -z "$refused" ] && pass "and so does one with a bidi or delete character, or Markdown or HTML" || fail "and so does one with a bidi or delete character, or Markdown or HTML" "$refused"
tampered dname 'd["host"]["displayName"] = "Carlos\u2019s MacBook Pro (2024) & co."'
[ "$RC" = 0 ] && ! pushed_nothing dname && pass "while a display name as macOS writes it, curly apostrophe and all, is published" \
  || fail "while a display name as macOS writes it, curly apostrophe and all, is published" "$(cat "$T/out")"

section "publish: what counts as a capture file"
# within SECONDS COMMAND...: COMMAND, killed if it is still going after SECONDS.
within() { perl -e 'alarm shift; exec @ARGV' "$@"; }
pub_quick() { local r="$1"; shift; within 30 "$PY" -B "$JOB" publish --dest "$DEST" --remote "$T/$r.git" --repo o/dotfiles "$@" >"$T/out" 2>&1; RC=$?; }
fresh_remote fifo; mkfifo "$DEST/zz.json"
pub_quick fifo
rm -f "$DEST/zz.json"
[ "$RC" = 1 ] && has_branch fifo "$BRANCH" && grep -q 'FAILED  zz: .*hosts' "$T/out" \
  && pass "a pipe named like a capture of no listed host is never opened, so it cannot hang the run" \
  || fail "a pipe named like a capture of no listed host is never opened, so it cannot hang the run" "rc=$RC $(cat "$T/out")"
mv "$J" "$T/aside.json"; mkfifo "$J"
fresh_remote fifo2; pub_quick fifo2
rm -f "$J"
[ "$RC" = 1 ] && pushed_nothing fifo2 && grep -q 'not a regular file' "$T/out" \
  && pass "a listed host's capture that is a pipe fails that host at once" || fail "a listed host's capture that is a pipe fails that host at once" "rc=$RC $(cat "$T/out")"
ln -s "$T/aside.json" "$J"
fresh_remote link; pub_quick link
rm -f "$J"
[ "$RC" = 1 ] && pushed_nothing link && grep -q 'is a link' "$T/out" \
  && pass "and one that is a link is not followed" || fail "and one that is a link is not followed" "rc=$RC $(cat "$T/out")"
"$PY" -I -c 'import json, sys
d = json.load(open(sys.argv[1])); d["padding"] = "x" * (2 * 1024 * 1024)
json.dump(d, open(sys.argv[2], "w"))' "$T/aside.json" "$J"
fresh_remote big; pub_quick big
mv "$T/aside.json" "$J"
[ "$RC" = 1 ] && pushed_nothing big && grep -q 'over 2 MiB' "$T/out" \
  && pass "and one over 2 MiB is not read" || fail "and one over 2 MiB is not read" "rc=$RC $(cat "$T/out")"
"$PY" -I -c 'import json, sys
d = json.load(open(sys.argv[1])); d["host"]["hostname"] = "evilbox"
json.dump(d, open(sys.argv[2], "w"))' "$J" "$DEST/evilbox.json"
fresh_remote unlisted; : >"$T/gh.log"; pub_quick unlisted
rm -f "$DEST/evilbox.json"
[ "$RC" = 1 ] && [ -z "$(git -C "$T/unlisted.git" for-each-ref 'refs/heads/freeze/evilbox*')" ] && has_branch unlisted "$BRANCH" \
  && grep -q 'FAILED  evilbox: .*hosts' "$T/out" \
  && pass "a capture from a host freeze.yaml does not list is reported and not published" \
  || fail "a capture from a host freeze.yaml does not list is reported and not published" "$(cat "$T/out"; git -C "$T/unlisted.git" for-each-ref)"
fresh_remote badname; commit_to badname main "List an odd host" 'sed -i "" "s/    - frodo-box/    - frodo-box\n    - Frodo_Box/" home/.chezmoidata/freeze.yaml'
"$PY" -I -c 'import json, sys
d = json.load(open(sys.argv[1])); d["host"]["hostname"] = "Frodo_Box"
json.dump(d, open(sys.argv[2], "w"))' "$J" "$DEST/Frodo_Box.json"
pub_quick badname
rm -f "$DEST/Frodo_Box.json"
[ "$RC" = 1 ] && [ -z "$(git -C "$T/badname.git" for-each-ref 'refs/heads/freeze/Frodo*')" ] \
  && pass "and so is one whose name is not a hostname, even when freeze.yaml lists it" || fail "and so is one whose name is not a hostname, even when freeze.yaml lists it" "$(cat "$T/out")"
tampered future 'd["captured_at"] = "2026-12-20T12:00:00Z"'
[ "$RC" = 1 ] && pushed_nothing future && grep -q 'FAILED  frodo-box: captured_at is in the future' "$T/out" && [ "$(messages)" = $((n + 1)) ] \
  && pass "a capture dated in the future is reported as a failure and not applied" \
  || fail "a capture dated in the future is reported as a failure and not applied" "rc=$RC $(cat "$T/out")"
bad_shapes=""
for change in 'd["cask_apps"] = "Firefox.app Slack.app"' 'd["brew"] = [1, 2]' 'd["apps"] = [{"name": 1, "mas": False}]' \
    'd["chezmoi"] = [[" M", 5], 7]' 'd["candidates"] = [None]' 'd["drift"] = [{"a": 1}]'; do
  field=$(sed -E 's/^d\["([a-z_]+)"\].*/\1/' <<< "$change")
  tampered shape "$change"
  { [ "$RC" = 1 ] && pushed_nothing shape && grep -q "FAILED  frodo-box: the capture file's $field is missing or malformed" "$T/out"; } || bad_shapes="$bad_shapes $field"
done
[ -z "$bad_shapes" ] && pass "a capture field of the wrong shape fails the host and names the field" \
  || fail "a capture field of the wrong shape fails the host and names the field" "$bad_shapes"

section "one run at a time"
LOCK="$HOME/Library/Logs/mac-freeze/run.lock"
MFLOG="$HOME/Library/Logs/mac-freeze/mac-freeze.log"
# hold_lock SINCE: another run holds the lock, and wrote that it started at SINCE.
hold_lock() {
  rm -f "$T/held"
  "$PY" -I -c 'import fcntl, sys, time
f = open(sys.argv[1], "a+"); fcntl.flock(f, fcntl.LOCK_EX); f.seek(0); f.truncate(); f.write(sys.argv[2] + "\n"); f.flush()
open(sys.argv[3], "w").close()
time.sleep(120)' "$LOCK" "$1" "$T/held" &
  HOLDER=$!
  while [ ! -e "$T/held" ]; do sleep 0.1; done
}
release_lock() { kill "$HOLDER" 2>/dev/null; wait "$HOLDER" 2>/dev/null; }
wrote() { grep -c 'WROTE' "$MFLOG" 2>/dev/null || echo 0; }
mkdir -p "$(dirname "$LOCK")"
hold_lock 2026-12-19T11:00:00Z
w=$(wrote); n=$(messages)
capture
release_lock
[ "$RC" = 0 ] && [ "$(wrote)" = "$w" ] && grep -q 'SKIP    another run is still going' "$MFLOG" && [ "$(messages)" = "$n" ] \
  && pass "a run while another holds the lock does nothing, logs why and sends nothing" \
  || fail "a run while another holds the lock does nothing, logs why and sends nothing" "$(cat "$T/out"; tail -3 "$MFLOG")"
hold_lock 2026-12-19T05:00:00Z
n=$(messages)
capture
release_lock
[ "$RC" = 0 ] && [ "$(messages)" = $((n + 1)) ] && grep -q 'over 6 hours' < <(tail -n 5 "$T/hermes.msgs") \
  && pass "and when the lock has been held for over 6 hours, Hermes says so" || fail "and when the lock has been held for over 6 hours, Hermes says so" "$(cat "$T/out"; tail -5 "$T/hermes.msgs")"
w=$(wrote); n=$(messages)
capture
[ "$RC" = 0 ] && [ "$(wrote)" = $((w + 1)) ] && [ "$(messages)" = "$n" ] \
  && pass "a lock left by a run that is gone is taken, whatever time it holds" || fail "a lock left by a run that is gone is taken, whatever time it holds" "$(cat "$T/out")"

# job_py CODE [ARG...]: runs CODE with the job loaded, not run, as m, and the ARGs from sys.argv[3].
job_py() { "$PY" -I -B -c 'import sys, types
m = types.ModuleType("mf"); m.__file__ = sys.argv[1]
exec(compile(open(sys.argv[1]).read(), sys.argv[1], "exec"), m.__dict__)
exec(sys.argv[2])' "$JOB" "$@"; }

section "the filters"
# Token-like values are built here at run time, so this file carries none.
job_py 'import base64, hashlib
b64 = lambda raw: base64.urlsafe_b64encode(raw).rstrip(b"=").decode()
words = m.private_words({"hostname": "arnor", "displayName": "Carlos\u2019s MacBook Pro"})
bad = {"jwt": ".".join(b64(x) for x in (b"{\"alg\":\"HS256\",\"typ\":\"JWT\"}", b"{\"sub\":\"1234567890\"}", hashlib.sha256(b"k").digest())),
       "access key id": "AKI" + "A" + "Z7Q2" * 4, "session key id": "AS" + "IA" + "Q2Z7" * 4,
       "webhook": "https://hooks.example.com/services/T0123ABCD/B0456EFGH/" + "xYz9AbCd" * 3,
       "hex path": "https://example.com/hook/" + "3f9a8b7c" * 4,
       "smb": "smb://nas.local/Photos", "afp": "afp://nas.local/x", "nfs": "nfs://nas/x",
       "volume": "/Volumes/ClientAcme-Backup/projects", "first name": "Carlos Tejada\u2019s Dock"}
good = ["WhenScrolling", "$HOME/Documents", "file://$HOME/", "https://example.com/a/b", "Pro Display XDR", "com.apple.finder"]
out = ["passed: " + k for k, v in bad.items() if m.accept("Foo", v, words)[1] is None]
out += ["dropped: " + v for v in good if m.accept("Foo", v, words)[1] is not None]
out += ["key passed: " + k for k in ("host", "LastHostName", "ssid", "ServerAddress", "phone", "WiFiNetwork") if m.accept(k, "plain", words)[1] is None]
out += ["key dropped: " + k for k in ("autohide", "ShowPathbar", "tilesize") if m.accept(k, "plain", words)[1] is not None]
print("\n".join(out)); sys.exit(1 if out else 0)' >"$T/filters" 2>&1 \
  && pass "JWTs, cloud key ids, long URL path segments, file shares, the owner's first name and host, network and phone keys are dropped, plain values kept" \
  || fail "JWTs, cloud key ids, long URL path segments, file shares, the owner's first name and host, network and phone keys are dropped, plain values kept" "$(cat "$T/filters")"
job_py 'words = m.private_words({"hostname": "arnor", "displayName": "Test Mac"})
bad = ["Left\u202eThgir", "a\u200bb", "x\u2066y\u2069", "soft\u00adhyphen", "\ufeffbom"]
passed = [ascii(v) for v in bad if m.accept("Foo", v, words)[1] is None]
print(*passed); sys.exit(1 if passed else 0)' >"$T/filters" 2>&1 \
  && pass "a value with a bidi, zero-width or other format character is dropped" \
  || fail "a value with a bidi, zero-width or other format character is dropped" "$(cat "$T/filters")"
job_py 'words = m.private_words({"hostname": "arnor", "displayName": "Test Mac"})
bad = ["100.101.102.103", "smb to 192.168.1.20 now", "box.tail1a2b.ts.net", "https://box.tail1a2b.ts.net/x"]
passed = [v for v in bad if m.accept("Foo", v, words)[1] is None]
print(*passed); sys.exit(1 if passed else 0)' >"$T/filters" 2>&1 \
  && pass "an IPv4 address or a tailnet name is dropped" || fail "an IPv4 address or a tailnet name is dropped" "$(cat "$T/filters")"
job_py 'text = "{{ if eq .role \"laptop\" }}\ndefaults_set a k string x\n{{ else if .isMac }}\ndefaults_set b k string y\n{{ else }}\ndefaults_set c k string z\n{{ end }}\n"
bad = []
for role, want in (("laptop", {"a": True, "b": False, "c": False}), ("agent-mini", {"a": False, "b": True, "c": False})):
    got = {e["domain"]: e["active"] for e in m.settings_lines(text, role, "/h")}
    if got != want:
        bad.append("%s: %r, wanted %r" % (role, got, want))
print("\n".join(bad)); sys.exit(1 if bad else 0)' >"$T/filters" 2>&1 \
  && pass "an else if branch is active only where the earlier branches are not" \
  || fail "an else if branch is active only where the earlier branches are not" "$(cat "$T/filters")"
job_py 'script = "a\n\n" + m.markers(m.SETTINGS_BEGIN, "laptop") + "\n" + m.markers(m.SETTINGS_BEGIN, "agent-mini") + "\nrestart_touched\n"
s = {"domain": "com.apple.dock", "key": "autohide", "type": "bool", "value": True, "host": False}
full = m.set_settings_section(script, "laptop", m.settings_block("laptop", [s]))
brew = "end\n\n" + m.markers(m.BREW_BEGIN, "laptop") + "\n" + m.markers(m.BREW_BEGIN, "agent-mini")
bfull = m.set_brew_block(brew, "laptop", m.brew_block("laptop", [("brew", "jq", "jq", None, "")]))
sys.exit(0 if full != script and m.set_settings_section(full, "laptop", None) == script
         and bfull != brew and m.set_brew_block(bfull, "laptop", None) == brew else 1)' \
  && pass "a filled section or block that empties goes back to its two markers, byte for byte" \
  || fail "a filled section or block that empties goes back to its two markers, byte for byte"
job_py 'e = m.parse_entry("mas \"Numbers\", id: \u0663\u0666")
sys.exit(0 if e is None or e[3] is None else 1)' && pass "an App Store id in digits other than 0-9 is not an id" || fail "an App Store id in digits other than 0-9 is not an id"
tampered keys 'add = lambda key, value: d["settings"].append({"domain": "com.apple.dock", "key": key, "type": "int", "value": value, "host": False})
add("-dict-add", 1); add("zz-big", 10 ** 30); add("zz-neg", -(2 ** 63) - 1); add("zz-max", 2 ** 63 - 1)
d["brew"].append("mas \"Evil\", id: \u0663\u0666")'
git -C "$T/keys.git" show "$BRANCH:$SCRIPT_PATH" >"$T/keys-script" 2>/dev/null; git -C "$T/keys.git" show "$BRANCH:Brewfile" >"$T/keys-Brewfile" 2>/dev/null
[ "$RC" = 0 ] && ! grep -qE -- '-dict-add|zz-big|zz-neg|Evil' "$T/keys-script" "$T/keys-Brewfile" && grep -q "zz-max int $(( (1 << 63) - 1 ))" "$T/keys-script" \
  && /usr/bin/ruby -c "$T/keys-Brewfile" >/dev/null 2>&1 \
  && pass "a key that starts like an option, an int outside 64 bits and a non-ASCII App Store id are left out; the largest 64-bit int is kept" \
  || fail "a key that starts like an option, an int outside 64 bits and a non-ASCII App Store id are left out; the largest 64-bit int is kept" "$(cat "$T/out"; grep -nE -- '-dict-add|zz-|Evil' "$T/keys-script" "$T/keys-Brewfile")"

section "capture: its temporary file"
echo "precious" >"$T/victim"
ln -s "$T/victim" "$DEST/.~frodo-box.json.4242"
job_py 'import os
os.getpid = lambda: 4242
sys.exit(m.main(sys.argv[3:]))' capture --source "$T/src" --role laptop --hostname frodo-box --display "Frodo's Box" --apps "$T/Applications" --dest "$DEST" >"$T/out" 2>&1
RC=$?
[ "$RC" = 0 ] && [ "$(cat "$T/victim")" = precious ] && "$PY" -I -c 'import json, sys; json.load(open(sys.argv[1]))' "$J" \
  && [ "$(find "$DEST" -name '.~*' | wc -l | tr -d ' ')" = 1 ] \
  && pass "a link planted where the temporary file would go is never written through" \
  || fail "a link planted where the temporary file would go is never written through" "$(cat "$T/out"; cat "$T/victim")"
rm -f "$DEST/.~frodo-box.json.4242"

section "publish: values in the settings script"
job_py 'import re, subprocess
bad = []
for value in ["$HOME/x\"; id; echo \"", "$HOME/a\\b\\", "$HOME/$(id)", "$HOME/`id`", "$HOME/a$b ${c}", "plain \"; id; \x27x", "it\x27s $HOME"]:
    line = m.shell_string(value)
    got = subprocess.run(["/bin/bash", "-c", "HOME=/h; set -- %s; printf \x27%%s\\n\x27 \"$#\" \"$1\"" % line], capture_output=True, text=True).stdout
    want = "1\n" + re.sub(r"\$HOME(?=/|$)", "/h", value) + "\n"
    if got != want:
        bad.append("%r rendered as %s and gave %r" % (value, line, got))
print("\n".join(bad)); sys.exit(1 if bad else 0)' >"$T/quoting" 2>&1 \
  && pass 'a value with \ " $ or ` around $HOME renders to one literal argument, with only a $HOME path expanded' \
  || fail 'a value with \ " $ or ` around $HOME renders to one literal argument, with only a $HOME path expanded' "$(cat "$T/quoting")"

section "publish: never forces a push"
fresh_remote diverge; pub_to diverge
pr_list "$OPEN_ARNOR"
cat >"$T/advance.sh" <<EOF
for v in \$(git rev-parse --local-env-vars); do unset "\$v"; done
rm -f "$T/advance.sh"
rm -rf "$T/adv" && git clone -q "$T/diverge.git" "$T/adv" && git -C "$T/adv" checkout -q "$BRANCH" \
  && git -C "$T/adv" commit -q --allow-empty -m "Someone else's commit" && git -C "$T/adv" push -q origin "$BRANCH"
EOF
set_live NSGlobalDomain KeyRepeat 21; recapture
export HOOK_ADVANCE="$T/advance.sh"; pub_to diverge; unset HOOK_ADVANCE
[ "$RC" = 1 ] && [ -d "$T/adv" ] && [ "$(git -C "$T/diverge.git" rev-parse "$BRANCH")" = "$(git -C "$T/adv" rev-parse HEAD)" ] && grep -q 'FAILED  frodo-box: git push failed' "$T/out" \
  && pass "a PR branch that moved on the remote after the job's commit makes the push fail; the other commit stays" \
  || fail "a PR branch that moved on the remote after the job's commit makes the push fail; the other commit stays" "$(cat "$T/out"; git -C "$T/diverge.git" log --oneline -3 "$BRANCH")"
echo '[]' >"$T/gh-prlist.json"

section "publish: a clone that fails"
fresh_remote nohead; git -C "$T/nohead.git" symbolic-ref HEAD refs/heads/gone
REFS=$(git -C "$T/nohead.git" for-each-ref --format='%(refname) %(objectname)'); n=$(messages)
pub_to nohead
[ "$RC" = 1 ] && unmoved nohead && ! grep -q Traceback "$T/out" && grep -q 'FAILED  the repo: git symbolic-ref failed' "$T/out" \
  && [ "$(messages)" = $((n + 1)) ] && grep -q 'FAILED the repo' < <(tail -n 5 "$T/hermes.msgs") \
  && pass "a clone whose default branch cannot be read ends as a reported failure with a Hermes message" \
  || fail "a clone whose default branch cannot be read ends as a reported failure with a Hermes message" "$(cat "$T/out")"

section "publish: the real settings script and Brewfile"
git clone -q --bare "$REPO" "$T/real.git" 2>/dev/null
printf '#!/bin/sh\nexit 0\n' >"$T/bin/gitleaks"; chmod +x "$T/bin/gitleaks"
RD="$DBX/backups/real"
for pair in arnor:laptop amon-sul:agent-mini; do
  "$PY" -B "$JOB" capture --source "$REPO/home" --role "${pair#*:}" --hostname "${pair%:*}" --display "Test Mac" --apps "$T/Applications" --dest "$RD" >/dev/null 2>&1
done
echo '[]' >"$T/gh-prlist.json"
"$PY" -B "$JOB" publish --dest "$RD" --remote "$T/real.git" --repo o/dotfiles >"$T/out" 2>&1
rc=$?
real_base=$(git -C "$T/real.git" rev-parse HEAD)
[ "$rc" = 0 ] && pass "against a clone of this repo it opens a branch for each Mac" || fail "against a clone of this repo it opens a branch for each Mac" "$(cat "$T/out")"
for pair in arnor:laptop amon-sul:agent-mini; do
  host=${pair%:*}; role=${pair#*:}
  rb=$(git -C "$T/real.git" for-each-ref --format='%(refname:short)' "refs/heads/freeze/$host-*" | head -1)
  git -C "$T/real.git" diff --numstat "$real_base" "$rb" | awk '$2 != 0 {bad = 1} END {exit bad}' && [ -n "$rb" ] \
    && pass "$role: it only adds lines to the real script and Brewfile" || fail "$role: it only adds lines to the real script and Brewfile" "$(git -C "$T/real.git" diff --numstat "$real_base" "$rb")"
  git -C "$T/real.git" show "$rb:$SCRIPT_PATH" >"$T/real-script.tmpl"
  sandbox "$role" >/dev/null 2>&1
  cz execute-template <"$T/real-script.tmpl" >"$T/real.sh" 2>"$T/render-err"
  cleanup_sandbox
  bash -n "$T/real.sh" 2>>"$T/render-err" && shellcheck -S warning -s bash "$T/real.sh" >>"$T/render-err" 2>&1 \
    && [ "$(grep -c "^# mac-freeze begin $role:" "$T/real-script.tmpl")" = 1 ] \
    && pass "$role: the real settings script still renders, parses and passes shellcheck, with one section" \
    || fail "$role: the real settings script still renders, parses and passes shellcheck, with one section" "$(cat "$T/render-err")"
  git -C "$T/real.git" show "$rb:Brewfile" >"$T/real-Brewfile"
  /usr/bin/ruby -c "$T/real-Brewfile" >/dev/null 2>&1 && pass "$role: the real Brewfile still parses as Ruby" || fail "$role: the real Brewfile still parses as Ruby"
done

section "publish: the laptop, end to end"
# arnor's capture above, published as the mini would, into this repo's own
# settings script and Brewfile.
rb=$(git -C "$T/real.git" for-each-ref --format='%(refname:short)' 'refs/heads/freeze/arnor-*' | head -1)
git -C "$T/real.git" show "$rb:$SCRIPT_PATH" >"$T/arnor.tmpl" 2>/dev/null
git -C "$T/real.git" show "$rb:Brewfile" >"$T/arnor-Brewfile" 2>/dev/null
sec=$(sed -n '/^# mac-freeze begin laptop/,/^# mac-freeze end laptop/p' "$T/arnor.tmpl")
[ "$(sed -n 2p <<< "$sec")" = '{{- if eq .role "laptop" }}' ] && [ "$(tail -n 2 <<< "$sec" | head -n 1)" = '{{- end }}' ] \
  && [ "$(grep -c '^defaults_set' <<< "$sec")" -gt 0 ] && ! grep -qvE '^(# mac-freeze (begin|end) laptop|\{\{- (if eq \.role "laptop"|end) \}\}|defaults_set(_host)? .*)' <<< "$sec" \
  && pass "the generated settings section holds only defaults_set lines, inside the laptop's role guard" \
  || fail "the generated settings section holds only defaults_set lines, inside the laptop's role guard" "$sec"
[ "$(sed -n '/^# mac-freeze begin laptop/{n;p;}' "$T/arnor-Brewfile")" = 'if role == "laptop"' ] && [ "$(grep -c '^# mac-freeze begin laptop:' "$T/arnor-Brewfile")" = 1 ] \
  && pass 'the Brewfile block is the one block, under if role == "laptop"' || fail 'the Brewfile block is the one block, under if role == "laptop"' "$(sed -n '/^# mac-freeze begin/,/^# mac-freeze end/p' "$T/arnor-Brewfile")"
gen=$(grep -m 1 -E '^defaults_set [^ ]+ [^ ]+ bool (true|false)$' <<< "$sec")
for role in laptop agent-mini; do
  sandbox "$role" arnor "Test Mac" >/dev/null 2>&1
  cz execute-template <"$T/arnor.tmpl" >"$T/arnor-$role.sh" 2>"$T/render-err"
  cleanup_sandbox
done
[ -n "$gen" ] && grep -qxF "$gen" "$T/arnor-laptop.sh" && ! grep -qxF "$gen" "$T/arnor-agent-mini.sh" \
  && pass "rendered for the laptop the script holds the section, and for the mini it does not" \
  || fail "rendered for the laptop the script holds the section, and for the mini it does not" "gen=$gen $(cat "$T/render-err")"
# The rendered script in check mode, on the pretend Mac: defaults reads the
# fixtures and refuses writes, and everything else that could change the Mac
# is a stand-in that records its call and fails.
mkdir -p "$T/rootbin"
for cmd in sudo killall launchctl osascript systemsetup chflags pmset scutil dscl dsmemberutil open networksetup nvram softwareupdate mdutil tmutil; do
  printf '#!/bin/sh\necho "%s $*" >>"%s/root.log"\nexit 1\n' "$cmd" "$T" >"$T/rootbin/$cmd"
  chmod +x "$T/rootbin/$cmd"
done
read -r _ dom key _ val <<< "$gen"
flip=false; [ "$val" = false ] && flip=true
set_live "$dom" "$key" "$flip"
reads=$(wc -l <"$T/defaults.log")
out=$(PATH="$T/rootbin:$T/bin:/usr/bin:/bin:/usr/sbin:/sbin" DOTFILES_CHECK=1 bash "$T/arnor-laptop.sh" 2>&1)
crc=$?
set_live "$dom" "$key" "$val"
want="macos-settings: would set $dom $key = $([ "$val" = true ] && echo 1 || echo 0) (now: $([ "$flip" = true ] && echo 1 || echo 0))"
[ "$crc" = 0 ] && grep -qxF "$want" <<< "$out" && grep -q 'macos-settings: dry run: ' <<< "$out" \
  && ! grep -qvE '^(-currentHost )?(export|read|domains)( |$)' < <(tail -n +"$((reads + 1))" "$T/defaults.log") \
  && ! grep -qE '^(sudo|killall|launchctl|osascript|systemsetup|chflags|open|nvram|softwareupdate|networksetup) ' "$T/root.log" 2>/dev/null \
  && pass "in DOTFILES_CHECK mode it says it would set a generated setting that drifted, and only reads" \
  || fail "in DOTFILES_CHECK mode it says it would set a generated setting that drifted, and only reads" "rc=$crc want=$want
$(grep -E 'would set|dry run' <<< "$out" | head -20)
$(tail -n +"$((reads + 1))" "$T/defaults.log" | grep -vE '^(-currentHost )?(export|read|domains)( |$)')"
rm -rf "$RD"

section "publish: one Mac's PR merged while the other's is open"
ab=$(git -C "$T/real.git" for-each-ref --format='%(refname:short)' 'refs/heads/freeze/arnor-*' | head -1)
mb=$(git -C "$T/real.git" for-each-ref --format='%(refname:short)' 'refs/heads/freeze/amon-sul-*' | head -1)
rm -rf "$T/w3"; git clone -q "$T/real.git" "$T/w3" && git -C "$T/w3" merge -q --no-edit "origin/$ab" && git -C "$T/w3" push -q origin HEAD
for pair in arnor:laptop amon-sul:agent-mini; do
  "$PY" -B "$JOB" capture --source "$REPO/home" --role "${pair#*:}" --hostname "${pair%:*}" --display "Test Mac" --apps "$T/Applications" --dest "$RD" >/dev/null 2>&1
done
pr_list "41 $mb"
"$PY" -B "$JOB" publish --dest "$RD" --remote "$T/real.git" --repo o/dotfiles >"$T/out" 2>&1
rc=$?
git -C "$T/w3" fetch -q origin
[ "$rc" = 0 ] && ! grep -q conflicts "$T/out" && git -C "$T/w3" merge -q --no-edit "origin/$mb" \
  && pass "the other Mac's open PR still merges into main with no conflict" \
  || fail "the other Mac's open PR still merges into main with no conflict" "$(cat "$T/out")"
echo '[]' >"$T/gh-prlist.json"

section "publish: no capture file"
rm -f "$J"
publish --dry-run
[ "$RC" = 1 ] && grep -q 'no capture file for frodo-box' "$T/out" \
  && pass "an expected host with no file is named, and nothing is published" || fail "an expected host with no file is named, and nothing is published" "$(cat "$T/out")"

section "the LaunchAgent and its loader"
PLIST_TMPL="$REPO/home/private_Library/LaunchAgents/com.carlosetejada.mac-freeze.plist.tmpl"
LOADER_TMPL="$REPO/home/.chezmoiscripts/run_after_59-launch-agents.sh.tmpl"
for spec in laptop:5:21:7 agent-mini:6:5:37; do
  IFS=: read -r role weekday hour minute <<< "$spec"
  sandbox "$role" >/dev/null 2>&1
  list=$(cz managed --include=all --path-style=relative 2>/dev/null)
  cz execute-template <"$PLIST_TMPL" >"$T/mf.plist" 2>"$T/render-err"
  loader=$(cz execute-template <"$LOADER_TMPL" 2>/dev/null)
  cleanup_sandbox
  grep -qx '.local/bin/mac-freeze' <<< "$list" && grep -qx 'Library/LaunchAgents/com.carlosetejada.mac-freeze.plist' <<< "$list" \
    && pass "$role has the job and its LaunchAgent" || fail "$role has the job and its LaunchAgent"
  plutil -lint "$T/mf.plist" >/dev/null 2>&1 \
    && [ "$(plutil -extract StartCalendarInterval.Weekday raw -o - "$T/mf.plist")" = "$weekday" ] \
    && [ "$(plutil -extract StartCalendarInterval.Hour raw -o - "$T/mf.plist")" = "$hour" ] \
    && [ "$(plutil -extract StartCalendarInterval.Minute raw -o - "$T/mf.plist")" = "$minute" ] \
    && [ "$(plutil -extract ProcessType raw -o - "$T/mf.plist")" = Background ] && [ "$(plutil -extract LowPriorityIO raw -o - "$T/mf.plist")" = true ] \
    && grep -q 'mac-freeze" run' < <(plutil -extract ProgramArguments.2 raw -o - "$T/mf.plist") \
    && pass "$role: the plist runs mac-freeze run on weekday $weekday at $hour:$(printf %02d "$minute"), in the background" \
    || fail "$role: the plist runs mac-freeze run on weekday $weekday at $hour:$(printf %02d "$minute"), in the background" "$(cat "$T/render-err" "$T/mf.plist")"
  grep -qE '^jobs=".*\bmac-freeze\b' <<< "$loader" && grep -q '^load mac-freeze "Mac freeze job"' <<< "$loader" && [ "$(grep -c 'freeze' <<< "$loader")" -ge 3 ] \
    && pass "$role: the loader loads it and names it in its no-session warning" || fail "$role: the loader loads it and names it in its no-session warning" "$(grep -E 'jobs=|load |warn' <<< "$loader")"
done
sandbox ci >/dev/null 2>&1
list=$(cz managed --include=all --path-style=relative 2>/dev/null)
cleanup_sandbox
grep -q 'mac-freeze' <<< "$list" && fail "ci has no freeze job" "$(grep mac-freeze <<< "$list")" || pass "ci has no freeze job"

summary

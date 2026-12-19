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
data=$(sandbox laptop >/dev/null 2>&1 && cz data --format json; cleanup_sandbox)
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

summary

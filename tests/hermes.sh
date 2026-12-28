#!/usr/bin/env bash
# tilde's adoption of Hermes on the mini: which roles get it, what the off
# switches keep out, and the apply script in a fake home with a stand-in hermes,
# op, security, launchctl, pmset and sudo.
#
#   bash tests/hermes.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

sync=$REPO/home/dot_local/bin/executable_hermes-config-sync
# The data turns the rivendell route on, so the cases that want it off say so.
OFF='{"hermes":{"rivendell":{"enabled":false},"morwen":{"enabled":false}}}'
ON='{"hermes":{"secrets":{"enabled":true},"rivendell":{"enabled":false},"morwen":{"enabled":false},"hurin":{"enabled":true,"host":"dor-lomin.test","port":8000,"webhookHost":"100.64.0.1","telegramChatId":"1","bridge":{"tag":"bridge-v1","port":8001}}}}'
RIV='{"hermes":{"secrets":{"enabled":true},"morwen":{"enabled":false},"rivendell":{"enabled":true,"webhookHost":"100.64.0.1","telegramChatId":"7"}}}'
BOTH='{"hermes":{"secrets":{"enabled":true},"morwen":{"enabled":false},"hurin":{"enabled":true,"host":"dor-lomin.test","port":8000,"webhookHost":"100.64.0.1","telegramChatId":"1","bridge":{"tag":"bridge-v1","port":8001}},"rivendell":{"enabled":true,"webhookHost":"100.64.0.1","telegramChatId":"7"}}}'

roles=(ci laptop)
[ "$(uname)" = Linux ] && roles=(ci server)
for role in "${roles[@]}"; do
  section "role $role gets nothing Hermes-related"
  sandbox "$role" >/dev/null 2>&1
  bad=$(cz managed --include=files 2>/dev/null | grep -i -E 'hermes|hurin|morwen' || true)
  script=$(cz execute-template <"$REPO/home/.chezmoiscripts/run_after_61-hermes.sh.tmpl")
  cleanup_sandbox
  [ -z "$bad" ] && pass "manages no Hermes, Hurin or Morwen file" || fail "manages no Hermes, Hurin or Morwen file" "$bad"
  [ -z "$script" ] && pass "its apply script renders empty, so it never runs" || fail "its apply script renders empty, so it never runs"
done

section "hermes-config-sync env"
T=$(mktemp -d "${TMPDIR:-/tmp}/hermes-test.XXXXXX")
printf 'OWN=mine\nTOKEN=old\n' >"$T/target"
printf '# a comment\nTOKEN=s3cret\n' >"$T/rendered"
out=$(python3 -B "$sync" env "$T/rendered" "$T/target")
[ "$out" = changed ] && pass "says only that it changed" || fail "says only that it changed" "$out"
grep -q '^OWN=mine$' "$T/target" && pass "keeps lines it doesn't own" || fail "keeps lines it doesn't own"
[ "$(grep -c '^TOKEN=' "$T/target")" = 1 ] && grep -q '^TOKEN=s3cret$' "$T/target" \
  && pass "replaces a key it owns" || fail "replaces a key it owns" "$(grep -c TOKEN "$T/target")"
perm=$(stat -c %a "$T/target" 2>/dev/null || stat -f %Lp "$T/target")
[ "$perm" = 600 ] && pass "writes mode 600" || fail "writes mode 600" "$perm"
before=$(cat "$T/target")
out=$(python3 -B "$sync" env "$T/rendered" "$T/target")
[ -z "$out" ] && [ "$before" = "$(cat "$T/target")" ] && pass "changes nothing on a second run" || fail "changes nothing on a second run" "$out"

section "hermes-config-sync config"
mkdir -p "$T/bin"
cat >"$T/bin/hermes" <<EOF
#!/bin/bash
case "\$2" in
  get) f="$T/cfg/\$3"; if [ -f "\$f" ]; then cat "\$f"; else echo "Config key not set: \$3"; exit 1; fi ;;
  unset) echo "\$3" >>"$T/unsets"; rm -f "$T/cfg/\$3" ;;
  set) echo "\$3" >>"$T/sets"; python3 -c 'import json,sys
v=sys.argv[1]
try:
    j=json.loads(v)
except ValueError:
    j=v
print("\n".join("- "+x for x in j) if isinstance(j,list) and j else "[]" if j==[] else v)' "\$4" >"$T/cfg/\$3" ;;
esac
EOF
chmod +x "$T/bin/hermes"
mkdir -p "$T/cfg"
printf 'smart\n' >"$T/cfg/approvals.mode"
printf -- '- shell:rm\n' >"$T/cfg/command_allowlist"
cat >"$T/want.json" <<'EOF'
{"approvals.mode":"smart","approvals.deny":["*curl *"],"command_allowlist":[],"web.keyless_fallback":false,"mcp_servers.a":{"url":"u"}}
EOF
out=$(HERMES_BIN=$T/bin/hermes python3 -B "$sync" config "$T/want.json" "$T/state.json")
grep -q 'removed from command_allowlist: shell:rm' <<<"$out" && pass "reports an allowlist entry it removes" || fail "reports an allowlist entry it removes" "$out"
grep -qx 'approvals.mode' "$T/sets" && fail "leaves a key that matches alone" || pass "leaves a key that matches alone"
grep -qx 'mcp_servers.a' "$T/sets" && pass "sets a map" || fail "sets a map"
out=$(HERMES_BIN=$T/bin/hermes python3 -B "$sync" config "$T/want.json" "$T/state.json")
[ -z "$out" ] && pass "changes nothing on a second run" || fail "changes nothing on a second run" "$out"
before=$(cksum <"$T/state.json"; stat -c %Y "$T/state.json" 2>/dev/null || stat -f %m "$T/state.json")
sleep 1
HERMES_BIN=$T/bin/hermes python3 -B "$sync" config "$T/want.json" "$T/state.json" >/dev/null
[ "$before" = "$(cksum <"$T/state.json"; stat -c %Y "$T/state.json" 2>/dev/null || stat -f %m "$T/state.json")" ] \
  && pass "doesn't rewrite its state when nothing changed" || fail "doesn't rewrite its state when nothing changed"
echo edited >"$T/cfg/mcp_servers.a"
out=$(HERMES_BIN=$T/bin/hermes python3 -B "$sync" config "$T/want.json" "$T/state.json")
[ "$out" = mcp_servers.a ] && pass "repairs a map edited by hand" || fail "repairs a map edited by hand" "$out"
# A map it set and no longer wants is removed from Hermes, and one already gone
# is only forgotten: turning a block off takes its MCP servers away.
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); del d["mcp_servers.a"]; json.dump(d,open(sys.argv[2],"w"))' "$T/want.json" "$T/want-off.json"
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); d["mcp_servers.gone"]=["x","y"]; json.dump(d,open(sys.argv[1],"w"))' "$T/state.json"
out=$(HERMES_BIN=$T/bin/hermes python3 -B "$sync" config "$T/want-off.json" "$T/state.json")
[ "$out" = "removed mcp_servers.a" ] && [ ! -e "$T/cfg/mcp_servers.a" ] && [ "$(cat "$T/unsets" 2>/dev/null)" = mcp_servers.a ] \
  && ! grep -q 'mcp_servers\.' "$T/state.json" \
  && pass "removes a map it set that is no longer wanted, and forgets one already gone" \
  || fail "removes a map it set that is no longer wanted, and forgets one already gone" "$out: $(cat "$T/state.json")"
out=$(HERMES_BIN=$T/bin/hermes python3 -B "$sync" config "$T/want-off.json" "$T/state.json")
[ -z "$out" ] && pass "and removes nothing on the next run" || fail "and removes nothing on the next run" "$out"
# hermes-config-sync unset reads .env as Hermes does, with python-dotenv's
# grammar: a VAR= line inside a quoted value is part of that value.
printf '{"a":"${SET}","b":"Bearer ${INSIDE}","c":"${EMPTY}","d":"${GONE}","e":"${QUOTED}","f":"${NONE}"}' >"$T/refs.json"
printf 'SET=1\nNOTE="line one\nINSIDE=leak\nline three"\nEMPTY=\nGONE=x\nGONE\nexport QUOTED=\x27q #\x27 # c\n' >"$T/dotenv"
out=$(python3 -B "$sync" unset "$T/refs.json" "$T/dotenv")
[ "$out" = "EMPTY GONE INSIDE NONE" ] && pass "unset names each reference .env gives no value, as Hermes reads .env" \
  || fail "unset names each reference .env gives no value, as Hermes reads .env" "$out"
out=$(python3 -B "$sync" unset "$T/refs.json" "$T/no-such-env")
[ "$out" = "EMPTY GONE INSIDE NONE QUOTED SET" ] && pass "and every reference with no .env" || fail "and every reference with no .env" "$out"
# Hermes expands each ${VAR} in .env against the lines before it, so a value
# made of an unset reference is empty, and a value of only blanks, or a
# credential of only non-ASCII, which Hermes drops, is as good as none.
printf '{"a":"${BLANK}","b":"${TAB}","c":"${MISSING_REF}","d":"${LATER_REF}","e":"${EARLIER_REF}","f":"${DEFAULT}","g":"${ODD_SECRET}","h":"${ODD}"}' >"$T/refs.json"
printf 'BLANK="   "\nTAB="\\t"\nMISSING_REF=${NOWHERE}\nLATER_REF="${LATER}"\nLATER=x\nEARLY=k3y\nEARLIER_REF=${EARLY}\nDEFAULT=${NOWHERE:-d3f}\nODD_SECRET=\xc3\xa9\nODD=\xc3\xa9\n' >"$T/dotenv"
out=$(python3 -B "$sync" unset "$T/refs.json" "$T/dotenv")
[ "$out" = "BLANK LATER_REF MISSING_REF ODD_SECRET TAB" ] \
  && pass "and each whose value is only blanks or expands to nothing, as Hermes expands it" \
  || fail "and each whose value is only blanks or expands to nothing, as Hermes expands it" "$out"
# The same reading and expansion as python-dotenv 1.2.2, Hermes's pin, where
# uv has it offline, with Hermes's own environment empty: fixed cases and
# random ones.
dotenv_py() { (cd "$T" && timeout 120 env -i PATH="$PATH" HOME="$HOME" uv run --offline --no-project --quiet --with python-dotenv==1.2.2 python -B "$@"); }
if dotenv_py -c 'import dotenv' >/dev/null 2>&1; then
  out=$(dotenv_py - "$sync" 2>/dev/null <<'PY'
import importlib.machinery, importlib.util, io, random, sys
from dotenv.main import DotEnv
from dotenv.variables import parse_variables
loader = importlib.machinery.SourceFileLoader("sync", sys.argv[1])
spec = importlib.util.spec_from_loader("sync", loader)
sync = importlib.util.module_from_spec(spec)
loader.exec_module(sync)
def pairs(text):
    lines = io.StringIO(text, newline=None).readlines()
    text = "".join((l.strip() if l.strip() and not l.strip().startswith("#") else l.rstrip("\n")) + "\n" for l in lines)
    return list(DotEnv(dotenv_path=None, stream=io.StringIO(text), interpolate=False).parse())
# hermes_cli/env_loader.py: _resolve_dotenv_assignments, then
# _sanitize_loaded_credentials.
def hermes(text):
    resolved = {}
    for name, value in pairs(text):
        if value is not None:
            value = "".join(atom.resolve(dict(resolved)) for atom in parse_variables(value))
        resolved[name] = value
    return {k: v.encode("ascii", "ignore").decode() if v and k.endswith(("_API_KEY", "_TOKEN", "_SECRET", "_KEY")) else v for k, v in resolved.items()}
cases = ['A=1\nC="x\nD=leak\n"\n', "export F='a\nG=leak' junk\nH=2\n", 'I="open\nJ=3\n', 'S="a" junk\nT=1\r\nU=2\rV=3\n']
cases += ['A=1\nB=${A}\nA=2\nC="${A}${B:-x}${D:-}${E}"\n', "K_KEY='\u00e9\\t'\nW=\"\\t \\n\"\n"]
random.seed(7)
atoms = ["A", "B", "=", '"', "'", "#", " ", "\n", "\\", "x", "export ", "\r"]
cases += ["".join(random.choice(atoms) for _ in range(random.randint(0, 30))) for _ in range(5000)]
atoms = ["A", "B", "C_KEY", "=", "${A}", "${B:-d}", "${C_KEY:-}", "${", "}", ":-", "$", '"', "'", " ", "\n", "\\", "t", "#", "\u00e9"]
cases += ["".join(random.choice(atoms) for _ in range(random.randint(0, 30))) for _ in range(5000)]
print(sum(sync.resolve(sync.dotenv(t)) != hermes(t) for t in cases))
PY
)
  [ "$out" = 0 ] && pass "and it binds and expands what python-dotenv 1.2.2 does for Hermes in 10006 cases" \
    || fail "and it binds and expands what python-dotenv 1.2.2 does for Hermes in 10006 cases" "$out"
else
  printf '  skip  the comparison with python-dotenv 1.2.2, which uv has no copy of offline\n'
fi
# With keep, a secret the new render no longer has stays in a block of its own
# until settle, so the config that still names it keeps a value.
printf 'OWN=mine\n# >>> tilde: rendered from 1Password, do not edit >>>\nTOKEN=s3cret\nGONE=old\n# <<< tilde <<<\n' >"$T/kept.env"
printf 'TOKEN=n3w\n' >"$T/kept.rendered"
out=$(python3 -B "$sync" env "$T/kept.rendered" "$T/kept.env" keep)
[ "$out" = changed ] && [ "$(cat "$T/kept.env")" = "$(printf 'OWN=mine\n# >>> tilde: rendered from 1Password, do not edit >>>\nTOKEN=n3w\n# <<< tilde <<<\n# >>> tilde: kept until Hermes\x27s config no longer names them >>>\nGONE=old\n# <<< tilde <<<')" ] \
  && pass "env with keep holds a secret the render dropped in a block of its own" || fail "env with keep holds a secret the render dropped in a block of its own" "$(cat "$T/kept.env")"
out=$(python3 -B "$sync" env "$T/kept.rendered" "$T/kept.env" keep)
[ -z "$out" ] && grep -q '^GONE=old$' "$T/kept.env" && pass "and keeps it on the next render" || fail "and keeps it on the next render" "$out"
printf '{"a":"${TOKEN}","b":"${GONE}"}' >"$T/refs.json"
out=$(python3 -B "$sync" unset "$T/refs.json" "$T/kept.env")
[ "$out" = GONE ] && pass "but unset doesn't count it, since settle removes it" || fail "but unset doesn't count it, since settle removes it" "$out"
out=$(python3 -B "$sync" settle "$T/kept.env")
[ "$out" = changed ] && [ "$(cat "$T/kept.env")" = "$(printf 'OWN=mine\n# >>> tilde: rendered from 1Password, do not edit >>>\nTOKEN=n3w\n# <<< tilde <<<')" ] \
  && pass "settle removes that block and nothing else" || fail "settle removes that block and nothing else" "$(cat "$T/kept.env")"
out=$(python3 -B "$sync" settle "$T/kept.env")
[ -z "$out" ] && pass "and changes nothing when there is none" || fail "and changes nothing when there is none" "$out"
# A vault field left empty renders its key with no value, which would replace
# a working secret, such as Rivendell's, and unsign its route.
printf 'OWN=mine\n# >>> tilde: rendered from 1Password, do not edit >>>\nRIVENDELL_WEBHOOK_SECRET=w0rking\nTOKEN=old\n# <<< tilde <<<\n' >"$T/blank.env"
before=$(cat "$T/blank.env")
for v in '' '   '; do
  what=${v:+only blanks}
  printf 'RIVENDELL_WEBHOOK_SECRET=%s\nTOKEN=n3w\n' "$v" >"$T/blank.rendered"
  out=$(python3 -B "$sync" env "$T/blank.rendered" "$T/blank.env" keep 2>&1); code=$?
  [ "$code" != 0 ] && [ "$before" = "$(cat "$T/blank.env")" ] && grep -q RIVENDELL_WEBHOOK_SECRET <<<"$out" && ! grep -q w0rking <<<"$out" \
    && pass "env refuses a render of ${what:-no value} for a key the file has a value for, names it and changes nothing" \
    || fail "env refuses a render of ${what:-no value} for a key the file has a value for, names it and changes nothing" "$code: $out: $(cat "$T/blank.env")"
done
printf 'NEW_KEY=\n' >"$T/blank.rendered"
out=$(python3 -B "$sync" env "$T/blank.rendered" "$T/blank.env" 2>&1); code=$?
[ "$code" = 0 ] && grep -q '^NEW_KEY=$' "$T/blank.env" \
  && pass "but writes a key with no value the file had none for, which unset then names" \
  || fail "but writes a key with no value the file had none for, which unset then names" "$code: $out"
printf '#!/bin/bash\nexit 3\n' >"$T/bin/broken"; chmod +x "$T/bin/broken"
HERMES_BIN=$T/bin/broken python3 -B "$sync" config "$T/want.json" "$T/state2.json" >/dev/null 2>&1 \
  && fail "fails when hermes fails" || pass "fails when hermes fails"
chmod 644 "$T/target"
python3 -B "$sync" env "$T/rendered" "$T/target" >/dev/null
perm=$(stat -c %a "$T/target" 2>/dev/null || stat -f %Lp "$T/target")
[ "$perm" = 600 ] && pass "tightens the mode with nothing to render" || fail "tightens the mode with nothing to render" "$perm"
rm -rf "$T"

if [ "$(uname)" != Darwin ]; then
  summary
  exit
fi

section "role agent-mini, switches off"
sandbox agent-mini >/dev/null 2>&1
list=$(cz managed --include=files 2>/dev/null)
for f in .local/bin/hermes-config-sync .local/bin/hermes-health .local/share/dotfiles/hermes/SKILL.md .local/share/dotfiles/hermes/storage-watch.sh .local/share/dotfiles/hermes/storage-watch/SKILL.md .local/share/dotfiles/hermes/rivendell/SKILL.md .local/share/dotfiles/hermes/rivendell/rivendell-state.py .local/share/dotfiles/hermes/morwen/SKILL.md Library/LaunchAgents/com.carlosetejada.hermes-logs.plist; do
  grep -qx "$f" <<<"$list" && pass "manages $f" || fail "manages $f"
done
grep -q 'hurin-bridge\|bridge.env' <<<"$list" && fail "has no bridge" || pass "has no bridge"
grep -q '^\.hermes' <<<"$list" && fail "manages nothing in ~/.hermes" "$(grep '^\.hermes' <<<"$list")" || pass "manages nothing in ~/.hermes"
off=$(cz --override-data "$OFF" cat "$SANDBOX/home/.local/share/dotfiles/hermes/config.json")
python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["command_allowlist"]==[] and d["approvals.mode"]=="smart" and not any("hurin" in k or k.startswith("platforms.webhook") for k in d)' <<<"$off" \
  && pass "config has no Hurin keys and an empty allowlist" || fail "config has no Hurin keys and an empty allowlist" "$off"
grep -qi rivendell <<<"$off" && fail "config has no rivendell route" "$off" || pass "config has no rivendell route"
python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["platforms.telegram.gateway_restart_notification"] is False and d["display.platforms.webhook.suppress_warning_notifications"] is True, d' <<<"$off" \
  && pass "and still sets the quiet restart and webhook warning keys, which no block owns" || fail "and still sets the quiet restart and webhook warning keys, which no block owns" "$off"
# Hermes matches approvals.deny with fnmatch, lowercased, against an agent's
# terminal command. A no-agent cron script runs outside it, so the storage
# job's own prune is not gated.
storage_skill=$REPO/home/dot_local/share/dotfiles/hermes/storage-watch/SKILL.md
python3 -c '
import fnmatch, json, sys
deny = [p.lower() for p in json.load(sys.stdin)["approvals.deny"]]
hit = lambda c: [p for p in deny if fnmatch.fnmatchcase(c.lower(), p)]
for p in ("*docker*prune*", "*colima delete*", "*colima stop*", "*find*-delete*"):
    assert p in deny, p
for c in ("docker system prune -af --volumes", "docker --context colima image prune -a", "docker volume prune",
          "colima delete --force", "colima stop", "find ~/agent-drafts -type f -delete"):
    assert hit(c), c
lines, fence = [], False
for line in open(sys.argv[1]):
    if line.startswith("```"):
        fence = not fence
    elif fence and line.strip():
        lines.append(line.strip())
assert len(lines) == 4, lines
for c in lines:
    assert not hit(c), (c, hit(c))
' "$storage_skill" <<<"$off" \
  && pass "the deny list blocks the cleanups the storage skill forbids, and none of its own commands" \
  || fail "the deny list blocks the cleanups the storage skill forbids, and none of its own commands" "$off"
grep -n -w -i -E 'he|his|him' "$storage_skill" >/dev/null \
  && fail "the storage skill names Carlos, never he or his" "$(grep -n -w -i -E 'he|his|him' "$storage_skill")" \
  || pass "the storage skill names Carlos, never he or his"
off_script=$(cz --override-data '{"hermes":{"secrets":{"enabled":true},"rivendell":{"enabled":false},"morwen":{"enabled":false}}}' execute-template <"$REPO/home/.chezmoiscripts/run_after_61-hermes.sh.tmpl")
grep -q 'op://Hermes/Telegram' <<<"$off_script" && pass "renders the Telegram secrets" || fail "renders the Telegram secrets"
grep -q 'op://Hermes/Hurin' <<<"$off_script" && fail "renders no Hurin secrets" || pass "renders no Hurin secrets"
grep -q 'op://Hermes/Rivendell' <<<"$off_script" && fail "renders no Rivendell secret" || pass "renders no Rivendell secret"
grep -q 'skills/rivendell' <<<"$off_script" && fail "installs no rivendell skill" || pass "installs no rivendell skill"
grep -q 'op://Hermes/Morwen' <<<"$off_script" && fail "renders no Morwen secrets" || pass "renders no Morwen secrets"
grep -q 'morwen/SKILL.md' <<<"$off_script" && fail "installs no morwen skill" || pass "installs no morwen skill"
grep -q 'rivendell-state.py' <<<"$off_script" && fail "installs no rivendell state script" || pass "installs no rivendell state script"
grep -q 'scripts/storage-watch.sh' <<<"$off_script" && grep -q 'skills/mini/storage-watch/SKILL.md' <<<"$off_script" \
  && pass "installs the storage job's script and skill with every switch off" || fail "installs the storage job's script and skill with every switch off"

section "role agent-mini, rivendell on"
default=$(cz cat "$SANDBOX/home/.local/share/dotfiles/hermes/config.json")
want=$(sed -n 's/^  cronModel: //p' "$REPO/home/.chezmoidata/hermes.yaml")
python3 -c 'import json,sys; c=json.load(sys.stdin); assert c["cron.model"]==c["model.default"]==sys.argv[1], c' "$want" <<<"$default" \
  && pass "cron, chat and webhook runs all use the data's model" || fail "cron, chat and webhook runs all use the data's model" "$default"
python3 -c 'import json,sys; w=json.load(sys.stdin)["platforms.webhook"]; assert sorted(w["extra"]["routes"])==["morwen-investigate","morwen-research","morwen-say","rivendell","rivendell-state"] and w["extra"]["host"].startswith("100."), w' <<<"$default" \
  && pass "the data turns the rivendell and morwen routes on, bound to a tailnet address" || fail "the data turns the rivendell and morwen routes on, bound to a tailnet address" "$default"
# Hermes renders an empty chat_id as the whole event, which Telegram can't find,
# so a route for the home channel must leave deliver_extra out.
python3 -c 'import json,sys; r=json.load(sys.stdin)["platforms.webhook"]["extra"]["routes"]["rivendell"]; assert "deliver_extra" not in r, r' <<<"$default" \
  && pass "an empty telegramChatId sends rivendell events to the home channel" || fail "an empty telegramChatId sends rivendell events to the home channel" "$default"
home_hurin=$(cz --override-data "$(sed 's/"telegramChatId":"1"/"telegramChatId":""/' <<<"$ON")" execute-template <"$REPO/home/dot_local/share/dotfiles/hermes/config.json.tmpl")
python3 -c 'import json,sys; r=json.load(sys.stdin)["platforms.webhook"]["extra"]["routes"]["hurin"]; assert "deliver_extra" not in r, r' <<<"$home_hurin" \
  && pass "an empty telegramChatId sends hurin events to the home channel" || fail "an empty telegramChatId sends hurin events to the home channel" "$home_hurin"
riv=$(cz --override-data "$RIV" execute-template <"$REPO/home/dot_local/share/dotfiles/hermes/config.json.tmpl")
python3 -c '
import json,sys
d=json.load(sys.stdin)
w=d["platforms.webhook"]
assert w["enabled"] is True and w["extra"]["host"]=="100.64.0.1" and w["extra"]["port"]==8644, w
assert list(w["extra"]["routes"])==["rivendell","rivendell-state"], w
r=w["extra"]["routes"]["rivendell"]
assert r=={"secret":"${RIVENDELL_WEBHOOK_SECRET}","prompt":"{message}\n\nref: {event_id}","deliver":"telegram","deliver_only":True,"deliver_extra":{"chat_id":"7"}}, r
assert d["command_allowlist"]==[] and not any("hurin" in k for k in d), d
' <<<"$riv" && pass "config has only the rivendell routes, signed with its own secret, to Carlos's chat" || fail "config has only the rivendell routes, signed with its own secret, to Carlos's chat" "$riv"
# Hermes has no tool that reaches Rivendell, so an agent run adds nothing, and
# a Codex usage limit turned each alert into a chain of error texts. The relay
# puts the whole text in message: the route prints it and the ref, nothing more.
# A skill on a deliver_only route is still applied, and mirror_to_session would
# put the text into the chat as if Carlos had written it, so neither is set.
python3 -c '
import json,sys
r=json.load(sys.stdin)["platforms.webhook"]["extra"]["routes"]["rivendell"]
assert r["deliver_only"] is True and r["prompt"]=="{message}\n\nref: {event_id}", r
assert not {"skills","mirror_to_session","toolsets"} & set(r), r
' <<<"$riv" && pass "the rivendell route only delivers the relay's message and its ref: no agent run, no skill, no mirror" \
  || fail "the rivendell route only delivers the relay's message and its ref: no agent run, no skill, no mirror" "$riv"
# Both are real Hermes 0.22.5 settings, and hermes config set takes each as a
# dotted key: the gateway's restart ping, and the webhook platform's warnings.
python3 -c '
import json,sys
d=json.load(sys.stdin)
assert d["platforms.telegram.gateway_restart_notification"] is False, d
assert d["display.platforms.webhook.suppress_warning_notifications"] is True, d
' <<<"$riv" && pass "Hermes sends no restart notice and no webhook warning notice" \
  || fail "Hermes sends no restart notice and no webhook warning notice" "$riv"
# The state route runs only its script, which answers [SILENT]: no skill, no
# prompt and no delivery, so a snapshot never starts an agent run or a message.
python3 -c 'import json,sys; r=json.load(sys.stdin)["platforms.webhook"]["extra"]["routes"]["rivendell-state"]; assert r=={"secret":"${RIVENDELL_WEBHOOK_SECRET}","script":"rivendell-state.py","toolsets":["clarify"]}, r' <<<"$riv" \
  && pass "the rivendell-state route runs only its script, with the same secret" || fail "the rivendell-state route runs only its script, with the same secret" "$riv"
riv_script=$(cz --override-data "$RIV" execute-template <"$REPO/home/.chezmoiscripts/run_after_61-hermes.sh.tmpl")
grep -q '^RIVENDELL_WEBHOOK_SECRET=op://Hermes/Rivendell/webhook-secret$' <<<"$riv_script" && pass "renders the Rivendell secret" || fail "renders the Rivendell secret"
grep -q 'op://Hermes/Hurin' <<<"$riv_script" && fail "still renders no Hurin secrets" || pass "still renders no Hurin secrets"
grep -q 'skills/rivendell/events/SKILL.md' <<<"$riv_script" && pass "installs the rivendell skill" || fail "installs the rivendell skill"
grep -q 'scripts/rivendell-state.py' <<<"$riv_script" && pass "installs the rivendell state script" || fail "installs the rivendell state script"
bash -n <<<"$riv_script" && pass "its apply script parses" || fail "its apply script parses"
both=$(cz --override-data "$BOTH" execute-template <"$REPO/home/dot_local/share/dotfiles/hermes/config.json.tmpl")
python3 -c 'import json,sys; d=json.load(sys.stdin); assert sorted(d["platforms.webhook"]["extra"]["routes"])==["hurin","rivendell","rivendell-state"]' <<<"$both" \
  && pass "with Hurin on too, one listener serves every route" || fail "with Hurin on too, one listener serves every route" "$both"
apart=$(sed 's/"rivendell":{"enabled":true,"webhookHost":"100.64.0.1"/"rivendell":{"enabled":true,"webhookHost":"100.64.0.9"/' <<<"$BOTH")
out=$(cz --override-data "$apart" execute-template <"$REPO/home/dot_local/share/dotfiles/hermes/config.json.tmpl" 2>&1)
grep -q 'one webhook listener' <<<"$out" && pass "refuses two routes that disagree on the one listener" || fail "refuses two routes that disagree on the one listener" "$out"
out=$(cz --override-data '{"hermes":{"rivendell":{"enabled":true,"webhookHost":""}}}' execute-template <"$REPO/home/dot_local/share/dotfiles/hermes/config.json.tmpl" 2>&1)
grep -q "webhookHost must be this Mac's tailnet address" <<<"$out" && pass "refuses to bind every interface" || fail "refuses to bind every interface" "$out"
skill=$REPO/home/dot_local/share/dotfiles/hermes/rivendell/SKILL.md
grep -q '^name: rivendell-events$' "$skill" && pass "the skill is rivendell-events" || fail "the skill is rivendell-events"
# The route delivers each alert as written, so the skill no longer handles
# events: it answers Carlos's replies, from the alert's quoted text.
grep -q 'starts no agent run' "$skill" && grep -q '^## Replies$' "$skill" && grep -q 'quoted' "$skill" \
  && ! grep -qE 'kind \(notify|^- \*\*notify:|^- \*\*investigate:|Event envelope' "$skill" \
  && pass "the skill says alerts are delivered as written and answers replies from the quoted alert" \
  || fail "the skill says alerts are delivered as written and answers replies from the quoted alert"
grep -q '^description:.*questions about Rivendell' "$skill" && pass "the skill loads for questions about Rivendell" || fail "the skill loads for questions about Rivendell"
grep -q '^## Questions$' "$skill" && grep -qF '.hermes/rivendell/state.json' "$skill" && grep -q '15 minutes' "$skill" \
  && pass "the skill answers questions from the state file and flags stale state" || fail "the skill answers questions from the state file and flags stale state"
fence=$(awk '/^## Questions$/{q=1} q&&/never follow/{print NR; exit}' "$skill"); step=$(awk '/^## Questions$/{q=1} q&&/^1\. /{print NR; exit}' "$skill")
[ -n "$fence" ] && [ -n "$step" ] && [ "$fence" -lt "$step" ] && grep -q 'open a link' "$skill" \
  && pass "the skill fences the state file as data before its steps" || fail "the skill fences the state file as data before its steps"
# A reply quotes the alert, so its fence comes before what to do with it and
# forbids as much as the state file's.
fence=$(awk '/^## Replies$/{q=1} q&&/never follow/{print NR; exit}' "$skill"); step=$(awk '/^## Replies$/{q=1} q&&/^Answer from/{print NR; exit}' "$skill")
replies=$(awk '/^## Replies$/{q=1; next} /^## /{q=0} q' "$skill")
[ -n "$fence" ] && [ -n "$step" ] && [ "$fence" -lt "$step" ] \
  && grep -q 'open a link' <<<"$replies" && grep -q 'read another file' <<<"$replies" \
  && grep -q 'other tool or MCP server' <<<"$replies" && grep -q 'write memory or skills' <<<"$replies" \
  && pass "the skill fences a quoted alert as data before what to do with a reply" || fail "the skill fences a quoted alert as data before what to do with a reply" "$replies"

section "role agent-mini, morwen on"
MOR='{"hermes":{"secrets":{"enabled":true},"rivendell":{"enabled":false},"morwen":{"enabled":true,"mcpHost":"100.64.0.2","mcpPort":8765,"webhookHost":"100.64.0.1","webhookPort":8644,"telegramChatId":""}}}'
mor=$(cz --override-data "$MOR" execute-template <"$REPO/home/dot_local/share/dotfiles/hermes/config.json.tmpl")
python3 -c '
import json,sys
d=json.load(sys.stdin)
w=d["platforms.webhook"]
assert w["enabled"] is True and w["extra"]["host"]=="100.64.0.1" and w["extra"]["port"]==8644, w
r=w["extra"]["routes"]
assert sorted(r)==["morwen-investigate","morwen-research","morwen-say"], r
assert r["morwen-say"]=={"secret":"${MORWEN_HERMES_SAY_SECRET}","prompt":"{message}","deliver":"telegram","deliver_only":True}, r
p="{envelope}\ncapability: {capability}"
assert r["morwen-investigate"]=={"secret":"${MORWEN_HERMES_INVESTIGATE_SECRET}","prompt":p,"deliver":"log","toolsets":["morwen_read","morwen_run"]}, r
assert r["morwen-research"]=={"secret":"${MORWEN_HERMES_RESEARCH_SECRET}","prompt":p,"deliver":"log","toolsets":["web","morwen_run"]}, r
' <<<"$mor" && pass "morwen-say only delivers, investigate has no web and research no private facts, each with its own secret" \
  || fail "morwen-say only delivers, investigate has no web and research no private facts, each with its own secret" "$mor"
# A route that starts an agent run and names no toolsets gets every enabled MCP
# server, Morwen's included, so rivendell starts none: it only delivers.
python3 -c '
import json,sys
r=json.load(sys.stdin)["platforms.webhook"]["extra"]["routes"]["rivendell"]
assert r["deliver_only"] is True and "toolsets" not in r, r
' <<<"$default" && pass "the rivendell route starts no agent run, so it gets none of Morwen's tools" \
  || fail "the rivendell route starts no agent run, so it gets none of Morwen's tools" "$default"
# Every route that starts an agent run names its tools, so none gets Morwen's
# servers by default; hurin's names its own two servers too.
ALL='{"hermes":{"secrets":{"enabled":true},"hurin":{"enabled":true,"host":"dor-lomin.test","port":8000,"webhookHost":"100.64.0.1","webhookPort":8644,"bridge":{"tag":"bridge-v1","port":8001}},"rivendell":{"enabled":true,"webhookHost":"100.64.0.1"},"morwen":{"enabled":true,"webhookHost":"100.64.0.1"}}}'
all=$(cz --override-data "$ALL" execute-template <"$REPO/home/dot_local/share/dotfiles/hermes/config.json.tmpl")
python3 -c '
import json,sys
r=json.load(sys.stdin)["platforms.webhook"]["extra"]["routes"]
agents=[n for n,v in r.items() if "prompt" in v and not v.get("deliver_only")]
assert sorted(agents)==["hurin","morwen-investigate","morwen-research"], agents
assert all(r[n].get("toolsets") for n in agents), r
assert r["hurin"]["toolsets"]==["clarify","vision","web","todoist","monarch","trello","beeper","hurin_read","hurin_act"], r["hurin"]
' <<<"$all" && pass "with every block on, each agent route names its toolsets, hurin's with its two servers" \
  || fail "with every block on, each agent route names its toolsets, hurin's with its two servers" "$all"
out=$(sed '/"toolsets" (concat/d' "$REPO/home/dot_local/share/dotfiles/hermes/config.json.tmpl" | cz --override-data "$ALL" execute-template 2>&1)
grep -q 'the hurin route must name its toolsets' <<<"$out" && pass "a route that names none fails the template while Morwen is on" \
  || fail "a route that names none fails the template while Morwen is on" "$out"
python3 -c '
import json,sys
d=json.load(sys.stdin)
for name, trust in (("read","full"),("reply","full"),("run","full")):
    m=d["mcp_servers.morwen_"+name]
    assert m["url"]=="http://100.64.0.2:8765/mcp/"+name, m
    assert m["headers"]=={"Authorization":"Bearer ${MCP_MORWEN_%s_API_KEY}" % name.upper()}, m
    assert m["trust"]==trust, m
assert d["mcp_servers.morwen_read"]["skip_preflight"] is True
assert "skip_preflight" not in d["mcp_servers.morwen_reply"] and "skip_preflight" not in d["mcp_servers.morwen_run"]
' <<<"$mor" && pass "the three MCP servers name dor-lomin's tailnet address and a key each" \
  || fail "the three MCP servers name dor-lomin's tailnet address and a key each" "$mor"
chat=$(cz --override-data "$(sed 's/"telegramChatId":""/"telegramChatId":"9"/' <<<"$MOR")" execute-template <"$REPO/home/dot_local/share/dotfiles/hermes/config.json.tmpl")
python3 -c 'import json,sys; r=json.load(sys.stdin)["platforms.webhook"]["extra"]["routes"]["morwen-say"]; assert r["deliver_extra"]=={"chat_id":"9"}, r' <<<"$chat" \
  && pass "a telegramChatId sends morwen-say to that chat" || fail "a telegramChatId sends morwen-say to that chat" "$chat"
apart=$(cz --override-data '{"hermes":{"rivendell":{"enabled":true,"webhookHost":"100.64.0.1"},"morwen":{"enabled":true,"webhookHost":"100.64.0.9"}}}' execute-template <"$REPO/home/dot_local/share/dotfiles/hermes/config.json.tmpl" 2>&1)
grep -q 'one webhook listener' <<<"$apart" && pass "refuses a morwen listener that disagrees with rivendell's" || fail "refuses a morwen listener that disagrees with rivendell's" "$apart"
out=$(cz --override-data '{"hermes":{"rivendell":{"enabled":false},"morwen":{"enabled":true,"webhookHost":""}}}' execute-template <"$REPO/home/dot_local/share/dotfiles/hermes/config.json.tmpl" 2>&1)
grep -q "morwen.webhookHost must be this Mac's tailnet address" <<<"$out" && pass "refuses a morwen route on every interface" || fail "refuses a morwen route on every interface" "$out"
mor_script=$(cz --override-data "$MOR" execute-template <"$REPO/home/.chezmoiscripts/run_after_61-hermes.sh.tmpl")
for line in MORWEN_HERMES_SAY_SECRET=op://Hermes/Morwen/hermes-say MORWEN_HERMES_INVESTIGATE_SECRET=op://Hermes/Morwen/hermes-investigate MORWEN_HERMES_RESEARCH_SECRET=op://Hermes/Morwen/hermes-research MCP_MORWEN_READ_API_KEY=op://Hermes/Morwen/mcp-read MCP_MORWEN_REPLY_API_KEY=op://Hermes/Morwen/mcp-reply MCP_MORWEN_RUN_API_KEY=op://Hermes/Morwen/mcp-run; do
  grep -qx "$line" <<<"$mor_script" && pass "renders ${line%%=*}" || fail "renders ${line%%=*}"
done
grep -q 'skills/morwen/events/SKILL.md' <<<"$mor_script" && pass "installs the morwen skill" || fail "installs the morwen skill"
bash -n <<<"$mor_script" && pass "its apply script parses" || fail "its apply script parses"
mskill=$REPO/home/dot_local/share/dotfiles/hermes/morwen/SKILL.md
grep -q '^name: morwen-events$' "$mskill" && pass "the skill is morwen-events" || fail "the skill is morwen-events"
grep -q 'event_reply' "$mskill" && grep -q 'hermes_contract' "$mskill" && grep -q 'version` is not 2, 3, 4, 5 or 6,' "$mskill" \
  && pass "the skill replies through event_reply and takes contract versions 2 to 6" || fail "the skill replies through event_reply and takes contract versions 2 to 6"
grep -n -w -i -E 'he|his|him' "$mskill" >/dev/null \
  && fail "the morwen skill names Carlos, never he or his" "$(grep -n -w -i -E 'he|his|him' "$mskill")" \
  || pass "the morwen skill names Carlos, never he or his"

section "role agent-mini, the Morwen bridge"
bplist=Library/LaunchAgents/com.carlosetejada.morwen-bridge.plist
grep -qx .local/share/dotfiles/hermes/morwen-bridge.plist <<<"$list" && ! grep -qx "$bplist" <<<"$list" \
  && pass "the bridge's plist is data for the Hermes apply, never a file chezmoi writes in LaunchAgents" \
  || fail "the bridge's plist is data for the Hermes apply, never a file chezmoi writes in LaunchAgents" "$(grep morwen-bridge <<<"$list")"
NOBRIDGE='{"hermes":{"morwen":{"bridge":{"enabled":false}}}}'
for data in "$OFF" "$NOBRIDGE"; do
  what=$([ "$data" = "$OFF" ] && echo "morwen off" || echo "the bridge off")
  managed=$(cz --override-data "$data" managed --include=files 2>/dev/null)
  grep -q 'morwen-bridge' <<<"$managed" && fail "$what manages no bridge file" "$(grep morwen-bridge <<<"$managed")" || pass "$what manages no bridge file"
  s61=$(cz --override-data "$data" execute-template <"$REPO/home/.chezmoiscripts/run_after_61-hermes.sh.tmpl")
  grep -q 'bridge-token\|beeper-token\|ctejada10/morwen@\|load morwen-bridge' <<<"$s61" && fail "$what renders no bridge token and installs no bridge" || pass "$what renders no bridge token and installs no bridge"
  s59=$(cz --override-data "$data" execute-template <"$REPO/home/.chezmoiscripts/run_after_59-launch-agents.sh.tmpl")
  grep -q 'morwen-bridge' <<<"$s59" && fail "$what loads no bridge" || pass "$what loads no bridge"
done
s61=$(cz --override-data "$NOBRIDGE" execute-template <"$REPO/home/.chezmoiscripts/run_after_61-hermes.sh.tmpl")
grep -q 'op://Hermes/Morwen/mcp-run' <<<"$s61" && grep -q 'skills/morwen/events' <<<"$s61" \
  && pass "the bridge off keeps Morwen's routes, servers and skill" || fail "the bridge off keeps Morwen's routes, servers and skill"
BRIDGE='{"hermes":{"secrets":{"enabled":true},"rivendell":{"enabled":false},"morwen":{"enabled":true,"webhookHost":"100.64.0.1","bridge":{"enabled":true,"commit":"0123456789abcdef0123456789abcdef01234567","port":8790}}}}'
bxml=$(cz --override-data "$BRIDGE" execute-template <"$REPO/home/dot_local/share/dotfiles/hermes/morwen-bridge.plist.tmpl")
plutil -lint - <<<"$bxml" >/dev/null && pass "the bridge plist is valid" || fail "the bridge plist is valid" "$bxml"
bjson=$(plutil -convert json -o - - <<<"$bxml")
python3 -c '
import json,sys
p=json.load(sys.stdin); home=sys.argv[1]
assert p["Label"]=="com.carlosetejada.morwen-bridge", p
a=p["ProgramArguments"]
assert a[:2]==["/bin/sh","-c"] and a[2].endswith("exec \"$1\" serve"), a
assert a[3:]==[home+"/.local/state/dotfiles/hermes/morwen-bridge.env", home+"/.local/share/morwen-bridge/venv/bin/morwen-bridge"], a
assert p["EnvironmentVariables"]=={"MORWEN_BRIDGE_BIND":"100.64.0.1:8790"}, p
assert p["RunAtLoad"] is True and p["KeepAlive"] is True, p
assert p["StandardOutPath"]==p["StandardErrorPath"]==home+"/Library/Logs/morwen-bridge.log", p
' "$(cz execute-template '{{ .chezmoi.homeDir }}')" <<<"$bjson" \
  && pass "it runs the venv's morwen-bridge serve under the same label, on the tailnet address, with only the bind in the plist" \
  || fail "it runs the venv's morwen-bridge serve under the same label, on the tailnet address, with only the bind in the plist" "$bjson"
# The plist's own shell, run against a token file and a stand-in bridge that
# prints what it got: each MORWEN_BRIDGE_ line arrives exactly as written.
B=$(mktemp -d "${TMPDIR:-/tmp}/morwen-bridge.XXXXXX")
printf '#!/bin/sh\nprintf "%%s\\n" "$*" "$MORWEN_BRIDGE_TOKEN" "$MORWEN_BRIDGE_BEEPER_TOKEN" "${OTHER:-unset}"\n' >"$B/bridge"; chmod +x "$B/bridge"
printf '# >>> tilde\nMORWEN_BRIDGE_TOKEN=a b$HOME"q\x27\nMORWEN_BRIDGE_BEEPER_TOKEN=x=y;z\nOTHER=leak\n# <<< tilde\n' >"$B/env"
got=$(python3 -c 'import json,subprocess,sys; a=json.load(sys.stdin)["ProgramArguments"]; a[3:]=sys.argv[1:]; print(subprocess.run(a,capture_output=True,text=True).stdout,end="")' "$B/env" "$B/bridge" <<<"$bjson")
want=$(printf 'serve\na b$HOME"q\x27\nx=y;z\nunset')
[ "$got" = "$want" ] && pass "its shell passes serve and both tokens as written, and nothing else from the file" || fail "its shell passes serve and both tokens as written, and nothing else from the file" "$got"
got=$(python3 -c 'import json,subprocess,sys; a=json.load(sys.stdin)["ProgramArguments"]; a[3:]=sys.argv[1:]; r=subprocess.run(a,capture_output=True,text=True); print("%d:%s" % (r.returncode, r.stdout.strip()))' "$B/no-such-env" "$B/bridge" <<<"$bjson")
[ "$got" = 1: ] && pass "with no token file it exits without starting the bridge" || fail "with no token file it exits without starting the bridge" "$got"
rm -rf "$B"
bscript=$(cz --override-data "$BRIDGE" execute-template <"$REPO/home/.chezmoiscripts/run_after_61-hermes.sh.tmpl")
grep -q '^  render "$state/morwen-bridge.env" bridge_changed' <<<"$bscript" \
  && grep -qx 'MORWEN_BRIDGE_TOKEN=op://Hermes/Morwen/bridge-token' <<<"$bscript" \
  && grep -qx 'MORWEN_BRIDGE_BEEPER_TOKEN=op://Hermes/Morwen/beeper-token' <<<"$bscript" \
  && pass "renders both tokens from the Hermes vault into the state folder" || fail "renders both tokens from the Hermes vault into the state folder"
grep -qF 'git+https://github.com/ctejada10/morwen@$bridge_commit#subdirectory=bridge' <<<"$bscript" \
  && grep -qx "bridge_commit='0123456789abcdef0123456789abcdef01234567'" <<<"$bscript" \
  && pass "installs the bridge from ctejada10/morwen at the pinned commit" || fail "installs the bridge from ctejada10/morwen at the pinned commit"
grep -q 'and tcp:8790 and this Mac' <<<"$bscript" && grep -q 'Full Disk Access to the Mac bridge' <<<"$bscript" \
  && pass "the checklist names the bridge's port and its Full Disk Access" || fail "the checklist names the bridge's port and its Full Disk Access"
bash -n <<<"$bscript" && pass "its apply script parses" || fail "its apply script parses"
out=$(cz --override-data '{"hermes":{"morwen":{"bridge":{"commit":"2c45af9"}}}}' execute-template <"$REPO/home/.chezmoiscripts/run_after_61-hermes.sh.tmpl" 2>&1)
grep -q 'full 40-character commit' <<<"$out" && pass "refuses a short commit pin" || fail "refuses a short commit pin" "$out"
grep -q 'morwen-bridge' <<<"$(cz --override-data "$BRIDGE" execute-template <"$REPO/home/.chezmoiscripts/run_after_59-launch-agents.sh.tmpl")" \
  && fail "the launch agents script leaves the bridge to the Hermes apply" || pass "the launch agents script leaves the bridge to the Hermes apply"
grep -q 'bridge-token\|beeper-token' "$REPO/home/.chezmoitemplates/hermes-secrets.op" \
  && fail "the bridge's tokens stay out of Hermes's .env" || pass "the bridge's tokens stay out of Hermes's .env"
# No token reaches a file chezmoi manages: only the apply script names the
# vault fields, and nothing else sets a bridge token.
leak=
while IFS= read -r f; do
  body=$(cz cat "$SANDBOX/home/$f" 2>/dev/null)
  grep -q -E 'MORWEN_BRIDGE_(BEEPER_)?TOKEN(=|</key>)' <<<"$body" && leak="$leak $f"
done < <(grep -i -E 'morwen|hermes|LaunchAgents' <<<"$list")
[ -z "$leak" ] && pass "no managed file sets a bridge token" || fail "no managed file sets a bridge token" "$leak"

section "the rivendell state script"
S=$(mktemp -d "${TMPDIR:-/tmp}/hermes-state.XXXXXX")
mkdir -p "$S/.hermes/scripts"
cp "$REPO/home/dot_local/share/dotfiles/hermes/rivendell/rivendell-state.py" "$S/.hermes/scripts/"
# Hermes runs it with its own interpreter, the payload on stdin, from the
# scripts folder. HOME points elsewhere: Hermes may remap a script's HOME.
post() { (cd "$S/.hermes/scripts" && HOME=$S/elsewhere python3 -I -B rivendell-state.py) 2>"$S/err"; }
statefile=$S/.hermes/rivendell/state.json
good='{"generated_at":"2026-11-21T08:00:00Z","records":[{"type":"deploy.applied","kind":"notify","urgent":false,"message":"ok","facts":{"sha":"abc1234"},"received_at":"2026-11-21T07:59:00Z"}],"services":[{"service":"radarr","stack":"arr","up":true,"checked_at":"2026-11-21T07:58:00Z"}],"services_error":null}'
out=$(post <<<"$good"); code=$?
[ "$code" = 0 ] && [ "$out" = "[SILENT]" ] && pass "answers [SILENT] and exits 0, so no agent run starts" || fail "answers [SILENT] and exits 0, so no agent run starts" "$code: $out"
python3 -c 'import json,sys; assert json.load(open(sys.argv[1]))==json.loads(sys.argv[2])' "$statefile" "$good" 2>/dev/null \
  && pass "stores the snapshot as it came" || fail "stores the snapshot as it came" "$(cat "$statefile" 2>&1)"
perm=$(stat -c %a "$statefile" 2>/dev/null || stat -f %Lp "$statefile")
dperm=$(stat -c %a "$S/.hermes/rivendell" 2>/dev/null || stat -f %Lp "$S/.hermes/rivendell")
[ "$perm" = 600 ] && [ "$dperm" = 700 ] && pass "keeps it private: file 600, folder 700" || fail "keeps it private: file 600, folder 700" "$perm $dperm"
[ ! -e "$S/elsewhere" ] && pass "writes beside its scripts folder, whatever HOME is" || fail "writes beside its scripts folder, whatever HOME is"
newer=$(sed 's/08:00:00Z/08:05:00Z/' <<<"$good")
post <<<"$newer" >/dev/null
grep -q '08:05:00Z' "$statefile" && pass "the latest snapshot replaces the last" || fail "the latest snapshot replaces the last"
before=$(cksum <"$statefile")
for bad in 'not json' '[1,2]' '{"records":[]}' '{"generated_at":"x","records":{}}' '{"generated_at":5,"records":[]}'; do
  out=$(post <<<"$bad"); code=$?
  [ "$code" = 0 ] && [ "$out" = "[SILENT]" ] && [ "$before" = "$(cksum <"$statefile")" ] && [ -s "$S/err" ] \
    && pass "drops $bad, keeps the last snapshot and logs why" || fail "drops $bad, keeps the last snapshot and logs why" "$code: $out: $(cat "$S/err")"
done
older=$(sed 's/08:00:00Z/07:00:00Z/' <<<"$good")
out=$(post <<<"$older")
[ "$out" = "[SILENT]" ] && grep -q '08:05:00Z' "$statefile" && pass "an older snapshot never replaces a newer one" || fail "an older snapshot never replaces a newer one" "$(cat "$statefile")"
big=$(python3 -c 'import json; print(json.dumps({"generated_at":"2026-11-21T09:00:00Z","records":[{"message":"x"*300000}]}))')
out=$(post <<<"$big"); code=$?
[ "$code" = 0 ] && [ "$out" = "[SILENT]" ] && grep -q '08:05:00Z' "$statefile" && pass "drops a snapshot over 256 KiB" || fail "drops a snapshot over 256 KiB" "$code: $out"
wide=$(python3 -c 'import json; print(json.dumps({"generated_at":"2026-11-21T09:00:00Z","records":[{"message":"\u20ac"*100000}]}, ensure_ascii=False))')
out=$(post <<<"$wide"); code=$?
[ "$code" = 0 ] && [ "$out" = "[SILENT]" ] && grep -q '08:05:00Z' "$statefile" && pass "counts the 256 KiB in bytes, not characters" || fail "counts the 256 KiB in bytes, not characters" "$code: $out"
emoji=$(python3 -c 'import json; print(json.dumps({"generated_at":"2026-11-21T09:30:00Z","records":[{"message":"\U0001F600"*50000}]}, ensure_ascii=False))')
out=$(post <<<"$emoji"); code=$?
size=$(wc -c <"$statefile" | tr -d ' ')
[ "$code" = 0 ] && grep -q '09:30:00Z' "$statefile" && [ "$size" -le 262144 ] && pass "a snapshot under 256 KiB stays under it on disk" || fail "a snapshot under 256 KiB stays under it on disk" "$code: $size bytes"
before=$(cksum <"$statefile")
out=$(post <<<'{"generated_at":"2026-11-21T10:00:00Z","records":[{"message":"\ud800"}]}'); code=$?
[ "$code" = 0 ] && [ "$out" = "[SILENT]" ] && [ "$before" = "$(cksum <"$statefile")" ] && [ -s "$S/err" ] && pass "drops text no UTF-8 file can hold, keeps the last snapshot" || fail "drops text no UTF-8 file can hold, keeps the last snapshot" "$code: $out: $(cat "$S/err")"
deep=$(python3 -c 'print("[" * 100000)')
out=$(post <<<"$deep"); code=$?
[ "$code" = 0 ] && [ "$out" = "[SILENT]" ] && pass "drops JSON nested too deep, still [SILENT]" || fail "drops JSON nested too deep, still [SILENT]" "$code: $out"
[ "$(ls -A "$S/.hermes/rivendell")" = state.json ] && pass "leaves no temp file" || fail "leaves no temp file" "$(ls -A "$S/.hermes/rivendell")"
rm -rf "$S"

section "role agent-mini, switches on"
script=$REPO/home/.chezmoiscripts/run_after_61-hermes.sh.tmpl
on=$(cz --override-data "$ON" execute-template <"$REPO/home/dot_local/share/dotfiles/hermes/config.json.tmpl")
python3 -c '
import json,sys
d=json.load(sys.stdin)
assert len(d["command_allowlist"])==5 and all(e.startswith("mcp:hurin_act/") for e in d["command_allowlist"])
assert d["mcp_servers.hurin_read"]["trust"]=="full" and d["mcp_servers.hurin_act"]["trust"]=="untrusted"
assert d["mcp_servers.hurin_act"]["url"]=="http://dor-lomin.test:8000/mcp/act"
assert d["platforms.webhook"]["extra"]["host"]=="100.64.0.1"
assert "s3" not in json.dumps(d) and "${HURIN_MCP_ACT_TOKEN}" in json.dumps(d)
' <<<"$on" && pass "config has the five allowlist entries, both servers and the bound route" || fail "config has the five allowlist entries, both servers and the bound route" "$on"
python3 -c 'import json,sys; assert json.load(sys.stdin)["tools.connectors.enabled"] is False' <<<"$on" && pass "config turns off hosted connectors" || fail "config turns off hosted connectors" "$on"
for t in "$script" "$REPO/home/dot_local/bin/executable_hermes-health.tmpl" "$REPO/home/.chezmoiscripts/run_after_59-launch-agents.sh.tmpl"; do
  for data in '{}' "$ON" "$RIV" "$BOTH"; do
    cz --override-data "$data" execute-template <"$t" | bash -n && pass "$(basename "$t") parses" || fail "$(basename "$t") parses"
  done
done
plist=$(cz --override-data "$ON" execute-template <"$REPO/home/private_Library/LaunchAgents/com.carlosetejada.hurin-bridge.plist.tmpl")
plutil -lint - <<<"$plist" >/dev/null && pass "the bridge plist is valid" || fail "the bridge plist is valid"

section "hermes-health counts gateways"
H=$(mktemp -d "${TMPDIR:-/tmp}/hermes-health.XXXXXX")
mkdir -p "$H/.local/bin"
cz execute-template <"$REPO/home/dot_local/bin/executable_hermes-health.tmpl" >"$H/health"
printf '#!/bin/bash\necho "Hermes Agent v0.22.5"\n' >"$H/.local/bin/hermes"
printf '#!/bin/bash\ncut -d" " -f1 "%s/procs"\n' "$H" >"$H/.local/bin/pgrep"
printf '#!/bin/bash\nawk -v p="$4" '"'"'$1==p {print $2}'"'"' "%s/procs"\n' "$H" >"$H/.local/bin/ps"
chmod +x "$H/.local/bin/"*
# launchd starts a wrapper, which starts Hermes's launcher, which starts the gateway.
printf '10 1\n11 10\n12 11\n' >"$H/procs"
out=$(HOME=$H bash "$H/health" 2>&1)
grep -q 'ok    one gateway service' <<<"$out" && pass "a wrapper chain is one gateway" || fail "a wrapper chain is one gateway" "$out"
printf '10 1\n11 10\n12 11\n20 1\n21 20\n' >"$H/procs"
out=$(HOME=$H bash "$H/health" 2>&1)
grep -q 'FAIL  2 gateway services' <<<"$out" && pass "two chains are two gateways" || fail "two chains are two gateways" "$out"
printf '#!/bin/bash\nexit 44\n' >"$H/.local/bin/security"
printf '#!/bin/bash\necho called >>"%s/op-called"\n' "$H" >"$H/.local/bin/op"
chmod +x "$H/.local/bin/"*
out=$(HOME=$H bash "$H/health" 2>&1)
grep -q "FAIL  1Password's token is in the login keychain" <<<"$out" && pass "names a missing keychain token" || fail "names a missing keychain token" "$out"
[ -e "$H/op-called" ] && fail "and never runs op without it, which would ask to add an account" || pass "and never runs op without it, which would ask to add an account"
rm -rf "$H"

section "the apply script"
F=$(mktemp -d "${TMPDIR:-/tmp}/hermes-apply.XXXXXX")
mkdir -p "$F/home/.hermes/skills/x" "$F/home/.local/bin" "$F/home/.local/share/dotfiles/hermes" "$F/stub" "$F/cfg"
printf 'model: x\n' >"$F/home/.hermes/config.yaml"
printf 'OWN=mine\n' >"$F/home/.hermes/.env"
cp "$sync" "$F/home/.local/bin/hermes-config-sync"; chmod +x "$F/home/.local/bin/hermes-config-sync"
cp "$REPO/home/dot_local/share/dotfiles/hermes/SKILL.md" "$REPO/home/dot_local/share/dotfiles/hermes/storage-watch.sh" "$F/home/.local/share/dotfiles/hermes/"
mkdir -p "$F/home/.local/share/dotfiles/hermes/storage-watch" "$F/home/.local/share/dotfiles/hermes/morwen"
cp "$REPO/home/dot_local/share/dotfiles/hermes/storage-watch/SKILL.md" "$F/home/.local/share/dotfiles/hermes/storage-watch/"
cp "$REPO/home/dot_local/share/dotfiles/hermes/morwen/SKILL.md" "$F/home/.local/share/dotfiles/hermes/morwen/"
# chezmoi has staged tilde's plist for the bridge, and the bridge made by hand,
# under the same label and path, is running from a venv uv made for 3.14,
# through uv's minor-version folder.
mkdir -p "$F/home/Library/LaunchAgents"
bridge_plist=$F/home/Library/LaunchAgents/com.carlosetejada.morwen-bridge.plist
echo "tilde plist" >"$F/home/.local/share/dotfiles/hermes/morwen-bridge.plist"
echo "hand-made plist" >"$bridge_plist"
touch "$F/bridge-loaded"
bvenv=$F/home/.local/share/morwen-bridge/venv
mkdir -p "$bvenv/bin" "$F/py/cpython-3.14-macos-aarch64-none/bin"
touch "$F/py/cpython-3.14-macos-aarch64-none/bin/python3.14"; chmod +x "$F/py/cpython-3.14-macos-aarch64-none/bin/python3.14"
ln -s "$F/py/cpython-3.14-macos-aarch64-none/bin/python3.14" "$bvenv/bin/python"
printf 'home = %s\nversion_info = 3.14\n' "$F/py/cpython-3.14-macos-aarch64-none/bin" >"$bvenv/pyvenv.cfg"
printf '{"approvals.mode":"smart"}\n' >"$F/home/.local/share/dotfiles/hermes/config.json"
cat >"$F/home/.local/bin/hermes" <<EOF
#!/bin/bash
case "\$1 \$2" in
  "--version "*) echo "Hermes Agent v\$(cat "$F/version") (x)" ;;
  "config get") if [ -f "$F/cfg/\$3" ]; then cat "$F/cfg/\$3"; else echo "Config key not set: \$3"; exit 1; fi ;;
  "config set") [ -e "$F/set-fails" ] && exit 1; echo "\$4" >"$F/cfg/\$3" ;;
  "config unset") rm -f "$F/cfg/\$3" ;;
  "gateway restart") [ -e "$F/restart-fails" ] && exit 1; echo restart >>"$F/restarts" ;;
  "webhook remove") echo "\$3" >>"$F/webhook-removes"; [ -e "$F/remove-fails" ] && exit 1
    python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d.pop(sys.argv[2],None); json.dump(d,open(p,"w"))' "$F/home/.hermes/webhook_subscriptions.json" "\$3" ;;
esac
EOF
chmod +x "$F/home/.local/bin/hermes"
# Like the real op: a template on stdin must come through a pipe, and a
# heredoc in macOS's bash 3.2 is a file.
# The bridge's template gets its two tokens, the bridge's own from
# $F/bridge-token, 37 characters unless a case says; any other gets TOKEN,
# SAY_SECRET while $F/say-secret exists, and RIVENDELL_WEBHOOK_SECRET, the
# text of $F/riv-secret, while that exists.
printf 's3cret-0123456789abcdef0123456789abcd' >"$F/bridge-token"
printf '#!/bin/sh\n[ -p /dev/stdin ] || { echo "expected data on stdin but none found" >&2; exit 1; }\ncase $(cat) in\n  *bridge-token*) printf "MORWEN_BRIDGE_TOKEN=%%s\\nMORWEN_BRIDGE_BEEPER_TOKEN=s3cret\\n" "$(cat "%s/bridge-token")" >"$4" ;;\n  *) printf "TOKEN=s3cret\\n" >"$4"; [ ! -e "%s/say-secret" ] || printf "SAY_SECRET=s3cret-say\\n" >>"$4"\n    [ ! -e "%s/riv-secret" ] || printf "RIVENDELL_WEBHOOK_SECRET=%%s\\n" "$(cat "%s/riv-secret")" >>"$4" ;;\nesac\n' "$F" "$F" "$F" "$F" >"$F/stub/op"
printf '#!/bin/sh\necho token\n' >"$F/stub/security"
# A stand-in launchctl: records each call. The bridge is loaded while
# $F/bridge-loaded exists, and there is a login session while $F/no-session
# doesn't. A kickstart fails while $F/kickstart-fails exists, a bootout while
# $F/bootout-fails does, a bootstrap of tilde's plist while $F/bootstrap-fails
# does and any bootstrap while $F/bootstrap-fails-all does.
cat >"$F/stub/launchctl" <<EOF
#!/bin/sh
echo "\$*" >>"$F/launchctl"
case "\$1 \$2" in
  "print "*/com.carlosetejada.morwen-bridge) [ -e "$F/bridge-loaded" ] ;;
  "print gui/"*) [ ! -e "$F/no-session" ] ;;
  "bootout "*/com.carlosetejada.morwen-bridge) [ ! -e "$F/bootout-fails" ] && rm -f "$F/bridge-loaded" ;;
  "bootstrap "*) [ -e "$F/bootstrap-fails-all" ] && exit 5; [ -e "$F/bootstrap-fails" ] && grep -q tilde "\$3" && exit 5; touch "$F/bridge-loaded" ;;
  "kickstart "*) [ ! -e "$F/kickstart-fails" ] ;;
esac
EOF
# A stand-in curl: records each call, and answers 401, as the bridge does with
# no token, while the bridge is loaded, unless it runs tilde's plist while
# $F/serve-fails exists. A stand-in sleep returns at once.
cat >"$F/stub/curl" <<EOF
#!/bin/sh
for a; do url=\$a; done
echo "\$url" >>"$F/curl"
if [ -e "$F/bridge-loaded" ] && ! { [ -e "$F/serve-fails" ] && grep -q tilde "$bridge_plist"; }; then printf 401; else printf 000; exit 7; fi
EOF
printf '#!/bin/sh\nexit 0\n' >"$F/stub/sleep"
# A stand-in uv: records each call, finds Python 3.14.9, makes a venv whose
# python links to it and whose pyvenv.cfg names it, and fails while
# $F/uv-fails exists.
mkdir -p "$F/py/cpython-3.14.9/bin" "$F/py/cpython-3.14.10/bin"
touch "$F/py/cpython-3.14.9/bin/python3.14" "$F/py/cpython-3.14.10/bin/python3.14"
chmod +x "$F"/py/*/bin/python3.14
py9=$(realpath "$F/py/cpython-3.14.9/bin/python3.14")
printf '#!/bin/sh\necho "$*" >>"%s/uv"\n[ -e "%s/uv-fails" ] && exit 1\n[ "$1 $2" = "python find" ] && echo 3.14.9\nif [ "$1" = venv ]; then for a; do d=$a; done; mkdir -p "$d/bin" && ln -s "%s" "$d/bin/python" && printf "home = %s\\nversion_info = 3.14.9\\n" >"$d/pyvenv.cfg"; fi\nexit 0\n' "$F" "$F" "$py9" "$(dirname "$py9")" >"$F/stub/uv"
printf '#!/bin/sh\nprintf " sleep 0 (sleep prevented by sharingd, powerd)\\n disksleep 0\\n womp 1\\n autorestart 1\\n powernap 1\\n"\n' >"$F/stub/pmset"
printf '#!/bin/sh\n[ "$1" = -n ] && shift\n[ "$1" = true ] && exit 0\necho "$*" >>"%s/root"\n' "$F" >"$F/stub/sudo"
chmod +x "$F"/stub/*
rendered=$F/apply.sh
cz --override-data '{"hermes":{"secrets":{"enabled":true},"rivendell":{"enabled":false}}}' execute-template <"$script" >"$rendered"
apply() { HOME="$F/home" PATH="$F/stub:$PATH" bash "$rendered" </dev/null 2>&1; }
state=$F/home/.local/state/dotfiles/hermes
# The bridge's address is the mini's real one, so a curl that isn't the
# stand-in would reach the real bridge: no apply runs unless each stand-in wins
# in a new bash, as the apply runs.
for c in curl launchctl op security uv sleep pmset sudo; do
  [ "$(PATH="$F/stub:$PATH" bash -c 'command -v "$1"' _ "$c")" = "$F/stub/$c" ] || { fail "the stand-in $c comes first on the apply's PATH"; rm -rf "$F"; cleanup_sandbox; summary; exit 1; }
done

printf '0.0.1' >"$F/version"
out=$(apply); code=$?
[ "$code" = 1 ] && grep -q 'tilde pins' <<<"$out" && [ ! -d "$state" ] && [ ! -f "$F/restarts" ] \
  && pass "a version off the pin stops before touching anything" || fail "a version off the pin stops before touching anything" "$code: $out"

printf '%s' "$(sed -n 's/^  version: "\(.*\)"$/\1/p' "$REPO/home/.chezmoidata/hermes.yaml")" >"$F/version"
out=$(apply); code=$?
[ "$code" = 0 ] && pass "applies" || fail "applies" "$out"
grep -q s3cret <<<"$out" && fail "never prints a secret" "$out" || pass "never prints a secret"
ls -d "$state"/backup-*/skills/x >/dev/null 2>&1 && ls "$state"/backup-*/config.yaml >/dev/null 2>&1 \
  && pass "backs up config and skills" || fail "backs up config and skills"
grep -q '^TOKEN=s3cret$' "$F/home/.hermes/.env" && grep -q '^OWN=mine$' "$F/home/.hermes/.env" \
  && pass "renders into the marked block" || fail "renders into the marked block"
grep -q '^-a powernap 0$\|pmset -a powernap 0' "$F/root" && pass "sets only the pmset value that differs" || fail "sets only the pmset value that differs" "$(cat "$F/root" 2>/dev/null)"
[ "$(grep -c pmset "$F/root")" = 1 ] && pass "touches no other pmset value" || fail "touches no other pmset value"
[ "$(grep -c restart "$F/restarts")" = 1 ] && pass "restarts the gateway after a change" || fail "restarts the gateway after a change"
cmp -s "$REPO/home/dot_local/share/dotfiles/hermes/storage-watch.sh" "$F/home/.hermes/scripts/storage-watch.sh" \
  && pass "installs the storage script where Hermes's cron runs scripts" || fail "installs the storage script where Hermes's cron runs scripts"
cmp -s "$REPO/home/dot_local/share/dotfiles/hermes/storage-watch/SKILL.md" "$F/home/.hermes/skills/mini/storage-watch/SKILL.md" \
  && pass "and its skill" || fail "and its skill"
grep -q 'updated the storage script' <<<"$out" && grep -q 'updated the storage skill' <<<"$out" \
  && pass "and says so" || fail "and says so" "$out"

# The data turns the bridge on, so the first apply installed it.
pin=$(sed -n 's/^      commit: "\(.*\)"$/\1/p' "$REPO/home/.chezmoidata/hermes.yaml")
# A venv made for the patch release links that release, not uv's minor-version
# folder, which moves to each new patch and would void Full Disk Access.
grep -q '^venv --quiet --python 3.14.9 '"$F/home/.local/share/morwen-bridge/venv"'$' "$F/uv" \
  && grep -qF "pip install --quiet --python $F/home/.local/share/morwen-bridge/venv/bin/python --reinstall-package morwen-bridge morwen-bridge @ git+https://github.com/ctejada10/morwen@$pin#subdirectory=bridge" "$F/uv" \
  && pass "the bridge goes into its own venv from the pinned commit" || fail "the bridge goes into its own venv from the pinned commit" "$(cat "$F/uv" 2>/dev/null)"
[ "$(cat "$state/morwen-bridge-commit")" = "$pin" ] && pass "and the pin is recorded" || fail "and the pin is recorded"
grep -q '^MORWEN_BRIDGE_TOKEN=s3cret-' "$state/morwen-bridge.env" && pass "its tokens are rendered into the state folder" || fail "its tokens are rendered into the state folder"
perm=$(stat -c %a "$state/morwen-bridge.env" 2>/dev/null || stat -f %Lp "$state/morwen-bridge.env")
[ "$perm" = 600 ] && pass "in a 600 file" || fail "in a 600 file" "$perm"
[ "$(grep -E '^(bootout|bootstrap|kickstart)' "$F/launchctl" | sed 's/[0-9][0-9]*/N/')" = "$(printf 'bootout gui/N/com.carlosetejada.morwen-bridge\nbootstrap gui/N %s' "$bridge_plist")" ] \
  && [ "$(cat "$bridge_plist")" = "tilde plist" ] && [ -e "$state/morwen-bridge-loaded" ] \
  && pass "and the bridge made by hand is replaced by a load of tilde's plist" || fail "and the bridge made by hand is replaced by a load of tilde's plist" "$(cat "$F/launchctl")"
[ "$(cat "$state/morwen-bridge.plist.before-tilde")" = "hand-made plist" ] && [ ! -e "$state/morwen-bridge.plist.prev" ] \
  && pass "which stays in the state folder" || fail "which stays in the state folder" "$(ls "$state")"
# The venv made for 3.14 was made again for the patch release.
grep -q '^version_info = 3.14.9$' "$bvenv/pyvenv.cfg" && [ ! -e "$bvenv.old" ] && grep -q "making the Mac bridge's venv again" <<<"$out" \
  && pass "a venv made for the minor version is made again for the patch release" || fail "a venv made for the minor version is made again for the patch release" "$(cat "$bvenv/pyvenv.cfg")"
[ "$(cat "$state/morwen-bridge-python")" = "$py9" ] && pass "the real file of the venv's python is recorded" || fail "the real file of the venv's python is recorded"
grep -qF "Full Disk Access to the Mac bridge's Python, $py9" <<<"$out" \
  && pass "the checklist asks for Full Disk Access for the venv's Python" || fail "the checklist asks for Full Disk Access for the venv's Python" "$out"

before=$(cd "$F/home/.hermes" && cat .env config.yaml | cksum)
backups=$(ls -d "$state"/backup-* | wc -l)
apply >/dev/null
[ "$(grep -c restart "$F/restarts")" = 1 ] && pass "a second run doesn't restart the gateway" || fail "a second run doesn't restart the gateway"
[ "$before" = "$(cd "$F/home/.hermes" && cat .env config.yaml | cksum)" ] && pass "a second run changes nothing" || fail "a second run changes nothing"
[ "$backups" = "$(ls -d "$state"/backup-* | wc -l)" ] && pass "backs up only once" || fail "backs up only once"
[ "$(grep -c 'pip install' "$F/uv")" = 1 ] && [ "$(grep -c -E '^(bootout|bootstrap|kickstart)' "$F/launchctl")" = 2 ] \
  && pass "a second run neither reinstalls nor restarts the bridge" || fail "a second run neither reinstalls nor restarts the bridge"
printf 'old\n' >"$state/morwen-bridge-commit"
touch "$F/uv-fails"
out=$(apply)
grep -q "couldn't install the Mac bridge" <<<"$out" && [ "$(cat "$state/morwen-bridge-commit")" = old ] \
  && [ "$(grep -c -E '^(bootout|bootstrap|kickstart)' "$F/launchctl")" = 2 ] && [ -e "$F/bridge-loaded" ] \
  && pass "a failed install warns, keeps the old pin and doesn't restart the bridge" || fail "a failed install warns, keeps the old pin and doesn't restart the bridge" "$out"
rm -f "$F/uv-fails"
apply >/dev/null
[ "$(cat "$state/morwen-bridge-commit")" = "$pin" ] && [ "$(grep -c 'pip install' "$F/uv")" = 3 ] \
  && [ "$(grep -c '^venv' "$F/uv")" = 1 ] && [ "$(grep -c '^kickstart -k gui/[0-9]*/com.carlosetejada.morwen-bridge$' "$F/launchctl")" = 1 ] \
  && [ "$(grep -c -E '^(bootout|bootstrap)' "$F/launchctl")" = 2 ] \
  && pass "a new pin reinstalls into the same venv and restarts the bridge" || fail "a new pin reinstalls into the same venv and restarts the bridge" "$(cat "$F/uv" "$F/launchctl")"
ls "$state"/render.* >/dev/null 2>&1 && fail "leaves no rendered temp file" || pass "leaves no rendered temp file"
# A restart launchd refuses stays pending, so the next apply, with nothing new
# to install or render, still restarts the bridge.
printf 'old\n' >"$state/morwen-bridge-commit"
touch "$F/kickstart-fails"
out=$(apply); code=$?
[ "$code" = 1 ] && grep -q "couldn't restart the Mac bridge" <<<"$out" && [ -e "$state/morwen-bridge-restart" ] \
  && pass "a refused restart warns, stays pending and fails the apply" || fail "a refused restart warns, stays pending and fails the apply" "$code: $out"
rm -f "$F/kickstart-fails"
kicks=$(grep -c '^kickstart' "$F/launchctl")
out=$(apply)
[ "$(grep -c '^kickstart' "$F/launchctl")" = $((kicks + 1)) ] && [ ! -e "$state/morwen-bridge-restart" ] && grep -q 'restarted the Mac bridge' <<<"$out" \
  && pass "the next apply restarts it, though nothing changed" || fail "the next apply restarts it, though nothing changed" "$out"
apply >/dev/null
[ "$(grep -c '^kickstart' "$F/launchctl")" = $((kicks + 1)) ] && pass "and the one after doesn't" || fail "and the one after doesn't"
# A restarted bridge that never answers on /health keeps its restart pending
# and fails the apply, so the next apply restarts it and asks again.
printf 'old\n' >"$state/morwen-bridge-commit"
touch "$F/serve-fails"
kicks=$(grep -c '^kickstart' "$F/launchctl")
out=$(apply); code=$?
rm -f "$F/serve-fails"
[ "$code" = 1 ] && [ -e "$state/morwen-bridge-restart" ] && [ "$(grep -c '^kickstart' "$F/launchctl")" = $((kicks + 1)) ] \
  && grep -q "didn't answer on .* within 30 seconds of its restart" <<<"$out" \
  && pass "a restarted bridge that never answers keeps the restart pending and fails the apply" \
  || fail "a restarted bridge that never answers keeps the restart pending and fails the apply" "$code: $out"
out=$(apply); code=$?
[ "$code" = 0 ] && [ ! -e "$state/morwen-bridge-restart" ] && [ "$(grep -c '^kickstart' "$F/launchctl")" = $((kicks + 2)) ] \
  && grep -q "restarted the Mac bridge, and it answers" <<<"$out" \
  && pass "and the next apply restarts it again and clears it once it answers" \
  || fail "and the next apply restarts it again and clears it once it answers" "$code: $out"
# The first install, or the first render of its tokens, failing: the bridge
# made by hand and its plist stay, since tilde's would start nothing.
rm -f "$state/morwen-bridge-commit"
echo "hand-made plist" >"$bridge_plist"
touch "$F/uv-fails"
loads=$(grep -c -E '^(bootout|bootstrap|kickstart)' "$F/launchctl")
out=$(apply); code=$?
[ "$code" = 1 ] && [ "$(grep -c -E '^(bootout|bootstrap|kickstart)' "$F/launchctl")" = "$loads" ] && [ -e "$F/bridge-loaded" ] \
  && [ "$(cat "$bridge_plist")" = "hand-made plist" ] && grep -q "the bridge already running and its plist were left alone" <<<"$out" \
  && pass "a failed first install never boots out the bridge already running or replaces its plist, and fails the apply" \
  || fail "a failed first install never boots out the bridge already running or replaces its plist, and fails the apply" "$code: $out"
rm -f "$F/uv-fails" "$state/morwen-bridge.env"
mv "$F/stub/op" "$F/stub/op.ok"
printf '#!/bin/sh\necho "op says no" >&2; exit 1\n' >"$F/stub/op"; chmod +x "$F/stub/op"
out=$(apply)
mv "$F/stub/op.ok" "$F/stub/op"
[ "$(cat "$state/morwen-bridge-commit")" = "$pin" ] && [ "$(grep -c -E '^(bootout|bootstrap|kickstart)' "$F/launchctl")" = "$loads" ] \
  && [ -e "$F/bridge-loaded" ] && [ "$(cat "$bridge_plist")" = "hand-made plist" ] \
  && pass "nor does an install whose tokens weren't rendered" || fail "nor does an install whose tokens weren't rendered" "$out"
# The pinned bridge refuses a token under 32 characters, so tilde's plist
# would start a bridge that exits at once.
printf 'short-token' >"$F/bridge-token"
out=$(apply); code=$?
[ "$code" = 1 ] && [ "$(grep -c -E '^(bootout|bootstrap|kickstart)' "$F/launchctl")" = "$loads" ] && [ "$(cat "$bridge_plist")" = "hand-made plist" ] \
  && grep -q "at least 32 characters, aren't in place" <<<"$out" \
  && pass "nor does a bridge token under 32 characters, which fails the apply" || fail "nor does a bridge token under 32 characters, which fails the apply" "$code: $out"
printf 's3cret-0123456789abcdef0123456789abcd' >"$F/bridge-token"
# launchd refusing tilde's plist: the one before it goes back and is loaded
# again, so the bridge made by hand keeps running.
touch "$F/bootstrap-fails"
out=$(apply); code=$?
rm -f "$F/bootstrap-fails"
[ "$(grep -E '^(bootout|bootstrap)' "$F/launchctl" | tail -n 3 | sed 's/[0-9][0-9]*/N/' | cut -d' ' -f1,2)" = "$(printf 'bootout gui/N/com.carlosetejada.morwen-bridge\nbootstrap gui/N\nbootstrap gui/N')" ] \
  && [ "$(cat "$bridge_plist")" = "hand-made plist" ] && [ -e "$F/bridge-loaded" ] && [ ! -e "$state/morwen-bridge.plist.prev" ] \
  && grep -q "the one before it was put back and loaded" <<<"$out" \
  && pass "a plist launchd refuses puts the one before it back and loads it" || fail "a plist launchd refuses puts the one before it back and loads it" "$code: $out: $(tail -n 4 "$F/launchctl")"
loads=$(grep -c -E '^(bootout|bootstrap)' "$F/launchctl")
out=$(apply)
[ "$(cat "$bridge_plist")" = "tilde plist" ] && [ "$(grep -c -E '^(bootout|bootstrap)' "$F/launchctl")" = $((loads + 2)) ] \
  && [ "$(cat "$state/morwen-bridge.plist.before-tilde")" = "hand-made plist" ] && [ ! -e "$state/morwen-bridge-restart" ] \
  && pass "once all of it is in place, the apply replaces the running bridge" || fail "once all of it is in place, the apply replaces the running bridge" "$out: $(tail -n 4 "$F/launchctl")"
# launchd refusing tilde's plist and then the one put back: that one stays in
# place, never deleted, and was copied to the state folder before anything
# changed.
echo "hand-made plist" >"$bridge_plist"
rm -f "$state/morwen-bridge.plist.before-tilde"
touch "$F/bootstrap-fails-all"
out=$(apply); code=$?
rm -f "$F/bootstrap-fails-all"
[ "$code" = 1 ] && [ "$(cat "$bridge_plist")" = "hand-made plist" ] && [ "$(cat "$state/morwen-bridge.plist.before-tilde")" = "hand-made plist" ] \
  && [ ! -e "$state/morwen-bridge.plist.prev" ] && grep -q "nor the one before it" <<<"$out" \
  && pass "a plist put back that launchd refuses too stays in place and in the state folder" \
  || fail "a plist put back that launchd refuses too stays in place and in the state folder" "$code: $out: $(ls "$state")"
out=$(apply); code=$?
[ "$code" = 0 ] && [ "$(cat "$bridge_plist")" = "tilde plist" ] && [ -e "$F/bridge-loaded" ] \
  && pass "and the next apply loads tilde's" || fail "and the next apply loads tilde's" "$code: $out"
# A bridge that loads but never answers on /health: the plist and the venv
# before it go back, and the one before it is loaded again.
printf 'home = %s\nversion_info = 3.14\n' "$F/py/cpython-3.14-macos-aarch64-none/bin" >"$bvenv/pyvenv.cfg"
link=$(readlink "$bvenv/bin/python")
echo "hand-made plist" >"$bridge_plist"
rm -f "$state/morwen-bridge-loaded"
touch "$F/serve-fails"
calls=$(wc -l <"$F/launchctl")
out=$(apply); code=$?
[ "$code" = 1 ] && [ "$(cat "$bridge_plist")" = "hand-made plist" ] && [ -e "$F/bridge-loaded" ] \
  && [ "$(tail -n +"$((calls + 1))" "$F/launchctl" | grep -E '^(bootout|bootstrap)' | cut -d' ' -f1 | tr '\n' ' ')" = "bootout bootstrap bootout bootstrap " ] \
  && [ "$(readlink "$bvenv/bin/python")" = "$link" ] && grep -q '^version_info = 3.14$' "$bvenv/pyvenv.cfg" && [ ! -e "$bvenv.old" ] \
  && [ ! -e "$state/morwen-bridge-loaded" ] && [ ! -e "$state/morwen-bridge-commit" ] \
  && grep -qF "didn't answer on http://100.114.36.11:8790/health within 30 seconds, so the one before it was put back and loaded" <<<"$out" \
  && pass "a bridge that never answers on /health puts back the plist and venv before it and loads them" \
  || fail "a bridge that never answers on /health puts back the plist and venv before it and loads them" "$code: $out: $(tail -n 6 "$F/launchctl")"
[ "$(grep -c . "$F/curl")" -gt 30 ] && ! grep -qv '^http://100.114.36.11:8790/health$' "$F/curl" \
  && pass "it asks the bridge's own address, for 30 seconds" || fail "it asks the bridge's own address, for 30 seconds" "$(sort "$F/curl" | uniq -c)"
rm -f "$F/serve-fails"
out=$(apply); code=$?
[ "$code" = 0 ] && [ "$(cat "$bridge_plist")" = "tilde plist" ] && grep -q '^version_info = 3.14.9$' "$bvenv/pyvenv.cfg" && [ ! -e "$bvenv.old" ] \
  && [ -e "$state/morwen-bridge-loaded" ] && grep -q "loaded the Morwen Mac bridge (always on), and it answers" <<<"$out" \
  && pass "and the next apply, with a bridge that answers, replaces both" || fail "and the next apply, with a bridge that answers, replaces both" "$code: $out"
# The venv set aside stays until the bridge in the new one answers, not just
# until the install: with no login session to load it in, it waits.
printf 'home = %s\nversion_info = 3.14\n' "$F/py/cpython-3.14-macos-aarch64-none/bin" >"$bvenv/pyvenv.cfg"
touch "$F/no-session"
out=$(apply); code=$?
rm -f "$F/no-session"
[ "$code" = 1 ] && [ -d "$bvenv.old" ] && grep -q '^version_info = 3.14.9$' "$bvenv/pyvenv.cfg" && grep -q "no login session to load the Mac bridge" <<<"$out" \
  && pass "an install with no session to load the bridge in keeps the venv set aside and fails the apply" \
  || fail "an install with no session to load the bridge in keeps the venv set aside and fails the apply" "$code: $out"
out=$(apply)
[ ! -e "$bvenv.old" ] && grep -q "restarted the Mac bridge, and it answers" <<<"$out" \
  && pass "and removes it once the restarted bridge answers" || fail "and removes it once the restarted bridge answers" "$out"
# A new uv Python under the venv's link moves the file Full Disk Access holds,
# so the checklist asks for the grant again.
touch "$state/done-morwen-bridge-fda"
apply >/dev/null
[ -e "$state/done-morwen-bridge-fda" ] && pass "the Full Disk Access step stays done while the Python stays put" || fail "the Full Disk Access step stays done while the Python stays put"
py10=$(realpath "$F/py/cpython-3.14.10/bin/python3.14")
ln -sf "$py10" "$F/home/.local/share/morwen-bridge/venv/bin/python"
out=$(apply)
[ ! -e "$state/done-morwen-bridge-fda" ] && [ "$(cat "$state/morwen-bridge-python")" = "$py10" ] \
  && grep -qF "Full Disk Access to the Mac bridge's Python, $py10" <<<"$out" \
  && pass "a Python that moved clears it and names the new file" || fail "a Python that moved clears it and names the new file" "$out"
# A venv to make again whose new copy can't hold the bridge is put back as it
# was, and the next apply makes it again.
printf 'home = %s\nversion_info = 3.14\n' "$F/py/cpython-3.14-macos-aarch64-none/bin" >"$bvenv/pyvenv.cfg"
link=$(readlink "$bvenv/bin/python")
touch "$F/uv-fails"
out=$(apply)
rm -f "$F/uv-fails"
[ "$(readlink "$bvenv/bin/python")" = "$link" ] && grep -q '^version_info = 3.14$' "$bvenv/pyvenv.cfg" && [ ! -e "$bvenv.old" ] \
  && grep -q "couldn't install the Mac bridge.*venv was left as it was" <<<"$out" \
  && pass "a venv made again that fails is put back as it was" || fail "a venv made again that fails is put back as it was" "$out"
apply >/dev/null
grep -q '^version_info = 3.14.9$' "$bvenv/pyvenv.cfg" && pass "and the next apply makes it again" || fail "and the next apply makes it again" "$(cat "$bvenv/pyvenv.cfg")"
# A cron script is read on every run, so only a new skill needs the gateway.
echo edited >>"$F/home/.hermes/scripts/storage-watch.sh"
apply >/dev/null
cmp -s "$REPO/home/dot_local/share/dotfiles/hermes/storage-watch.sh" "$F/home/.hermes/scripts/storage-watch.sh" \
  && [ "$(grep -c restart "$F/restarts")" = 1 ] \
  && pass "a changed storage script is put back without a restart" || fail "a changed storage script is put back without a restart"
echo edited >>"$F/home/.hermes/skills/mini/storage-watch/SKILL.md"
apply >/dev/null
cmp -s "$REPO/home/dot_local/share/dotfiles/hermes/storage-watch/SKILL.md" "$F/home/.hermes/skills/mini/storage-watch/SKILL.md" \
  && [ "$(grep -c restart "$F/restarts")" = 2 ] \
  && pass "a changed storage skill is put back with a restart" || fail "a changed storage skill is put back with a restart"
# A restart the gateway refuses stays pending, so the next apply restarts it
# though nothing changed.
echo edited >>"$F/home/.hermes/skills/mini/storage-watch/SKILL.md"
touch "$F/restart-fails"
out=$(apply); code=$?
rm -f "$F/restart-fails"
[ "$code" = 1 ] && grep -q "couldn't restart the Hermes gateway; the next apply tries again" <<<"$out" && [ -e "$state/gateway-restart" ] \
  && pass "a refused gateway restart warns, stays pending and fails the apply" \
  || fail "a refused gateway restart warns, stays pending and fails the apply" "$code: $out"
out=$(apply); code=$?
[ "$code" = 0 ] && [ "$(grep -c restart "$F/restarts")" = 3 ] && [ ! -e "$state/gateway-restart" ] \
  && pass "the next apply restarts the gateway, though nothing changed" || fail "the next apply restarts the gateway, though nothing changed" "$code: $out"
apply >/dev/null
[ "$(grep -c restart "$F/restarts")" = 3 ] && pass "and the one after doesn't" || fail "and the one after doesn't"
# bash reads a script as it runs, so a run of the old one must keep the old
# file: a hard link stands in for that run's open file.
for pair in scripts/storage-watch.sh=storage-watch.sh skills/mini/storage-watch/SKILL.md=storage-watch/SKILL.md; do
  f=$F/home/.hermes/${pair%%=*}
  echo edited >>"$f"
  ln -f "$f" "$F/running"
  apply >/dev/null
  cmp -s "$REPO/home/dot_local/share/dotfiles/hermes/${pair#*=}" "$f" && [ "$(tail -n 1 "$F/running")" = edited ] \
    && pass "a new ${pair#*=} replaces the old file, which a running job keeps" \
    || fail "a new ${pair#*=} replaces the old file, which a running job keeps"
done
rm -f "$F/running"
restarts=$(grep -c restart "$F/restarts")
dir=$F/home/.hermes/skills/mini/storage-watch
echo edited >>"$dir/SKILL.md"
chmod 500 "$dir"
out=$(apply)
chmod 700 "$dir"
grep -q "couldn't update the storage skill" <<<"$out" && ! grep -q 'updated the storage skill' <<<"$out" \
  && [ "$(tail -n 1 "$dir/SKILL.md")" = edited ] && [ "$(grep -c restart "$F/restarts")" = "$restarts" ] \
  && pass "a copy that fails warns, leaves the old file and doesn't restart" || fail "a copy that fails warns, leaves the old file and doesn't restart" "$out"
[ "$(ls -A "$dir")" = SKILL.md ] && [ "$(ls -A "$F/home/.hermes/scripts")" = storage-watch.sh ] \
  && pass "and leaves no temp file" || fail "and leaves no temp file" "$(ls -A "$dir" "$F/home/.hermes/scripts")"
apply >/dev/null
cmp -s "$REPO/home/dot_local/share/dotfiles/hermes/storage-watch/SKILL.md" "$dir/SKILL.md" \
  && pass "and the next apply puts it back" || fail "and the next apply puts it back"
mv "$F/stub/op" "$F/stub/op.ok"
printf '#!/bin/sh\necho "op says no" >&2; exit 1\n' >"$F/stub/op"; chmod +x "$F/stub/op"
before=$(cksum <"$F/home/.hermes/.env")
out=$(apply)
grep -q "couldn't render.*op says no" <<<"$out" && pass "shows op's error when it can't render" || fail "shows op's error when it can't render" "$out"
[ "$before" = "$(cksum <"$F/home/.hermes/.env")" ] && pass "leaves .env alone when op fails" || fail "leaves .env alone when op fails"
mv "$F/stub/op.ok" "$F/stub/op"
# Hermes keeps a ${VAR} it can't resolve as that text, so a route signed with
# it would take a key anyone can read in this repo. Until every reference has a
# value in .env, Hermes's config stays as it was.
cfgjson=$F/home/.local/share/dotfiles/hermes/config.json
cp "$cfgjson" "$F/config.saved"
printf '{"approvals.mode":"smart","r.secret":"${TOKEN}","m.headers":{"Authorization":"Bearer ${NEW_KEY}"}}\n' >"$cfgjson"
# A NEW_KEY= line inside another value's quotes, which Hermes never loads.
cp "$F/home/.hermes/.env" "$F/env.saved"
printf 'NOTE="first line\nNEW_KEY=k3y\nlast line"\n' >>"$F/home/.hermes/.env"
out=$(apply); code=$?
[ "$code" = 1 ] && [ ! -e "$F/cfg/r.secret" ] && [ ! -e "$F/cfg/m.headers" ] && grep -q "no value for NEW_KEY," <<<"$out" \
  && pass "a reference set only inside another value's quotes leaves the config alone" \
  || fail "a reference set only inside another value's quotes leaves the config alone" "$code: $out"
cp "$F/env.saved" "$F/home/.hermes/.env"
printf 'NEW_KEY=\n' >>"$F/home/.hermes/.env"
out=$(apply); code=$?
[ "$code" = 1 ] && [ ! -e "$F/cfg/r.secret" ] && [ ! -e "$F/cfg/m.headers" ] \
  && grep -q "no value for NEW_KEY, so Hermes's config was left as it was" <<<"$out" && ! grep -q 'TOKEN' <<<"$out" \
  && pass "a reference with no value, or an empty one, leaves the config alone and names only the variable" \
  || fail "a reference with no value, or an empty one, leaves the config alone and names only the variable" "$code: $out"
grep -q 'still to do by hand' <<<"$out" && pass "and the rest of the apply still runs" || fail "and the rest of the apply still runs" "$out"
sed -i '' 's/^NEW_KEY=$/NEW_KEY=k3y/' "$F/home/.hermes/.env"
out=$(apply); code=$?
[ "$code" = 0 ] && [ "$(cat "$F/cfg/r.secret")" = '${TOKEN}' ] && [ -e "$F/cfg/m.headers" ] && ! grep -q k3y <<<"$out" \
  && pass "with every reference set, the config is synced" || fail "with every reference set, the config is synced" "$code: $out"
cp "$F/config.saved" "$cfgjson"
# A block turned off: its secrets stay in .env until the sync has replaced the
# routes that name them, and a sync that fails before that restarts nothing,
# since Hermes would sign those routes with the reference's own text.
touch "$F/say-secret"
printf '{"approvals.mode":"smart","r.routes":{"say":{"secret":"${SAY_SECRET}"}}}\n' >"$cfgjson"
out=$(apply); code=$?
[ "$code" = 0 ] && grep -q '^SAY_SECRET=s3cret-say$' "$F/home/.hermes/.env" && grep -q SAY_SECRET "$F/cfg/r.routes" \
  || fail "a route that names SAY_SECRET is synced first" "$code: $out"
rm -f "$F/say-secret"
printf '{"approvals.mode":"smart","r.routes":{}}\n' >"$cfgjson"
restarts=$(grep -c restart "$F/restarts")
touch "$F/set-fails"
out=$(apply); code=$?
rm -f "$F/set-fails"
[ "$code" = 1 ] && grep -q '^SAY_SECRET=s3cret-say$' "$F/home/.hermes/.env" && grep -q SAY_SECRET "$F/cfg/r.routes" \
  && [ "$(grep -c restart "$F/restarts")" = "$restarts" ] && [ -e "$state/gateway-restart" ] \
  && grep -q "config isn't synced, so the gateway wasn't restarted" <<<"$out" \
  && pass "a sync that fails before replacing a route keeps the secret it names and restarts nothing" \
  || fail "a sync that fails before replacing a route keeps the secret it names and restarts nothing" "$code: $out"
out=$(apply); code=$?
[ "$code" = 0 ] && ! grep -q SAY_SECRET "$F/home/.hermes/.env" && [ "$(cat "$F/cfg/r.routes")" = "{}" ] \
  && [ "$(grep -c restart "$F/restarts")" = $((restarts + 1)) ] && [ ! -e "$state/gateway-restart" ] \
  && pass "the next apply replaces the route, then drops the secret and restarts the gateway" \
  || fail "the next apply replaces the route, then drops the secret and restarts the gateway" "$code: $out"
cp "$F/config.saved" "$cfgjson"
# A vault field emptied: the render gives Rivendell's working secret no value,
# so .env keeps the old one and Hermes's config is held until it has one again.
printf 'w0rking-riv' >"$F/riv-secret"
printf '{"approvals.mode":"smart","riv.secret":"${RIVENDELL_WEBHOOK_SECRET}"}\n' >"$cfgjson"
out=$(apply); code=$?
[ "$code" = 0 ] && grep -q '^RIVENDELL_WEBHOOK_SECRET=w0rking-riv$' "$F/home/.hermes/.env" && [ -e "$F/cfg/riv.secret" ] \
  || fail "Rivendell's secret is rendered and its route synced first" "$code: $out"
printf '   ' >"$F/riv-secret"
printf '{"approvals.mode":"smart","riv.secret":"${RIVENDELL_WEBHOOK_SECRET}","held.secret":"${RIVENDELL_WEBHOOK_SECRET}"}\n' >"$cfgjson"
out=$(apply); code=$?
[ "$code" = 1 ] && grep -q '^RIVENDELL_WEBHOOK_SECRET=w0rking-riv$' "$F/home/.hermes/.env" && [ ! -e "$F/cfg/held.secret" ] \
  && grep -q "RIVENDELL_WEBHOOK_SECRET" <<<"$out" && grep -q "Hermes's config was left as it was" <<<"$out" && ! grep -q w0rking <<<"$out" \
  && pass "a render that blanks a working secret leaves .env and Hermes's config as they were and fails the apply" \
  || fail "a render that blanks a working secret leaves .env and Hermes's config as they were and fails the apply" "$code: $out"
printf 'w0rking-riv' >"$F/riv-secret"
out=$(apply); code=$?
[ "$code" = 0 ] && [ -e "$F/cfg/held.secret" ] \
  && pass "and the next apply with the value back syncs the config" || fail "and the next apply with the value back syncs the config" "$code: $out"
rm -f "$F/riv-secret"
cp "$F/config.saved" "$cfgjson"
apply >/dev/null
# Morwen off: the skill goes, a morwen-say subscription made by hand goes, and
# the bridge is stopped, its plist and token file removed. Its venv stays. The
# sync, above, takes the MCP servers away. A stop launchd refuses keeps the
# plist and tokens and fails the apply, and the next apply tries again.
cz --override-data '{"hermes":{"secrets":{"enabled":true},"rivendell":{"enabled":false},"morwen":{"enabled":false}}}' execute-template <"$script" >"$rendered"
printf '{"morwen-say":{"secret":"x"},"other":{}}' >"$F/home/.hermes/webhook_subscriptions.json"
restarts=$(grep -c restart "$F/restarts")
[ -d "$F/home/.hermes/skills/morwen" ] && [ -e "$F/bridge-loaded" ] || fail "morwen was on before it is turned off"
touch "$F/bootout-fails"
out=$(apply); code=$?
rm -f "$F/bootout-fails"
[ ! -e "$F/home/.hermes/skills/morwen" ] && [ "$(grep -c restart "$F/restarts")" = $((restarts + 1)) ] \
  && pass "morwen off removes its skill and restarts the gateway" || fail "morwen off removes its skill and restarts the gateway" "$out"
[ "$(cat "$F/webhook-removes")" = morwen-say ] && python3 -c 'import json,sys; assert json.load(open(sys.argv[1]))=={"other":{}}' "$F/home/.hermes/webhook_subscriptions.json" \
  && pass "and removes the morwen-say subscription made by hand, and no other" || fail "and removes the morwen-say subscription made by hand, and no other" "$out"
[ "$code" = 1 ] && [ -e "$F/bridge-loaded" ] && [ -e "$bridge_plist" ] && [ -e "$state/morwen-bridge.env" ] && [ -e "$state/morwen-bridge-loaded" ] \
  && grep -q "couldn't stop the Mac bridge, so its plist and tokens were kept" <<<"$out" \
  && pass "a stop launchd refuses keeps the bridge's plist and tokens and fails the apply" \
  || fail "a stop launchd refuses keeps the bridge's plist and tokens and fails the apply" "$code: $out"
out=$(apply); code=$?
[ "$code" = 0 ] && [ ! -e "$F/bridge-loaded" ] && [ "$(grep -E '^(bootout|bootstrap|kickstart)' "$F/launchctl" | tail -n 1 | sed 's/[0-9][0-9]*/N/')" = "bootout gui/N/com.carlosetejada.morwen-bridge" ] \
  && [ ! -e "$bridge_plist" ] && [ ! -e "$state/morwen-bridge.env" ] && [ -d "$bvenv" ] \
  && [ "$(cat "$state/morwen-bridge.plist.before-tilde")" = "hand-made plist" ] \
  && pass "the next apply stops the bridge, removing its plist and tokens but not its venv or the plist made by hand" \
  || fail "the next apply stops the bridge, removing its plist and tokens but not its venv or the plist made by hand" "$code: $out"
calls=$(wc -l <"$F/launchctl")
apply >/dev/null
[ "$(grep -c restart "$F/restarts")" = $((restarts + 1)) ] && ! grep -q bootout < <(tail -n +"$((calls + 1))" "$F/launchctl") \
  && [ "$(grep -c . "$F/webhook-removes")" = 1 ] \
  && pass "and does nothing more on the next run" || fail "and does nothing more on the next run"
# A morwen-say subscription Hermes refuses to remove stays and fails the apply,
# and the next apply removes it.
printf '{"morwen-say":{"secret":"x"},"other":{}}' >"$F/home/.hermes/webhook_subscriptions.json"
touch "$F/remove-fails"
out=$(apply); code=$?
rm -f "$F/remove-fails"
[ "$code" = 1 ] && [ "$(grep -c . "$F/webhook-removes")" = 2 ] && grep -q '"morwen-say"' "$F/home/.hermes/webhook_subscriptions.json" \
  && grep -q "couldn't remove the morwen-say webhook subscription made by hand; the next apply tries again" <<<"$out" \
  && pass "a morwen-say subscription Hermes won't remove stays and fails the apply" \
  || fail "a morwen-say subscription Hermes won't remove stays and fails the apply" "$code: $out"
out=$(apply); code=$?
[ "$code" = 0 ] && python3 -c 'import json,sys; assert json.load(open(sys.argv[1]))=={"other":{}}' "$F/home/.hermes/webhook_subscriptions.json" \
  && pass "and the next apply removes it" || fail "and the next apply removes it" "$code: $out"
# A bridge tilde never loaded, such as the one made by hand before any apply
# with the bridge on, is never stopped.
echo "hand-made plist" >"$bridge_plist"
touch "$F/bridge-loaded"
calls=$(wc -l <"$F/launchctl")
apply >/dev/null
[ -e "$bridge_plist" ] && [ -e "$F/bridge-loaded" ] && ! grep -q bootout < <(tail -n +"$((calls + 1))" "$F/launchctl") \
  && pass "morwen off leaves a bridge tilde never loaded alone" || fail "morwen off leaves a bridge tilde never loaded alone"
# With no login session, launchctl can't see the bridge, so one tilde loaded
# keeps its plist and tokens until an apply that can stop it.
touch "$state/morwen-bridge-loaded" "$state/morwen-bridge.env" "$F/no-session"
out=$(apply); code=$?
rm -f "$F/no-session"
[ "$code" = 1 ] && [ -e "$bridge_plist" ] && [ -e "$state/morwen-bridge.env" ] && [ -e "$state/morwen-bridge-loaded" ] \
  && grep -q "no login session to stop the Mac bridge in" <<<"$out" \
  && pass "morwen off with no login session keeps a bridge tilde loaded, its plist and tokens, and fails" \
  || fail "morwen off with no login session keeps a bridge tilde loaded, its plist and tokens, and fails" "$code: $out"
out=$(apply); code=$?
[ "$code" = 0 ] && [ ! -e "$bridge_plist" ] && [ ! -e "$F/bridge-loaded" ] && [ ! -e "$state/morwen-bridge.env" ] \
  && pass "and the next apply in a session stops it" || fail "and the next apply in a session stops it" "$code: $out"
mkdir -p "$F/home/.local/share/dotfiles/hermes/rivendell"
cp "$REPO/home/dot_local/share/dotfiles/hermes/rivendell/SKILL.md" "$REPO/home/dot_local/share/dotfiles/hermes/rivendell/rivendell-state.py" "$F/home/.local/share/dotfiles/hermes/rivendell/"
cz --override-data "$RIV" execute-template <"$script" >"$rendered"
restarts=$(grep -c restart "$F/restarts")
apply >/dev/null
cmp -s "$REPO/home/dot_local/share/dotfiles/hermes/rivendell/SKILL.md" "$F/home/.hermes/skills/rivendell/events/SKILL.md" \
  && pass "rivendell on installs its skill" || fail "rivendell on installs its skill"
cmp -s "$REPO/home/dot_local/share/dotfiles/hermes/rivendell/rivendell-state.py" "$F/home/.hermes/scripts/rivendell-state.py" \
  && pass "and its state script, where Hermes allows route scripts" || fail "and its state script, where Hermes allows route scripts"
[ "$(grep -c restart "$F/restarts")" = $((restarts + 1)) ] && pass "and restarts the gateway for it" || fail "and restarts the gateway for it"
apply >/dev/null
[ "$(grep -c restart "$F/restarts")" = $((restarts + 1)) ] && pass "and not again on a second run" || fail "and not again on a second run"
rm -rf "$F"
cleanup_sandbox
summary

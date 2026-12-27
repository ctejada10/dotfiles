# put FILE MODE TEXT: writes TEXT to FILE when FILE doesn't already hold it,
# and sets CHANGED; either way FILE ends up with MODE. The text is never an
# argument to a command. The temporary file is made in the private folder,
# so a run cut short leaves nothing in ~/Library/LaunchAgents.
CHANGED=
put() {
  local file=$1 mode=$2 text=$3 tmp
  CHANGED=
  if [ -f "$file" ] && [ "$(cat "$file")" = "$text" ]; then
    chmod "$mode" "$file"
    return
  fi
  tmp=$(mktemp "$folder/.put.XXXXXX") || return 1
  if printf '%s\n' "$text" > "$tmp" && chmod "$mode" "$tmp" && mv -f "$tmp" "$file"; then
    CHANGED=1
  else
    rm -f "$tmp"
    return 1
  fi
}
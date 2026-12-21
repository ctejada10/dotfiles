#!/usr/bin/env bash
# Whether the change from <base> to HEAD can reach a server, so CI runs the
# server playbook for it and not for a change to the Macs alone. Prints
# server=true or server=false, and why on stderr. Linux only, as the server
# role is. Anything it can't tell is true.
#
#   bash tests/reaches-server.sh <base>
#
# Two ways in: a file the playbook or its test reads, and the home folder
# chezmoi gives a server. The second is rendered from both commits and
# compared, because a file both kinds of machine share, such as
# .chezmoiignore, often changes for the Macs alone.

set -uo pipefail
. "$(dirname "$0")/lib.sh"

answer() { echo "reaches-server: $2" >&2; echo "server=$1"; exit 0; }

git -C "$REPO" rev-parse --verify --quiet "${1:?usage: reaches-server.sh <base>}^{commit}" >/dev/null \
  || answer true "no commit $1 to compare with"
base=$1

# What the playbook reads from home/, by the names it reads it by.
inputs=(ansible tests/server-playbook.sh tests/reaches-server.sh tests/lib.sh .github/workflows
        .chezmoiroot .gitattributes home/.chezmoiversion home/.chezmoi.toml.tmpl)
while read -r file; do inputs+=("$file"); done < <(
  git -C "$REPO" grep -hoE '\bhome/[A-Za-z0-9._/-]+' "$base" HEAD -- ansible tests/server-playbook.sh | sort -u)
changed=$(git -C "$REPO" diff --name-only "$base" HEAD -- "${inputs[@]}") || answer true "git couldn't compare with $base"
[ -z "$changed" ] || answer true "the playbook reads $(paste -sd' ' - <<< "$changed")"

work=$(mktemp -d "${TMPDIR:-/tmp}/reaches-server.XXXXXX") || answer true "no temp folder to work in"
SANDBOX=
trap 'rm -rf "$work"; cleanup_sandbox' EXIT
repo=$REPO
REPO=$work/src
mkdir "$REPO"

# render <commit> <out>: everything chezmoi would do on a server, scripts
# included. The source names say what dump leaves out: a script's place in the
# order, and the exact_, create_ and remove_ attributes. A script that renders
# to nothing is left out, as chezmoi skips it. The sandbox's random path is
# taken out, so a template that prints it can't make the two differ.
render() {
  rm -rf "$REPO"
  cleanup_sandbox
  mkdir "$REPO"
  git -C "$repo" archive "$1" | tar -x -C "$REPO" || return 1
  TMPDIR=$work sandbox server ci-runner "CI runner" || return 1
  cz dump --format=yaml --exclude=externals > "$work/raw" || return 1
  cz managed --include=all --exclude=externals --path-style=source-relative > "$work/names" || return 1
  local file out unlisted=
  while read -r file; do
    if [[ $file = .chezmoiscripts/*.tmpl ]]; then
      out=$(cz execute-template < "$REPO/home/$file") || return 1
      [ -n "${out//[[:space:]]/}" ] || continue
    fi
    echo "$file" >> "$work/raw"
  done < "$work/names"
  # Removals and downloads, which managed doesn't list by whether
  # .chezmoiignore drops them, so with any there, that file counts too.
  while read -r file; do
    out=$(cz execute-template < "$REPO/home/$file") || return 1
    printf '%s\n%s\n' "$file" "$out" >> "$work/raw"
    [ -z "${out//[[:space:]]/}" ] || unlisted=yes
  done < <(cd "$REPO/home" && find -L . -type f \( -path '*/.chezmoiremove*' -o -path '*/.chezmoiexternal*' \) | sort)
  if [ -n "$unlisted" ]; then cz execute-template < "$REPO/home/.chezmoiignore" >> "$work/raw" || return 1; fi
  sed "s|$SANDBOX|SANDBOX|g" "$work/raw" > "$2"
}
render "$base" "$work/before" || answer true "a server's home at $base doesn't render"
render HEAD "$work/after" || answer true "a server's home at HEAD doesn't render"
[ -s "$work/after" ] || answer true "a server's home rendered as nothing"
cmp -s "$work/before" "$work/after" || answer true "a server's home changes"
answer false "nothing the playbook reads changed, and a server's home is the same"

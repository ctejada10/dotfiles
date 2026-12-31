#!/usr/bin/env bash
# The mini's merge check: runs it against a throwaway repo, a stand-in gh that
# serves canned JSON, and a throwaway home for the verdict file, and checks
# which PRs it calls safe.
#
#   bash tests/merge-check.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

script="$REPO/home/dot_claude/hooks/executable_merge-check.py"
work="$(mktemp -d "${TMPDIR:-/tmp}/merge-check.XXXXXX")"
trap 'rm -rf "$work"' EXIT
fake="$work/fake"
mkdir -p "$work/bin" "$fake" "$work/home"

git init -q --bare -b main "$work/origin.git"
git clone -q "$work/origin.git" "$work/repo" 2>/dev/null
git -C "$work/repo" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -q --allow-empty -m init
git -C "$work/repo" push -q origin main
git -C "$work/repo" remote set-head origin main
git -C "$work/repo" switch -q -c feature
git -C "$work/repo" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -q --allow-empty -m work
head=$(git -C "$work/repo" rev-parse HEAD)
# wf: a branch whose head has a CI workflow.
git -C "$work/repo" switch -q -c wf
mkdir -p "$work/repo/.github/workflows" && echo 'on: push' > "$work/repo/.github/workflows/ci.yml"
git -C "$work/repo" add .github && git -C "$work/repo" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -q -m ci
wfhead=$(git -C "$work/repo" rev-parse HEAD)
git -C "$work/repo" switch -q feature

# The stand-in gh: pr view, api graphql and the compare API print $fake/<name>.json, exit with
# $fake/<name>.status if it exists, and first sleep $fake/<name>.sleep seconds.
cat > "$work/bin/gh" <<'EOF'
#!/bin/sh
case "$1 $2" in
  "pr view") name=pr ;;
  "api graphql") name=graphql ;;
  "api repos/"*"/compare/"*) name=compare ;;
  *) echo "fake gh: unexpected $*" >&2; exit 1 ;;
esac
[ -f "$FAKE_GH/$name.sleep" ] && sleep "$(cat "$FAKE_GH/$name.sleep")"
cat "$FAKE_GH/$name.json"
[ -f "$FAKE_GH/$name.status" ] && exit "$(cat "$FAKE_GH/$name.status")"
exit 0
EOF
chmod +x "$work/bin/gh"

verdict="$work/home/agent-drafts/scripts/feature/merge-verdict.txt"
proofdir="$work/home/agent-drafts/scripts/feature/proof"
# record <label> <exit> <dirty> [sha] [folder]: a line as ~/.local/bin/proof writes it.
record() {
  printf '2026-12-09T10:00:00-05:00\t%s\t%s\t%s\trun\t%s\t001-%s.log\tbash tests/run.sh\n' \
    "${4:-$head}" "$3" "$2" "$1" "$1" >> "${5:-$proofdir}/index.tsv"
}
# reset: a PR every check calls safe.
reset() {
  rm -f "$fake"/*.status "$fake"/*.sleep
  jq -n --arg h "$head" '{number: 12, url: "https://github.com/ctejada10/scripts/pull/12",
      headRefName: "feature", headRefOid: $h, baseRefName: "main", isCrossRepository: false,
      state: "OPEN", isDraft: false, mergeable: "MERGEABLE", mergeStateStatus: "CLEAN",
      body: "## Why\nThe parser drops tabs.\n\n## What changed\n- Keep tabs.\n\n## Proof\n- **suite**: `bash tests/run.sh` exited 0: 40 passed.\n",
      files: [{path: "src/app.py"}], changedFiles: 1, reviewDecision: "APPROVED",
      statusCheckRollup: [{__typename: "CheckRun", name: "test", status: "COMPLETED", conclusion: "SUCCESS"},
                          {__typename: "StatusContext", context: "ci/legacy", state: "SUCCESS"}]}' > "$fake/pr.json"
  printf '{"behind_by": 0, "ahead_by": 1}' > "$fake/compare.json"
  jq -n '{data: {repository: {mergeQueue: null,
      pullRequest: {reviewThreads: {nodes: [{isResolved: true}], pageInfo: {hasNextPage: false}}}}}}' > "$fake/graphql.json"
  mkdir -p "$(dirname "$verdict")"
  printf 'MERGE %s\nThe diff only renames a helper.\n' "$head" > "$verdict"
  rm -rf "$proofdir"; mkdir -p "$proofdir"
  record suite 0 0
  git -C "$work/repo" switch -q feature 2>/dev/null
}
# pr <jq filter> and gql <jq filter>: change what gh serves.
pr() { jq "$1" "$fake/pr.json" > "$fake/t" && mv "$fake/t" "$fake/pr.json"; }
gql() { jq "$1" "$fake/graphql.json" > "$fake/t" && mv "$fake/t" "$fake/graphql.json"; }

# check <safe|unsafe> <label> <text the reasons include, or ""> [arguments after cwd]
check() {
  local want="$1" label="$2" says="${3:-}" out status got
  shift 2; [ $# -gt 0 ] && shift
  [ $# -gt 0 ] || set -- merge "$head"
  out=$(HOME="$work/home" PATH="$work/bin:$PATH" FAKE_GH="$fake" \
        /usr/bin/python3 -B "$script" "$work/repo" "$@" 2>&1)
  status=$?
  case "$status" in 0) got=safe ;; 2) got=unsafe ;; *) got="exit $status" ;; esac
  if [ "$got" != "$want" ]; then
    fail "$want: $label" "got $got: $out"
  elif [ -n "$says" ] && ! grep -qF -- "$says" <<< "$out"; then
    fail "$want: $label: says $says" "$out"
  else
    pass "$want: $label"
  fi
}

section "a PR that passes every check"
reset; check safe "checks green, threads resolved, verdict on this head"
reset; check safe "the head named by a short SHA" "" merge "${head:0:7}"
reset; check safe "readying it, which names no SHA" "" ready ""
reset; check safe "a PR the grant names" "" merge "$head" 9 12

section "the branch"
reset; git -C "$work/repo" switch -q main
check unsafe "on the default branch" "default branch"
reset; git -C "$work/repo" switch -q --detach feature
check unsafe "a detached HEAD" "detached"
reset; pr '.headRefName = "other"'; check unsafe "a PR for another branch" "other"
reset; pr '.headRefName = "other"'; check unsafe "a PR for another branch says the names must match" "same name as the PR's branch"
reset; pr '.isCrossRepository = true'; check unsafe "a PR from a fork" "fork"
reset; pr '.baseRefName = "release"'; check unsafe "a PR into another base" "release"
git init -q -b master "$work/plain"
git -C "$work/plain" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -q --allow-empty -m init
git -C "$work/plain" switch -q -c feature
plainhead=$(git -C "$work/plain" rev-parse HEAD)
reset; pr ".headRefOid = \"$plainhead\" | .baseRefName = \"master\""
printf 'MERGE %s\n' "$plainhead" > "$verdict"
record suite 0 0 "$plainhead"
out=$(HOME="$work/home" PATH="$work/bin:$PATH" FAKE_GH="$fake" /usr/bin/python3 -B "$script" "$work/plain" merge "$plainhead" 2>&1) \
  && pass "safe: no origin, so main or master is the default" || fail "safe: no origin, so main or master is the default" "$out"

section "the PR's state"
reset; pr '.state = "MERGED"'; check unsafe "a PR already merged" "MERGED"
reset; pr '.state = "CLOSED"'; check unsafe "a closed PR" "CLOSED"
reset; pr '.isDraft = true'; check unsafe "merging a draft" "Mark it ready with gh pr ready in an earlier command first"
reset; pr '.isDraft = true'; check safe "readying a draft" "" ready ""
reset; pr 'del(.isDraft)'; check unsafe "merging a PR gh says nothing about drafts for" "draft"

section "the grant's PR numbers"
reset; check unsafe "a PR the grant doesn't name" "#12" merge "$head" 9 13

section "the head"
reset; pr '.headRefOid = "0000000000000000000000000000000000000000"'
check unsafe "GitHub's head isn't the local HEAD" "local HEAD"
reset; check unsafe "--match-head-commit names another SHA" "match-head-commit" merge 1234567
reset; check unsafe "--match-head-commit names no SHA" "match-head-commit" merge ""
reset; check unsafe "--match-head-commit names too short a SHA" "match-head-commit" merge "${head:0:6}"

section "checks"
reset; pr '.statusCheckRollup = []'; check unsafe "no checks at all, even on a head with no workflows" "a repo with no CI waits for Carlos"
reset; git -C "$work/repo" switch -q wf
pr ".headRefName = \"wf\" | .headRefOid = \"$wfhead\" | .statusCheckRollup = []"
mkdir -p "$work/home/agent-drafts/scripts/wf/proof"; printf 'MERGE %s\n' "$wfhead" > "$work/home/agent-drafts/scripts/wf/merge-verdict.txt"
record suite 0 0 "$wfhead" "$work/home/agent-drafts/scripts/wf/proof"
check unsafe "no checks yet on a head with workflows" "No checks have reported on this head yet" merge "$wfhead"
reset; git -C "$work/repo" switch -q wf
pr ".headRefName = \"wf\" | .headRefOid = \"$wfhead\""
check safe "green checks on a head with workflows" "" merge "$wfhead"
reset; pr '.statusCheckRollup[0].conclusion = "NEUTRAL" | .statusCheckRollup += [{__typename: "CheckRun", name: "docs", status: "COMPLETED", conclusion: "SKIPPED"}]'
check safe "neutral and skipped checks"
reset; pr '.statusCheckRollup[0].conclusion = "FAILURE"'; check unsafe "a failed check" "test"
reset; pr '.statusCheckRollup[0] |= (.status = "IN_PROGRESS" | .conclusion = "")'; check unsafe "a pending check" "test"
reset; pr '.statusCheckRollup[1].state = "PENDING"'; check unsafe "a pending status" "ci/legacy"
reset; pr '.statusCheckRollup[1].state = "ERROR"'; check unsafe "a failed status" "ci/legacy"

section "up to date and mergeable"
reset; printf '{"behind_by": 3}' > "$fake/compare.json"; check unsafe "a branch behind the default branch" "3 commit(s) behind main"
reset; printf '{"behind_by": 3}' > "$fake/compare.json"; check unsafe "a branch behind says how to catch up without a rebase" "git pull --no-rebase origin main"
reset; printf '{"message": "Not Found"}' > "$fake/compare.json"; check unsafe "a compare with no count" "can't say whether the branch is behind"
reset; printf '1' > "$fake/compare.status"; check unsafe "the compare API failing" "gh api"
reset; pr '.mergeable = "CONFLICTING"'; check unsafe "a conflicting PR" "CONFLICTING"
reset; pr '.mergeable = "UNKNOWN"'; check unsafe "mergeability not worked out yet" "UNKNOWN"
reset; pr 'del(.mergeable)'; check unsafe "gh says nothing about mergeability" "not MERGEABLE"
reset; pr '.mergeStateStatus = "BLOCKED"'; check unsafe "a blocked merge state" "BLOCKED"
reset; pr '.mergeStateStatus = "UNSTABLE"'; check unsafe "an unstable merge state" "UNSTABLE"
reset; pr '.mergeStateStatus = "HAS_HOOKS"'; check safe "a merge state with hooks"
reset; pr '.isDraft = true | .mergeStateStatus = "DRAFT"'; check safe "readying a draft, whose merge state is DRAFT" "" ready ""

section "the PR body"
reset; pr '.body = "WAITING: the diff touches auth\n\n" + .body'; check unsafe "a WAITING line" "WAITING: the diff touches auth"
reset; pr '.body = "## Why\nx\n\n## What changed\n- y\n"'; check unsafe "no Proof section" "## Proof"
reset; pr '.body = "## Why\nx\n\n## Testing\nRan pytest: 12 passed.\n"'; check unsafe "a Testing section is no Proof section" "## Proof"
reset; pr '.body = "## Why\nx\n\n## Proof\n\n## Risks\nNone.\n"'; check unsafe "an empty Proof section" "## Proof"
reset; pr '.body = "## Proof\nN/A\n"'; check unsafe "a Proof section that says N/A" "## Proof"
reset; pr '.body = "## Proof\n- none\n"'; check unsafe "a Proof section that says none" "## Proof"
reset; pr '.body = "## proof\nRan pytest: 12 passed.\n\n## Risks\nA slow start."'; check safe "a Proof section in any case, before Risks"
reset; pr 'del(.body)'; check unsafe "gh says nothing about the body" "## Proof"
reset; pr '.body = "## Why\r\nx\r\n\r\n## Proof\r\n- **suite**: ran the suite: 40 passed.\r\n"'; check safe "a Proof section with CRLF line endings, as a web edit leaves them"

# Each Proof bullet names a check `proof` recorded, or says it is not proven:
# twice a PR body claimed what no recorded check showed (PR #145, chore/hurin-deploy).
section "the Proof section's claims"
reset; pr '.body = "## Proof\n- **suite**: 40 passed.\n- No sshpass users remain, and Gmail labels survive a rerun.\n"'
check unsafe "a claim with no recorded check (chore/hurin-deploy)" "names no label"
reset; pr '.body = "## Proof\n- **suite**: 40 passed.\n- CI runs tests/worktree-ttl.sh on every push on Ubuntu and macOS.\n"'
check unsafe "a claim about CI with no recorded check (PR #145)" "names no label"
reset; pr '.body = "## Proof\n* `suite` exited 0.\n  - a detail under it\n- Not proven: the real run on the mini.\n"'
check safe "a label in backticks, a sub-bullet, and a Not proven bullet"
reset; pr '.body = "## Proof\n- **ui**: kept a screenshot.\n"'; check unsafe "a label recorded on no run" "names no label"
reset; pr '.body = "## Proof\n  - **suite** passed.\n    - a detail\n  - No sshpass users remain.\n"'
check unsafe "an indented list's second bullet" "names no label"
reset; record ui 0 0; pr '.body = "## Proof\n- **suite**: the diff:\n\n```\n- obsolete line\n```\n\n- The screenshot shows the page,\n  kept as **ui**.\n"'
check safe "a fenced block and a bullet whose label wraps to its next line"
reset; pr '.body = "## Proof\n- **suite**: the log:\n\n````\n```\n````\n\n- No sshpass users remain.\n"'
check unsafe "a bullet after a four-backtick fence that holds three" "names no label"
reset; pr '.body = "## Proof\n- No sshpass users remain.\n### Output from **suite**\n"'
check unsafe "a heading's label does not back the bullet above it" "names no label"

section "the recorded proof"
reset; rm -rf "$proofdir"; check unsafe "no proof recorded" "No proof was recorded on this head"
reset; : > "$proofdir/index.tsv"; record suite 0 0 0000000000000000000000000000000000000000
check unsafe "proof recorded on another head only" "No proof was recorded on this head"
reset; record ui 1 0; check unsafe "a proof that failed" "The proof \`ui\` exited 1"
reset; record suite 0 1; check unsafe "the latest run of a label had uncommitted changes" "uncommitted changes"
reset; record suite 1 0; record suite 0 0; check safe "a label that failed, then passed on the same head"
reset; record suite 0 0; record suite 1 0; check unsafe "a label that passed, then failed" "exited 1"
reset; record screenshot 0 0; check safe "two labels, both green"
reset; printf 'garbage line\n' >> "$proofdir/index.tsv"; check safe "a line that isn't a record is skipped"
reset; rm -rf "$proofdir"; mkdir -p "$work/home/agent-drafts/repo/feature/proof"
record suite 0 0 "$head" "$work/home/agent-drafts/repo/feature/proof"
check safe "proof under the main checkout's folder name"
rm -rf "$work/home/agent-drafts/repo"

section "reviews"
reset; pr '.reviewDecision = "REVIEW_REQUIRED"'; check safe "no review decision yet"
reset; pr '.reviewDecision = "CHANGES_REQUESTED"'; check unsafe "a review requests changes" "changes"
reset; gql '.data.repository.pullRequest.reviewThreads.nodes += [{isResolved: false}]'; check unsafe "an unresolved thread" "unresolved"
reset; gql '.data.repository.pullRequest.reviewThreads.pageInfo.hasNextPage = true'; check unsafe "more threads than one page" "100"
reset; gql '.data.repository.mergeQueue = {id: "MQ_1"}'; check unsafe "a merge queue" "merge queue"
reset; gql '{errors: [{message: "Could not resolve"}]}'; check unsafe "a GraphQL error" "Could not resolve"

section "the wait list"
reset; pr '.files = [{path: "src/app.py"}, {path: ".github/workflows/ci.yml"}]'; check unsafe "a CI workflow, in any repo" ".github/workflows/ci.yml"
reset; pr '.files = [{path: "uv.lock"}]'; check unsafe "a lockfile, in any repo" "uv.lock"
reset; pr '.files = [{path: "db/migrations/0002_add.py"}]'; check unsafe "a migration, in any repo" "db/migrations/0002_add.py"
reset; pr '.files = [{path: "config/settings.py"}]'; check safe "a config folder, outside morwen"
# gh pr view lists a renamed file by its new path only; the compare API names the old one too.
reset; pr '.files = [{path: "docs/ci.old"}]'
printf '{"behind_by": 0, "ahead_by": 1, "files": [{"filename": "docs/ci.old", "status": "renamed", "previous_filename": ".github/workflows/ci.yml"}]}' > "$fake/compare.json"
check unsafe "a CI workflow renamed away" ".github/workflows/ci.yml"
reset; pr '.url = "https://github.com/ctejada10/morwen/pull/12" | .files = [{path: "src/morwen/adapters/todoist.py"}]'
mkdir -p "$work/home/agent-drafts/morwen/feature/proof"; printf 'MERGE %s\n' "$head" > "$work/home/agent-drafts/morwen/feature/merge-verdict.txt"
record suite 0 0 "$head" "$work/home/agent-drafts/morwen/feature/proof"
check unsafe "morwen's adapters, which write to real accounts" "src/morwen/adapters/todoist.py"
reset; pr '.url = "https://github.com/ctejada10/morwen/pull/12" | .files = [{path: "src/morwen/kernel/upstreams/monarch.py"}]'
check unsafe "morwen's upstream handlers, which send the writes" "src/morwen/kernel/upstreams/monarch.py"
reset; pr '.url = "https://github.com/ctejada10/morwen/pull/12" | .files = [{path: "src/morwen/kernel/net.py"}]'
check unsafe "morwen's wire, which picks the real or fake upstreams" "src/morwen/kernel/net.py"
reset; pr '.url = "https://github.com/ctejada10/morwen/pull/12" | .files = [{path: "src/morwen/jobs/money/ledger.py"}]'
check unsafe "morwen's money jobs, which compute what reaches Monarch" "src/morwen/jobs/money/ledger.py"
reset; pr '.url = "https://github.com/ctejada10/morwen/pull/12" | .files = [{path: "src/morwen/jobs/button/tasks.py"}]'
check unsafe "morwen's other jobs, which send writes through ctx.do" "src/morwen/jobs/button/tasks.py"
reset; pr '.url = "https://github.com/ctejada10/morwen/pull/12" | .files = [{path: "src/morwen/kernel/ctx.py"}]'
check unsafe "morwen's ctx, which hands jobs their writes" "src/morwen/kernel/ctx.py"
reset; pr '.url = "https://github.com/ctejada10/morwen/pull/12" | .files = [{path: "src/morwen/web/app.py"}]'
check safe "morwen's web app"
mkdir -p "$work/home/agent-drafts/rivendell/feature/proof"; printf 'MERGE %s\n' "$head" > "$work/home/agent-drafts/rivendell/feature/merge-verdict.txt"
record suite 0 0 "$head" "$work/home/agent-drafts/rivendell/feature/proof"
# Rivendell's services, images, volumes, server paths, secrets and sign-in.
for path in compose.yaml stacks/plex/compose.yaml stacks/edge/compose.yaml stacks/plex/secrets.op.env \
            rivendell.env warden/warden.py stacks/plex/erestor/Dockerfile stacks/edge/traefik/dynamic/routes.yaml \
            renovate.json5 scripts/deploy.sh backup/excludes.txt tests/check-secrets.sh \
            stacks/plex/custom-cont-init.d/50-fix-codec-perms.sh; do
  reset; pr ".url = \"https://github.com/ctejada10/rivendell/pull/12\" | .files = [{path: \"$path\"}]"
  check unsafe "rivendell: $path" "$path"
done
reset; pr '.url = "https://github.com/ctejada10/rivendell/pull/12" | .files = [{path: "stacks/plex/lindir/lindir/page.py"}]'
check safe "rivendell: lindir's page"
mkdir -p "$work/home/agent-drafts/dotfiles/feature/proof"; printf 'MERGE %s\n' "$head" > "$work/home/agent-drafts/dotfiles/feature/merge-verdict.txt"
record suite 0 0 "$head" "$work/home/agent-drafts/dotfiles/feature/proof"
for path in README.md docs/setup-mini.md home/dot_zsh/aliases.zsh.tmpl home/dot_claude/skills/verify/SKILL.md; do
  reset; pr ".url = \"https://github.com/ctejada10/dotfiles/pull/12\" | .files = [{path: \"$path\"}]"
  check safe "dotfiles: $path merges on its proof"
done
for path in home/dot_claude/hooks/executable_merge-check.py home/dot_claude/hooks/merge-wait.json \
            home/dot_claude/routing.md home/dot_claude/claude-rules.md home/dot_claude/modify_settings.json \
            home/dot_claude/CLAUDE.md.tmpl home/dot_codex/AGENTS.md home/dot_local/bin/executable_proof \
            home/.chezmoiscripts/run_before_20-packages.sh.tmpl home/.chezmoidata/keys.yaml \
            home/private_dot_ssh/config.tmpl ansible/site.yml Brewfile tests/merge-check.sh \
            gmail/Engine.gs home/dot_local/share/dotfiles/t3-pstack/models.md home/dot_gitconfig.tmpl; do
  reset; pr ".url = \"https://github.com/ctejada10/dotfiles/pull/12\" | .files = [{path: \"$path\"}]"
  check unsafe "dotfiles: $path waits for Carlos" "$path"
done
reset; pr '.changedFiles = 300'; check unsafe "more files than gh lists" "300"
for path in sub/pyproject.toml config/.env.prod Secrets.md docs/SECRET_NOTES.txt web/package.json \
            environment.yml conda/environment.yaml bun.lockb go.mod go.sum Cargo.toml setup.py setup.cfg Pipfile Pipfile.lock; do
  reset; pr ".files = [{path: \"$path\"}]"; check unsafe "$path, by its full path or its name, in any case" "$path"
done

section "the verdict"
reset; rm "$verdict"; check unsafe "no verdict" "cross-family reviewer"
reset; printf 'WAIT the diff touches auth\n' > "$verdict"; check unsafe "a WAIT verdict" "cross-family reviewer"
reset; printf 'MERGE 0000000000000000000000000000000000000000\n' > "$verdict"; check unsafe "a verdict on another head" "cross-family reviewer"
reset; printf 'MERGE %s\n' "${head:0:12}" > "$verdict"; check unsafe "a verdict naming a short SHA" "cross-family reviewer"
reset; rm "$verdict"; check unsafe "no verdict names both paths it tried" "agent-drafts/repo/feature/merge-verdict.txt"
reset; rm "$verdict"; check unsafe "no verdict names the repo's path too" "agent-drafts/scripts/feature/merge-verdict.txt"
reset; rm "$verdict"; mkdir -p "$work/home/agent-drafts/repo/feature"
printf 'MERGE %s\n' "$head" > "$work/home/agent-drafts/repo/feature/merge-verdict.txt"
check safe "a verdict under the main checkout's folder name"
git -C "$work/repo" worktree add -q "$work/wt" -b wt2 feature
reset; pr '.headRefName = "wt2"'; rm "$verdict"; mkdir -p "$work/home/agent-drafts/repo/wt2/proof"
printf 'MERGE %s\n' "$head" > "$work/home/agent-drafts/repo/wt2/merge-verdict.txt"
record suite 0 0 "$head" "$work/home/agent-drafts/repo/wt2/proof"
out=$(HOME="$work/home" PATH="$work/bin:$PATH" FAKE_GH="$fake" /usr/bin/python3 -B "$script" "$work/wt" merge "$head" 2>&1) \
  && pass "safe: in a worktree, a verdict under the main checkout's folder name" \
  || fail "safe: in a worktree, a verdict under the main checkout's folder name" "$out"
rm -rf "$work/home/agent-drafts/repo"

section "gh failing"
reset; printf '1' > "$fake/pr.status"; check unsafe "gh pr view fails" "gh pr view"
reset; printf '1' > "$fake/graphql.status"; check unsafe "gh api graphql fails" "gh api"
reset; printf 'not json' > "$fake/pr.json"; check unsafe "gh pr view prints no JSON" "gh pr view"
reset; printf '20' > "$fake/graphql.sleep"; check unsafe "gh api graphql hangs" "timed out"

section "every failure is named"
reset; pr '.statusCheckRollup[0].conclusion = "FAILURE"'; gql '.data.repository.pullRequest.reviewThreads.nodes = [{isResolved: false}]'; rm "$verdict"
out=$(HOME="$work/home" PATH="$work/bin:$PATH" FAKE_GH="$fake" /usr/bin/python3 -B "$script" "$work/repo" merge "$head" 2>&1)
lines=$(grep -c . <<< "$out")
[ "$lines" -eq 3 ] && pass "a red check, a thread and no verdict give three reasons" || fail "a red check, a thread and no verdict give three reasons" "$out"

section "bad arguments"
check unsafe "an unknown action" "" approve "$head"
check unsafe "a PR number that isn't one" "" merge "$head" twelve

summary

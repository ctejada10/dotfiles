#!/usr/bin/python3
"""Whether the PR on the checked-out branch is safe for an agent to ready or
merge, on the mini only. guard-git.py runs it before gh pr ready or gh pr
merge under Carlos's grant:

    merge-check.py <cwd> <ready|merge> <sha, or ""> [PR numbers the grant names]

It exits 0 when every check passes, printing {"repo": "owner/name", "head":
sha} on stdout, and 2 otherwise, with one reason per failed check on stderr.
The PR must be open, the branch's own under the same name, from this repo,
into the default branch, on the local HEAD, and one of the grant's PRs when it
names some; a merge's PR is no draft, and its --match-head-commit SHA must be
that head. Every check on GitHub is green, and at least one has reported:
a repo with no CI waits for Carlos. GitHub calls the PR mergeable, a merge's
merge state is clean, and the branch is no commit behind the default branch,
so CI ran on what would land. No review requests changes, no review thread is
unresolved, and the base has no merge queue. The PR body's first line is no
WAITING line, and it has a ## Proof section. ~/.local/bin/proof recorded at
least one run on the head, in ~/agent-drafts/<name>/<branch>/proof/index.tsv,
and the latest record of every label ran on committed files and exited 0, so
the proof is evidence the tool wrote down, not a claim. No changed file
is on the wait list in merge-wait.json beside this file, by its full path or
its name, in any case. The cross-family reviewer's verdict in
~/agent-drafts/<name>/<branch>/merge-verdict.txt, where name is the GitHub
repo's or the main checkout's folder's, opens with MERGE and the PR's full
head SHA. Anything gh or git can't answer counts as a failure.
"""

import fnmatch
import json
import os
import re
import subprocess
import sys

TIMEOUT = 15
GREEN = ("SUCCESS", "NEUTRAL", "SKIPPED")
QUERY = """query($owner: String!, $name: String!, $base: String!, $number: Int!) {
  repository(owner: $owner, name: $name) {
    mergeQueue(branch: $base) { id }
    pullRequest(number: $number) { reviewThreads(first: 100) { nodes { isResolved } pageInfo { hasNextPage } } }
  }
}"""


class Unanswered(Exception):
    pass


def run(cwd, *args):
    name = " ".join(args[:3])
    try:
        result = subprocess.run(args, cwd=cwd, capture_output=True, text=True, timeout=TIMEOUT)
    except subprocess.TimeoutExpired:
        raise Unanswered(f"`{name}` timed out after {TIMEOUT} seconds.")
    except OSError as error:
        raise Unanswered(f"`{name}` couldn't run: {error}.")
    if result.returncode:
        raise Unanswered(f"`{name}` failed: {(result.stderr or result.stdout).strip()[:300]}")
    return result.stdout.strip()


def run_json(cwd, *args):
    out = run(cwd, *args)
    try:
        return json.loads(out)
    except ValueError:
        raise Unanswered(f"`{' '.join(args[:3])}` printed no JSON: {out[:200]}")


def checks_failing(rollup):
    """The names of the checks and statuses that aren't green, pending ones included."""
    bad = []
    for item in rollup or []:
        if item.get("__typename") == "StatusContext":
            if item.get("state") != "SUCCESS":
                bad.append(f"{item.get('context')} ({item.get('state')})")
        elif item.get("status") != "COMPLETED" or item.get("conclusion") not in GREEN:
            bad.append(f"{item.get('name')} ({item.get('status')}, {item.get('conclusion') or 'no conclusion'})")
    return bad


def waits(repo, paths):
    """The changed paths that the wait list holds for Carlos, in any repo or in this one."""
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "merge-wait.json"), encoding="utf-8") as f:
        table = {key.lower(): value for key, value in json.load(f).items()}
    globs = [g.lower() for g in table.get("*", []) + table.get(repo.lower(), [])]
    return [p for p in paths if any(fnmatch.fnmatchcase(p.lower(), g) or fnmatch.fnmatchcase(
        os.path.basename(p).lower(), g) for g in globs)]


def problems(cwd, action, sha, allowed):
    found = []

    def ask(what, *args):
        try:
            return what(cwd, *args)
        except Unanswered as error:
            found.append(str(error))
            return None

    try:
        defaults = {run(cwd, "git", "symbolic-ref", "--short", "refs/remotes/origin/HEAD").split("/", 1)[-1]}
    except Unanswered:
        defaults = {"main", "master"}
    try:
        branch = run(cwd, "git", "symbolic-ref", "--short", "-q", "HEAD")
    except Unanswered:
        branch = ""
        found.append("The checkout has a detached HEAD, or git can't read it. Run this from the PR's branch.")
    if branch in defaults:
        found.append(f"{branch} is the default branch. Run this from the PR's own branch.")
    local = ask(run, "git", "rev-parse", "HEAD")
    pr = ask(run_json, "gh", "pr", "view", "--json",
             "number,url,state,isDraft,headRefName,headRefOid,baseRefName,isCrossRepository,files,"
             "changedFiles,statusCheckRollup,reviewDecision,mergeable,mergeStateStatus,body")
    if not isinstance(pr, dict):
        if pr is not None:
            found.append("`gh pr view` printed something other than a PR.")
        return found

    number, head = pr.get("number"), str(pr.get("headRefOid") or "")
    url = re.match(r"https://github\.com/([^/]+)/([^/]+)/pull/", str(pr.get("url") or ""))
    if not url:
        found.append(f"The PR's URL, {pr.get('url')}, is not a GitHub PR's.")
        return found
    owner, name = url.groups()
    if pr.get("state") != "OPEN":
        found.append(f"The PR is {pr.get('state')}, not open.")
    if action == "merge" and pr.get("isDraft") is not False:
        found.append("The PR is a draft. Mark it ready with gh pr ready in an earlier command first.")
    if branch and pr.get("headRefName") != branch:
        found.append(f"The PR is for {pr.get('headRefName')}, not the checked-out {branch}. The local branch "
                     "must have the same name as the PR's branch.")
    if pr.get("isCrossRepository") is not False:
        found.append("The PR comes from a fork or another repo.")
    if pr.get("baseRefName") not in defaults:
        found.append(f"The PR goes into {pr.get('baseRefName')}, not the default branch.")
    if allowed is not None and number not in allowed:
        found.append(f"Carlos's grant names {', '.join(f'#{n}' for n in sorted(allowed))}, not #{number}.")
    if local is not None and local != head:
        found.append(f"GitHub's head {head[:12]} is not the local HEAD {local[:12]}. Push, or pull, and check again.")
    if action == "merge" and not (re.fullmatch(r"[0-9a-fA-F]{7,40}", sha) and head.lower().startswith(sha.lower())):
        found.append(f"--match-head-commit {sha or '(none)'} is not the PR's head, {head[:12]}.")
    bad = checks_failing(pr.get("statusCheckRollup"))
    if bad:
        found.append(f"Not every check is green: {', '.join(bad)}.")
    if not pr.get("statusCheckRollup"):
        found.append("No checks have reported on this head yet. Wait for CI and check again; a repo with no CI "
                     "waits for Carlos.")
    if pr.get("mergeable") != "MERGEABLE":
        found.append(f"GitHub calls the PR {pr.get('mergeable') or 'UNKNOWN'}, not MERGEABLE. Resolve any conflict "
                     "with a merge, push, or wait for GitHub to work it out, and check again.")
    if action == "merge" and pr.get("mergeStateStatus") not in ("CLEAN", "HAS_HOOKS"):
        found.append(f"The PR's merge state is {pr.get('mergeStateStatus') or 'UNKNOWN'}, not CLEAN.")
    body = str(pr.get("body") or "").replace("\r\n", "\n")
    lines = [line.strip() for line in body.splitlines() if line.strip()]
    if lines and lines[0].upper().startswith("WAITING:"):
        found.append(f"The PR body opens with {lines[0]!r}. Take that line out only once its reason is gone.")
    section = re.search(r"(?ims)^##[ \t]+proof[ \t]*$(.*?)(?=^##[ \t]|\Z)", body)
    proof = section.group(1).strip() if section else ""
    if not proof or re.fullmatch(r"(?i)[\s\-*.]*(?:none|n/?a|tbd|todo|-)?[\s.]*", proof):
        found.append("The PR body has no ## Proof section showing, for each change, the evidence that it works on "
                     "this head.")
    if pr.get("reviewDecision") == "CHANGES_REQUESTED":
        found.append("A review requests changes.")

    graph = ask(run_json, "gh", "api", "graphql", "-f", f"query={QUERY}", "-f", f"owner={owner}",
                "-f", f"name={name}", "-f", f"base={pr.get('baseRefName')}", "-F", f"number={number}")
    if graph is not None:
        try:
            repository = graph["data"]["repository"]
            threads = repository["pullRequest"]["reviewThreads"]
            if repository["mergeQueue"] is not None:
                found.append(f"{pr.get('baseRefName')} has a merge queue, so a merge there is deferred. Wait for Carlos.")
            open_threads = sum(1 for t in threads["nodes"] if not t["isResolved"])
            if open_threads:
                found.append(f"{open_threads} review thread(s) are unresolved.")
            if threads["pageInfo"]["hasNextPage"]:
                found.append("The PR has more than 100 review threads, more than this checks.")
        except (KeyError, TypeError):
            found.append(f"`gh api graphql` gave no answer: {json.dumps(graph.get('errors', graph))[:300]}")

    renamed = []
    if re.fullmatch(r"[0-9a-fA-F]{40}", head):
        compared = ask(run_json, "gh", "api", f"repos/{owner}/{name}/compare/{pr.get('baseRefName')}...{head}")
        if isinstance(compared, dict):
            # gh pr view lists a renamed file by its new path only, so a file
            # renamed away from the wait list is found by its old one here.
            renamed = [str(f["previous_filename"]) for f in compared.get("files") or []
                       if isinstance(f, dict) and f.get("previous_filename")]
            behind = compared.get("behind_by")
            if not isinstance(behind, int):
                found.append(f"GitHub can't say whether the branch is behind {pr.get('baseRefName')}.")
            elif behind:
                found.append(f"The branch is {behind} commit(s) behind {pr.get('baseRefName')}. Bring it up to date "
                             f"with `git pull --no-rebase origin {pr.get('baseRefName')}` or `gh pr update-branch`, "
                             "push, and let every check run again on the new head.")
    else:
        found.append(f"GitHub's head, {head or '(none)'}, is no full SHA, so how far behind it is can't be checked.")

    files = [str(f.get("path")) for f in pr.get("files") or [] if isinstance(f, dict)]
    if len(files) < (pr.get("changedFiles") or 0):
        found.append(f"The PR changes {pr.get('changedFiles')} files and gh lists only {len(files)}, so the wait list can't be checked.")
    try:
        held = waits(f"{owner}/{name}", files + renamed)
    except (OSError, ValueError, AttributeError, TypeError) as error:
        found.append(f"merge-wait.json can't be read: {error}.")
    else:
        if held:
            found.append(f"These files wait for Carlos (merge-wait.json): {', '.join(held)}.")

    common = ask(run, "git", "rev-parse", "--path-format=absolute", "--git-common-dir")
    folders = dict.fromkeys([name] + ([os.path.basename(os.path.dirname(common))] if common else []))
    paths = [os.path.expanduser(f"~/agent-drafts/{d}/{pr.get('headRefName')}/merge-verdict.txt") for d in folders]
    if f"MERGE {head}" not in (verdict_line(p) for p in paths):
        found.append(f"The cross-family reviewer's verdict on this head is required: {' or '.join(paths)} must "
                     f"open with `MERGE {head}`, and opens with {' and '.join(repr(verdict_line(p)) for p in paths)}.")
    proof_dirs = [os.path.join(os.path.dirname(p), "proof") for p in paths]
    rows = [row for d in proof_dirs for row in proof_rows(d)]
    found.extend(proof_problems(rows, head, proof_dirs))
    labels = {r["label"] for r in rows if r["sha"] == head}
    if labels:
        for claim in unbacked_claims(section.group(1) if section else "", labels):
            found.append(f"The Proof bullet {claim[:120]!r} names no label `proof` recorded on this head. Name one "
                         f"as **label** or `label` ({', '.join(sorted(labels))}), record the check with `proof run`, "
                         "or open the bullet with \"Not proven\".")
    if not found:
        print(json.dumps({"repo": f"{owner}/{name}", "head": head}))
    return found


PROOF_FIELDS = ("time", "sha", "dirty", "exit", "kind", "label", "file", "command")


def proof_rows(folder):
    """The records ~/.local/bin/proof wrote in folder's index.tsv, oldest first."""
    rows = []
    try:
        with open(os.path.join(folder, "index.tsv"), encoding="utf-8") as f:
            for line in f:
                parts = line.rstrip("\n").split("\t")
                if len(parts) == len(PROOF_FIELDS):
                    rows.append(dict(zip(PROOF_FIELDS, parts)))
    except OSError:
        pass
    return rows


def unbacked_claims(proof, labels):
    """The top-level bullets of ## Proof, with their wrapped lines, that name no
    recorded label and do not say Not proven. Fenced blocks are output, not claims."""
    bullets, fence, current = [], "", None
    for line in proof.splitlines():
        mark = re.match(r"[ \t]*(`{3,}|~{3,})", line)
        if fence:
            if mark and mark.group(1)[0] == fence[0] and len(mark.group(1)) >= len(fence) \
                    and not line.strip().strip(fence[0]):
                fence = ""
            continue
        if mark:
            fence, current = mark.group(1), None
            continue
        bullet = re.match(r"([ \t]*)[-*+][ \t]+(.*)", line)
        if bullet:
            current = [len(bullet.group(1).expandtabs(4)), bullet.group(2).strip()]
            bullets.append(current)
        elif not line.strip() or re.match(r"[ \t]*[#>|]", line):
            current = None
        elif current is not None:
            current[1] += " " + line.strip()
    top = min((indent for indent, _ in bullets), default=0)
    found = []
    for indent, text in bullets:
        if indent != top or re.match(r"(?i)[*_]*not proven", text):
            continue
        if not any(f"**{label}**" in text or f"`{label}`" in text for label in labels):
            found.append(text)
    return found


def proof_problems(rows, head, folders):
    """The same rule as `proof check`: at least one record on the head, and the
    latest record of every label clean and exited 0."""
    mine = [r for r in rows if r["sha"] == head]
    if not mine:
        return [f"No proof was recorded on this head: run the change's checks with `proof run` on {head[:12]} "
                f"(records go in {' or '.join(folders)})."]
    latest = {}
    for row in mine:
        latest[row["label"]] = row
    found = []
    for label, row in latest.items():
        if row["dirty"] != "0":
            found.append(f"The proof `{label}` ran with uncommitted changes. Commit, then run it again.")
        if row["exit"] != "0":
            found.append(f"The proof `{label}` exited {row['exit']} on this head.")
    return found


def verdict_line(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.readline().rstrip("\n")
    except OSError:
        return ""


def main(argv):
    if len(argv) < 3 or argv[1] not in ("ready", "merge") or not all(n.isdigit() for n in argv[3:]):
        print("usage: merge-check.py <cwd> <ready|merge> <sha, or \"\"> [PR numbers]", file=sys.stderr)
        return 2
    cwd, action, sha = argv[:3]
    allowed = {int(n) for n in argv[3:]} or None
    found = problems(cwd, action, sha, allowed)
    for reason in found:
        print(reason, file=sys.stderr)
    return 2 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

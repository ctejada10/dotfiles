---
name: gardener
description: Use when Carlos says "gardener", "morning review" or asks what the agents merged, which mistakes keep coming back, or which model seats are doing well. Read-only: it reports and proposes, and changes nothing.
---

# gardener

Lauren Tan's agents merge their own PRs, and she keeps that safe by looking
back instead of reading every diff first: the next morning she reads what
landed, reverts or adds a lint rule when something slipped through, and every
few days reads a log of mistakes that keep coming back, to fix them in the
environment instead of in one agent. She calls that role the gardener. This
skill is that pass for Carlos's repos. It edits nothing, opens nothing and
merges nothing; it ends with a report and proposals.

## 1. What landed

For the window Carlos names (default: since the last gardener report, or the
last 3 days), list the PRs merged in his repos:

```
gh search prs --owner ctejada10 --merged --merged-at ">=<date>" --json repository,number,title,url,closedAt --limit 100
```

`~/.local/state/agent-merges.log` lists the merges agents made on this Mac, one tab-separated line each:
the UTC time, repo, PR number, merge commit, title, session, and whether Carlos was notified. Mark those
PRs as agent-merged.

For each, read its body's `## Proof` and `gh pr view <n> -R <repo> --json mergedBy,files`.
Sort them into:

- **Merged on proof**: a Proof section with recorded checks that cover each change in What changed.
- **Thin proof**: a change in What changed that no proof line covers, proof that is only "the suite passed"
  for a behavior change, or a "not proven" line. List what is missing.
- **Reverted or fixed since**: a later PR that reverts it or fixes a bug it brought in
  (`gh search prs --owner ctejada10 "revert" --merged-at ">=<date>"`, and PR titles naming it).

Then sample: read the full diff of up to three merged PRs, chosen from the thin-proof ones first, and
otherwise the largest. Say whether the proof would have caught what you see.

## 2. Mistakes that keep coming back

Run `~/.local/bin/footguns kinds` and `~/.local/bin/footguns due`. Each logged line is a review finding
that held up or a correction Carlos made: its date, PR, kind of mistake, and the check that now catches it,
or `none`. The footgun sweep builds checks for due kinds on its own; report what it built since the last
pass (entries marked `sweep`), and for any kind still due or marked "needs tooling", propose the strongest
fix, in Lauren Tan's order:

1. The code or architecture that makes the mistake impossible to write.
2. A lint rule, type, test or hook in the tools the repo already has.
3. A line in the repo's verification skill or feature map.
4. Only then a line of prose in AGENTS.md or a skill.

Name the repo, the kind, how many times it appeared, and the fix. A fix that needs a new tool or tooling
config says so: Carlos decides those.

## 3. Which seats do best

Read `~/agent-drafts/seat-ledger.tsv`: one line per builder, verification or review child, with its date,
repo, job, seat and outcome. For each job, give each seat's runs and how they ended: `first-try` (its
DONE WHEN passed on the first attempt), `after-fix`, `escalated`, `failed` or `usage-limit`, and the review
blockers its work drew. With at least five runs for two seats on the same job, say which does the job
better on Carlos's own work and whether routing.md's roster should move it. Fewer runs than that: say it
is too early.

## 4. The report

In the thread, in this order:

1. One line: how many PRs merged, how many on full proof, how many reverted.
2. The thin-proof and reverted PRs, one line each with the link and what was missing.
3. The repeated mistakes and the fix proposed for each.
4. The seat ledger's table and any roster move it supports, and the comment audit per repo in `~/src/`:
   adopted or not, and `comment-ratchet count`'s total next to its baseline's.
5. At most three proposals, numbered, each one item Carlos can approve by number: a revert, a DEEP task
   that adds a check, or a roster change. Start none of them yourself.

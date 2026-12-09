---
name: footgun-sweep
description: Use when a T3 scheduled task or Carlos says "footgun sweep". Turns each mistake agents made twice with no check into a lint rule, type, test or hook, and runs Matt Pocock's comment audit one step at a time, in draft PRs. Never merges.
---

# footgun-sweep

Lauren Tan's rule: a mistake seen once gets fixed; a mistake seen twice gets
a check, so no agent can make it again. Her team logs recurring mistakes to a
file instead of fixing each one by hand, and turns the ones that repeat into
lint rules. Agents log every finding that holds up and every correction
Carlos makes with `~/.local/bin/footguns add` (AGENTS.md's Mistakes become
checks). This sweep reads that log and builds the checks. It runs from a T3
scheduled task twice a week, unattended, and ends in draft PRs that wait for
Carlos. It also runs Matt Pocock's comment audit across Carlos's repos, one
PR at a time (section 3).

## 1. What's due

Run `~/.local/bin/footguns due`. Each line is a repo, a kind of mistake, how
many times it happened with no check since the last one, and the notes. Then
work out section 3's comment step. If `footguns due` prints nothing and
section 3 finds no step to take, end the run with one line, `Footgun sweep:
nothing due.`, and start nothing: an empty sweep costs no more than that.

Take at most two repos per run, the ones with the most due entries first.
Leave the rest for the next run and name them in the final message.

## 2. Build the checks, one repo at a time

For each repo, as AGENTS.md's Where work happens says: clone it into
`~/worktrees/<repo>/footguns-<date>`, read its AGENTS.md or CLAUDE.md, and
work there. Route the work as DEEP, under these rules for this run:

1. Read t3-pstack's `correct` SKILL.md by path (beside poteto-mode's own) and
   follow its workflow for the due kinds. This scheduled task is Carlos's
   standing request for it. Its order is the one to keep: make the mistake
   impossible in the code first, then a lint rule, type or CI check, then a
   test, and a line of prose only for a judgment call nothing can check.
2. Use only the tools the repo already has: a test, a rule its linter config
   already turns on or can turn on, a type, an existing hook. A check that
   needs a new tool or new tooling config is not built: run
   `footguns mark <repo> <kind> "needs tooling: <what>"` and name it in the
   final message for Carlos.
3. A check that flags the pattern already in the code fails only on new
   additions, as `correct` says, or fixes every existing case in the same
   PR when that is small. Never add an exception without a reason on the line.
4. Prove each check catches the mistake: show it failing on one real past
   occurrence (the note's PR or a fixture copied from it), then passing on
   the fix. Record both with `proof run`, as `~/.claude/skills/verify`
   says, and the repo's full gates after.
5. The review runs as routing.md's Review says, on the proof first.
6. Open one draft PR per repo titled "Add checks for repeated agent
   mistakes", with `WAITING: a footgun sweep, for Carlos to review` as the
   first line of its body. Never ready or merge it: a scheduled run holds no
   grant.
7. After the PR is open, run `footguns mark <repo> <kind> "<the check> (PR
   #<n>)"` for each kind it covers, so the next sweep skips it.

## 3. The comment audit, one step per run

Carlos asked for Matt Pocock's comment audit to run on its own, so each run
takes at most one comment step, in its own draft PR with the same `WAITING:`
line, after the checks and only when the run opened fewer than two PRs. The
repos are the clones in `~/src/`, except `dotfiles`, whose comments are its
documentation. For each, `gh pr list --state all --json headRefName,state,mergedAt --limit 100`,
run in the clone, shows the audit's PRs: their branches start with `comment-audit/`.

1. **Skip a repo** that has an open `comment-audit/` PR, so they never pile
   up, or whose `comment-audit/adopt` PR was closed without merging: Carlos
   turned the audit down there, and the sweep never asks again.
2. **Burn down** first. In each repo left that has `.comment-baseline.json`,
   run `~/.local/bin/comment-ratchet next`. Take the repo whose folder has the
   most counted comments, and follow `~/.claude/skills/comment-audit/SKILL.md`
   section 2 for that folder, on a branch named
   `comment-audit/<folder as a slug>`.
3. **Otherwise adopt.** Take the first repo left with no
   `.comment-baseline.json`, by name, and follow comment-audit section 1 on
   the branch `comment-audit/adopt`, with `comment-ratchet count`'s census in
   the PR's Proof. The ratchet only reaches `~/src/` once Carlos merges that
   PR, so its burn-down starts on a later run.
4. **No step** when every repo is skipped, or adopted with `next` printing
   nothing: the audit is done everywhere.

## 4. The final message

One line per repo: the PR link, the kinds it covers and the check for each.
Then the comment step: its PR, which repo and folder, and the counts before
and after, or "comment audit: done everywhere". Then the kinds marked "needs
tooling" and the repos left for the next run.
Nothing else.

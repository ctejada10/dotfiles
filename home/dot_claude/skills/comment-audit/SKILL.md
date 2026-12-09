---
name: comment-audit
description: Use when Carlos says "comment audit" for a repo, or the footgun sweep takes its comment step (adopting the ratchet or burning down a folder). Puts every code comment on trial (Matt Pocock's audit), moves decisions to ADRs, deletes the rest, and bans new ones with comment-ratchet.
---

# comment-audit

Matt Pocock's "prompt of the day" (20 Nov 2026): look at every code comment,
sort it into tautologies, stale comments, excuses and decision records,
delete the first three, file an issue for each excuse, move each decision to
an architecture decision record (ADR), and ban new comments with a lint rule.
His reason, and Lauren Tan's: agents copy what they read, so "simplified for
now" next to a hack teaches the next agent the hack is fine, and a stale
comment teaches it something false. His follow-up on ADRs: they keep agents
from recommending avenues already explored.

Two refinements, from people who ran it:

- **Leave a pointer.** One engineer reported an agent broke a workaround in 13
  of 25 runs once its comment was gone, against 2 of 25 with it kept (one
  report, not a study). So a decision moves to an ADR and leaves a one-line
  pointer where the comment was.
- **Keep what only a comment can say.** Licenses, tool directives, a constraint
  that comes from outside the code with its link, and units, sources and
  invariants the code can't express stay, as Lauren Tan's Comment Sicko and
  the plan-coder spike both found.

`~/.local/bin/comment-ratchet` is the lint half: it counts the comments that
aren't on the keep list, holds a per-file baseline that only goes down, lists
the comments a branch adds, and proves a change touched only comments.

## The five kinds

Read the code around each comment before you sort it. When unsure between
Excuse and Decision, it's a Decision; when unsure whether it's a Keep, it's a
Keep.

| Kind | What it is | What happens |
| --- | --- | --- |
| Tautology | Restates the code: `# loop over items`, `# set x` | Delete |
| Stale | No longer true of the code beside it. Name the line that proves it | Delete |
| Excuse | Justifies our own shortcut: "simplified for now", "hack", "TODO fix later", a workaround for our own bug | Delete, `footguns add <repo> excuse-comment <pr> none "<what it excused>"`, and draft one issue per hack in `~/agent-drafts/<repo>/issues/` for Carlos to file |
| Decision | Records a choice someone would otherwise undo: why this library, why this order, why not the obvious way | Move it to `docs/adr/NNNN-<slug>.md` (context, decision, consequences, the file it governs) and leave one line: `# See docs/adr/NNNN-<slug>.md` |
| Keep | License or copyright; a tool directive; a constraint from outside the code with its link (an upstream bug, a vendor's limit, an RFC); units, a formula's source, an invariant; a public interface's doc or a script's usage block | Stays. comment-ratchet already lets the first three through; the rest count against the baseline, so say why each stays |

A comment that gives an order ("do not remove", "must stay in this order",
"keep in sync with X") is a constraint nobody enforces: turn it into a test,
type, assertion or lint rule, as t3-pstack's `correct` does, then delete it.
Vendored or copied-in code is never audited.

## 1. Adopt the ratchet (the repo's first audit only)

In a worktree of the repo, as AGENTS.md's Where work happens says:

1. Copy `~/.local/bin/comment-ratchet` into the repo, where its other scripts
   live (`scripts/comment_ratchet.py` when there's no convention).
2. `python3 <path> baseline --init` writes `.comment-baseline.json`. Add
   `exclude` globs for generated or vendored files the default skip list
   misses, never to hide real code.
3. Run `python3 <path> check` from the repo's existing lint gate: its
   `make lint` or its CI lint step. No new CI workflow when one exists.
4. Add one line to the repo's AGENTS.md or CLAUDE.md: new comments must be on
   the keep list; a decision goes to `docs/adr/` with a pointer.

The footgun sweep opens this PR on its own, one repo per run, on the branch
`comment-audit/adopt`. It touches CI or the agent rules, so it waits for
Carlos: merging it turns the audit on for that repo, and closing it turns it
down for good. Its Proof
shows `comment-ratchet count` and `check` passing on the head.

## 2. Burn down one folder per PR

Pick the folder `comment-ratchet next` names (the one with the most counted
comments not yet audited), or the one Carlos names. For every counted comment in it, decide its kind and
act as the table says. Then:

1. `comment-ratchet baseline` to lower the counts (it never raises one), and
   `comment-ratchet audited <folder>`, so the next run moves on: the Keeps
   left there still count, and they stay.
2. Prove it with `proof run`, as `~/.claude/skills/verify` says:
   `comment-ratchet same <base>` (only comments changed, so behavior can't
   have), `comment-ratchet check`, `comment-ratchet count` before and after,
   and the repo's full gates. Code changes, such as a constraint turned into a
   test, go in their own commit and are proven like any change.
3. The PR body's Proof gives a table: each kind and how many comments, the
   ADRs written, the issue drafts, and every Keep that still counts with its
   reason.

## 3. Every PR after

routing.md has every DEEP and TRIVIAL change run `comment-ratchet diff
<base>` and treat each comment it lists as a finding unless it is a Keep. In a
repo with a baseline, the repo's own lint fails on it as well. The dotfiles
repo is exempt: its comments are its documentation.

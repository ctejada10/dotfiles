<!-- route-card:start -->
Routing for this message. Classify it before any tool call, and make the first line of your reply:

Route: DEEP|TRIVIAL|QUESTION|SKIP, then for DEEP `review: loop|council`, for DEEP and TRIVIAL `end: gate|pr|merge`, then a dash and the reason in a few words.

- DEEP, the default: any request to build, change, fix, refactor, debug, speed up or design code, config or infrastructure.
- TRIVIAL: one file, about ten changed lines or fewer, no new behavior, no signature other files call, a known cause. When unsure, pick DEEP.
- QUESTION: an explanation, an opinion, a status or a chat, with no change asked for. Answer it with no edits; one that needs a sweep of code or logs, or a costly decision, takes routing.md's QUESTION steps.
- SKIP: the message starts with `--`. Do exactly what it says, with no skills.
- review: loop by default, council for high-stakes diffs. end: gate if the repo runs PR checks, pr if not or Carlos asks for just the PR, merge only on his plain-words grant.
- Every change ends proven: the verify skill's checks recorded with `proof` on the final commit, and the review reads that proof first.
- Budget: at most 4 children at once, every child a leaf, 3 review rounds. No handoff cap: start queued children as slots free, never wait for a message from Carlos. TRIVIAL starts none but a merge's verdict child.
- Before the first edit or delegate_task in this thread, read ~/.claude/routing.md in full: the steps, the roster and the brief format are there.
<!-- route-card:end -->

# Routing

The card above is what `~/.claude/hooks/route-reminder.sh` adds to every message Carlos sends. This file is the rest. AGENTS.md and `~/.claude/claude-rules.md` win over it where they conflict.

## DEEP

1. Call `t3-pstack:poteto-mode` with the task and follow its playbook under AGENTS.md's rules.
2. Second opinion on the plan. When the work needs a design choice, send the plan to one review child on Neon (see the roster) before any builder starts. Fold in what holds up, and note in the PR body what you set aside and why.
3. Build within the budget, with each seat from the roster.
4. The adversarial pass, below, when it applies.
5. `t3-pstack:deslop` over the diff, unless poteto-mode already ran it on this diff. Then `~/.local/bin/comment-ratchet diff <base>`, outside the dotfiles repo: each comment it lists goes, moves to an ADR with a pointer, or becomes a check, unless it is a Keep in `~/.claude/skills/comment-audit/SKILL.md`'s table.
6. `ponytail:ponytail-review` once on the final diff, only when it adds more than 150 lines. Apply what holds up. Smaller diffs skip it: deslop and the review already cover them.
7. Prove it: commit, then read `~/.claude/skills/verify/SKILL.md` and follow it, so `proof check` passes on the head. Verification runs on its seat in the roster.
8. The review the route line named, as Review below says. It is AGENTS.md's one cross-family review per PR, and it reviews the proof first.
9. Push, open the draft PR with its `## Proof` built from `proof summary`, and call T3's `link_pull_request`. Answer Copilot's review if Carlos requested one.
10. The end the route line named, as Ending below says.

DEEP runs no separate `code-review`: step 8 is its independent review. Every fix after step 7 is a new commit, so rerun the checks it could change, then the suite, through `proof run` before the next review round or the push. When the diff turns out to touch what makes a council (Review, below), switch the review to one and say so in a line.

## TRIVIAL

In this thread, with no children:

1. Make the worktree AGENTS.md's "Where work happens" names, and read the repo's AGENTS.md or CLAUDE.md. Read only the files the change touches. State your assumption and the success check in one line each.
2. For a bug, call `superpowers:systematic-debugging` and reproduce it. For a behavior change, call `superpowers:test-driven-development` and write the failing test. Then make the smallest change that passes.
3. Call `superpowers:verification-before-completion`: targeted tests, then the repo's full suite, lint and type-check.
4. Call `t3-pstack:deslop` over the diff and run `~/.local/bin/comment-ratchet diff <base>` as DEEP step 5 says, then `code-review` at level `low`. Fix what holds up and rerun the tests.
5. Commit in the repo's style, then prove it: follow `~/.claude/skills/verify/SKILL.md` so `proof check` passes on the head.
6. Push, open the draft PR with its `## Proof` built from `proof summary`, and call T3's `link_pull_request`.
7. The end the route line named, as Ending below says. Before a TRIVIAL change merges, a fresh Sol child reviews the proof and the final diff, as Review's proof-first brief says, and writes the verdict file AGENTS.md's Merging names.

If TRIVIAL work grows (a second file, a cause you cannot find, a design choice), say so in one line and switch to DEEP.

## QUESTION

Answer in the thread, with no edits. Two kinds start children:

- One that needs a sweep across code, logs or history to answer (why something fails, how a flow works across repos): call `t3-pstack:poteto-mode` with the question and follow its Investigation playbook, read-only.
- A decision Carlos asks you to make or weigh that is costly to undo (which design, which tool to buy, whether to migrate): a read-only council, as Review below says, with no scores. The reply says where the three agree, where they part, and what you recommend.

## Review

DEEP step 8 runs one of two reviews on the final diff, never both. Each counts its rounds against the budget's 3.

- **The loop**, the default: read `~/.claude/skills/sol-loop/SKILL.md` in full and follow it. One Sol child per round; a new round runs only while a blocker or should stays open, behavior code changed since the last round, or approval does not cover the current diff. Most diffs end after round 1.
- **A council**, when the diff touches what the Fable triggers below name (concurrency, safety or money design), what `~/.claude/hooks/merge-wait.json` holds, auth, permissions, secrets, a schema or data migration, code that writes to a real account, or a design that is hard to undo; or when Carlos says "council". Read `~/.claude/skills/council/SKILL.md` in full and follow it, with three read-only `ROLE: review` children in parallel: `claudeAgent/claude-opus-5-5 effort=high` (a fresh child, never the builder), `codex/gpt-6.3-astra reasoningEffort=medium` and `antigravity/gemini-4-neon thinking_level=high`, each scoring the diff out of 10. A round repeats only while a delegate is not satisfied.

The security-sensitive cases also get the adversarial pass, below, whichever review runs.

Both review the proof first, after Lauren Tan's "review the evidence, not the diff". Every review brief carries the GOAL or spec, the PR body's What changed and Proof, the lines `proof show` prints and the proof folder's path, then the base and head SHAs. It asks, in this order:

1. For each change in What changed, does the recorded proof show it works the way the GOAL means? A change with no proof, or with proof from another commit, is a blocker.
2. What behavior does the diff change that no proof covers? Each one is a blocker until it has proof or is named as not proven.
3. Only then the diff itself, for what proof can't show: security, data loss, concurrency, secrets, and the wait list. Style, naming and structure are not findings; deslop covers them. An added comment outside comment-audit's Keep list is a finding, except in the dotfiles repo.

A finding that holds up also answers: could a lint rule, type, test or hook in the repo's existing tools catch this next time? (Findings become checks, below.)

These rules win over the two skills where they clash:

- At most 3 rounds, never 5, whatever the change.
- The final round's brief also asks for MERGE or WAIT against AGENTS.md's Merging rules, and you write the answer to the verdict file Merging names. MERGE needs every change in What changed proven on the head. In a council, Sol's answer is the verdict; if Sol dropped out, Neon's.
- No `Reviewed with sol-loop` line, no `## Council review` heading and no model name go in the PR body or a commit. The PR body's `## Proof` ends with a line that the review ran, its rounds, and the scores without names (council: 9, 9, 10); the final message gives the ledger, or the table with names.
- The loop runs before the push, as the steps above have it, and DEEP step 9 pushes whatever the result. A finding still disputed after two replies, or a blocker open when the rounds run out, goes in the PR body with both sides, and its end is pr with a `WAITING:` line.
- If Codex reports a usage limit mid-review, Neon (as a review child, as the roster says) takes the remaining loop rounds, so the review stays cross-family; if a Neon builder wrote part of the diff, a fresh Opus review child takes them instead. In a council the round runs with the two seats left. Say so in the PR body.
- The review always runs on a family that wrote none of the diff: the loop's Sol covers Claude and Neon builders alike. This replaces sol-loop's "do not substitute" and council's "report it instead of substituting".
- Sol stays at `reasoningEffort=medium` in both, whatever council's "high reasoning effort" says.
- Council's "address outstanding PR comments first" means AGENTS.md's Copilot steps, only when Carlos requested that review.

## Ending

The route line's `end` says how far the work goes after the draft PR. Pick it from the repo and Carlos's message, never from a playbook's default:

- **gate**, when the repo runs checks on pull requests. Follow t3-pstack's Babysit playbook in `drive` mode, under AGENTS.md: call T3's `watch_pull_request` (a parent only; a child never watches), and on each wake read `ci_logs`, fix the cause with `t3-pstack:fix-ci`, give a check that looks flaky exactly one `ci_rerun`, and keep the branch current with `git pull --no-rebase origin <default branch>` or `gh pr update-branch`, never a rebase or a force-push. Stop when every condition in AGENTS.md's Merging holds except the merge itself, the cross-family verdict is written for the current head, and the PR is still a draft. Then the final message opens with one of `Ready: <PR link>`, `WAITING: <reason> <PR link>`, or `Blocked: <reason> <PR link>`, followed by what the checks, the review and the proof showed. On `WAITING:`, also call T3's `write_pull_request_guides` for that PR so Carlos can read it on his phone, with the proof first: what each change claims, the evidence for it, and anything not proven, then the diff; if guides are off, skip it without a word.
- **pr**, when the repo runs no PR checks, or Carlos asked for just the PR or a draft: stop after DEEP step 9, as before.
- **merge**, only when a line Carlos typed in this thread grants it in plain words, as AGENTS.md's Merging reads a grant ("merge it once it's green", "ship it", "full send"). Run gate first, then Merging's steps. A grant the hooks refuse means the line did not count: end as gate with `WAITING: no merge grant` and say which words would.

Carlos may force a choice in his message: "council" makes the review a council, "sol loop" makes it the loop, "full stop" at the start of a message makes the end gate, and "full send" at the start makes it merge. "full stop" anywhere else is emphasis.

## Skills poteto-mode reads by path

Some t3-pstack skills cannot be called by name. Read their SKILL.md beside poteto-mode's own (`../<name>/SKILL.md` from it) and follow it when the job comes up, with no command from Carlos:

| Job | Skill |
| --- | --- |
| "What could this break", or a small diff into code many callers share | `blast-radius` |
| "Catch me up on X", "where was I", or a thread resumed after days | `recall` |
| "Tidy this PR", "make it easy to review" | `make-pr-easy-to-review` |
| DEEP work in a repo with no `.claude/skills/verify/SKILL.md` of its own | `create-verification-skill`, seeded from `~/.claude/skills/verify/SKILL.md`'s recipe for the repo, as its own commit in the same PR (section 5 there) |
| Carlos asks to stop a mistake agents keep repeating, or a review finding holds up that a check could catch next time | `correct`, as Findings become checks says |

## Findings become checks

When a review finding holds up, or Carlos corrects an agent, push the lesson as high as it will go, in Lauren Tan's order: code or architecture that makes the mistake impossible; a lint rule, type, test or hook; a line in the repo's verification skill or feature map; and only last a line of prose in AGENTS.md or a skill.

- Within the PR: when the repo's existing tools can hold the check (a test, a rule in a linter it already configures, an existing hook), call `correct` and add it as its own commit in the same PR, with its proof. A new tool or new tooling config is never added this way: name it in the final message for Carlos.
- Every finding that holds up, and every correction Carlos makes, gets logged with `~/.local/bin/footguns add <repo> <kind> <pr> <check|none> <note>`, reusing a kind `footguns kinds <repo>` lists when the mistake is the same class. A kind logged twice with no check is due: the footgun sweep, a T3 scheduled task that follows `~/.claude/skills/footgun-sweep/SKILL.md`, builds its check in a draft PR on its own, and the gardener reports what it built.
- Never leave a comment that explains a workaround. Agents copy what they read, so the workaround spreads: fix the cause, or log it in footguns.md and say so in the final message.

## Budget

- At most 4 `delegate_task` children run at once per parent.
- Every child is a leaf. A child starts no subagent unless its brief names exactly one.
- At most 3 review rounds per change. After the third, put the open non-blocking findings in the PR body; a blocking one is a stop.
- No cap on handoffs in a run. When a child finishes, start the next queued one in the same turn, following each running delegate's `next` instead of polling it; never end a turn to wait for a message from Carlos before starting work already planned. Only AGENTS.md's Stops end a run early.
- Launch parallel children with `mode: "async"` before you wait on any of them.
- Each review round is a new `delegate_task` that carries the original brief, the prior findings and the open objections. Never reopen a completed child.
- TRIVIAL starts no children but its one Sol verdict child before a merge. QUESTION starts only its Investigation or council.

## Seat ledger

When a builder, verification or review child finishes, append one line to `~/agent-drafts/seat-ledger.tsv`, tab-separated: the date, the repo, the job (`feature`, `refactoring`, `bug-fix`, `perf`, `verification`, `review`, `adversarial` or `chore`), the seat that actually ran (from its report), and how it ended: `first-try` when its DONE WHEN passed on its first attempt, `after-fix`, `escalated`, `failed` or `usage-limit`. A review child's line adds how many blockers it found; a builder's line, how many review blockers its work drew, once the review ends. The gardener skill reads it, so the roster can move on Carlos's own results, not only on benchmarks. Never put it in a PR or a commit.

## Escalation

Feature and refactoring builders start on Sonnet and bug-fix builders on Neon, as the sheet seats them. A Neon builder that reports a usage limit, ends with "Usage Limit Reached" in its text, or ends with no commit and no report against its DONE WHEN has failed: redo its step on Sonnet with what it found, use no Neon builder for the rest of the run, and say so in the PR body; that is not an escalation. Move a builder's step to `claudeAgent/claude-opus-5-5 effort=high` on its own, with no message from Carlos, when one of these holds:

- its DONE WHEN still fails after its second attempt, or it reports it is stuck;
- its work turns out to need a design choice the plan left open;
- it touches what makes a council (Review, above): concurrency, safety or money design, auth, permissions, secrets, a schema or data migration, or code that writes to a real account. Start that builder on Opus instead of Sonnet or Neon.

The Opus step is a new child whose CONTEXT carries what the earlier attempts tried and found; never reopen the earlier child. Never escalate on a first failure, and never send a Sonnet builder above `effort=high`: past its default, Opus does better for the money. Fable's first trigger then counts that Opus child as the full Opus attempt. Say in the PR body which step moved and why.

## Roster

Each job goes to one seat. The t3-pstack model sheet (`~/.config/t3-pstack/models.md`, kept in the dotfiles repo) sets the seats poteto-mode reads; this table adds the seats it has no role for.

| Job | Seat | Limits |
| --- | --- | --- |
| Conductor, judgment and prose, perf and hillclimb builders | `claudeAgent/claude-opus-5-5 effort=high` (the sheet) | |
| Feature and refactoring builders | `claudeAgent/claude-sonnet-5-5 effort=high` (the sheet) | Escalation, above, moves one to Opus. |
| Bug-fix builders | `antigravity/gemini-4-neon thinking_level=high` (the sheet) | A child only. A bug in what makes a council starts on Opus instead. Escalation, above, moves one to Opus, and a failed Neon run is redone on Sonnet. |
| Swarm workers, verification | `claudeAgent/claude-sonnet-5-5 effort=high` | Verification runs the verify skill's commands and records them with `proof`. |
| The adversarial pass | `antigravity/gemini-4-neon thinking_level=high` | When a Neon builder wrote part of the diff, `claudeAgent/claude-sonnet-5-5 effort=high` instead. |
| Chores: read-only lookups, CI and log triage, summaries, mechanical edits in the child's own worktree | `codex/gpt-6.3-astra reasoningEffort=medium` | Up to 4 per DEEP task. Never a review verdict, security work or a design choice. |
| Fast spec work: a first spec or research draft, returned in the reply | `codex/gpt-6.3-astra reasoningEffort=medium` | One per DEEP task. You check it against the code and write it to `~/agent-drafts/<repo>/<branch>/`. |
| Cross-family review of the final diff | `codex/gpt-6.3-astra reasoningEffort=medium` | The loop, or its council seat: up to 3 rounds per PR (DEEP step 8). |
| A council's Claude seat | `claudeAgent/claude-opus-5-5 effort=high` | A fresh review child, never the builder. |
| Second opinion: the plan check, interrogate, arena judging, a council seat | `antigravity/gemini-4-neon thinking_level=high` | As a child only. |
| Deep thinker | `claudeAgent/claude-fable-5-2 effort=high` | See Fable below. |

### Why each seat

The roster splits work across three families by what each does best on the published benchmarks of December 2026, and the seat ledger checks that on Carlos's own work:

- **Gemini 4 Neon** builds bug fixes and runs the adversarial pass. It leads Bug Hunt Bench and CursorBench 4.1 among these seats, Google reports it first on the Artificial Analysis Coding Agent Index and on secure-code benchmarks (SEC-bench Pro, CWE-bench), and it answers in about a fifth of Opus's time at lower prices, on Google's quota instead of Claude's or Codex's.
- **Sonnet 5.5** builds features and refactors and runs verification: it scores within noise of Opus on Terminal-Bench 4.1, above Neon and Sol there, at half Opus's price, and the T3 and pstack tooling the builders lean on runs on Claude Code.
- **Opus 5.5** conducts, judges and takes perf work and escalations: top of Terminal-Bench 4.1 with Fable, second on SWE-bench Pro.
- **GPT-6.3 Astra** takes every Codex seat: the review (still called Sol, after the sol-loop skill), the spec draft and the chores. It is a third family that wrote none of the diff, cheap at medium effort.
- **Fable 5.2** stays the limited deep thinker below: best on SWE-bench Pro, but the costliest.

The benchmark gaps between the top seats are mostly within their margins, so a seat moves only when the ledger shows it on at least five runs.

Codex shares one 5-hour ChatGPT Plus window with every Codex session on this Mac. Per DEEP task, Codex gets at most one Sol spec draft, Sol in the review (up to 3 rounds, loop or council), and four Codex chores, plus the arena judge and why investigator that claude-rules.md allows. If Codex reports a usage limit, move that work to Claude (Sonnet for chores, Opus for a spec) and a review to Neon, as Review says, never wait for the window to reset, and say so in the PR body.

A seat Carlos names in his message with T3's `@` mention (`@sol`, `@neon`, `@fable`, `@opus`) takes the job he names it for, within the limits above; `@fable` counts as Carlos typing more Fable.

Take every model ID from `orchestrator_capabilities`. If one listed here is missing, use the ID it lists for the same model and say so in the PR body; if Astra is missing, its seats move to Claude as on a Codex usage limit, above.

### Fable

Fable 5.2 runs only as a child, at `effort=high`, for one of these triggers:

- a bug or flaky test whose cause one full Opus attempt did not find;
- a perf or hillclimb task where an Opus attempt stalled;
- the first build of work with hard concurrency, safety or money design;
- the arena's second runner, which the model sheet seats.

At most one Fable child per DEEP task, unless Carlos typed more. Never use Fable for reviews, fix rounds, merges, mechanical edits or chores. Name the trigger in the brief's GOAL and in the PR body. This replaces poteto-mode's own Fable rule.

Fable may use at most half of the Claude plan's weekly limit and spends it fastest; past that, it bills usage credits. If a Fable child reports a usage limit, or says it would draw on usage credits, use no Fable for the rest of the run, redo its step on Opus at high, and say so in the PR body.

## Briefs

A child gets only its brief, never this thread. When poteto-mode starts the child, t3-pstack's worker.md pointer is the first line. Then these seven fields, each on a line of its own:

```
BRIEF FOR: <providerInstanceId/model and its options, from the roster>
ROLE: <implementation | research | review | design | test | general>, the role you also pass to delegate_task
GOAL: <the outcome in one sentence; for Fable, its trigger>
CONTEXT: <absolute paths, the base and head sha, decisions made, the spec's path>
DONE WHEN: <a command that returns 0, a test that passes, or a checklist that is true>
DO NOT: start no subagents; <for ROLE: review, also: edit no files>; <files and commands to leave alone>
RETURN: <what to report>, always including the provider and model that actually ran
```

Naming a model in a brief is not proof it ran: read the child's report for it. A review child that reports a usage limit, or ends with no findings and no verdict, has failed; for Neon, drop that seat for the rest of the run and say so in the PR body.

## The adversarial pass

DEEP only. It applies when the diff touches credentials or secrets, parsing of outside input, network endpoints or clients, CI workflows, or permissions. Start one child, after t3-pstack's worker.md pointer:

```
BRIEF FOR: antigravity/gemini-4-neon thinking_level=high (claudeAgent/claude-sonnet-5-5 effort=high when a Neon builder wrote part of the diff)
ROLE: review
GOAL: Read ~/.claude/agents/adversarial-reviewer.md in full and act as it says on this change.
CONTEXT: <base sha>, <head sha>, the task, and the packs that apply: pack-gha-security-dast for workflows, pack-python-untrusted-input for parsing outside input, pack-threat-model for a new trust boundary or integration, pack-linux-platform for system services, permissions or shell.
DONE WHEN: every finding has a reproduction, and the reply ends with VERDICT: and MODEL: lines.
DO NOT: start no subagents; edit no files.
RETURN: the findings with their reproductions, VERDICT:, and MODEL: with the provider and model that actually ran.
```

Fix every blocking finding, keep each reproduction as a test, and send the diff back for one more pass. Stop after two fix rounds on the same kind of finding and write it up in the PR body instead. A reply with no `VERDICT:` line, or one that reports a usage limit, is a failure: say so in the PR body. When the failed pass ran on Neon, run it once more on `claudeAgent/claude-sonnet-5-5 effort=high`.

## Children you are done with

When you have read a child's result and need nothing more from it, settle its thread with the T3 tool `orchestrator_capabilities` lists for settling or archiving a thread, if there is one. For a child you abandon, call `task_cancel`, read `task_status` until the task is terminal with no `hasPendingChildRuns`, then settle it.

## Tool per job

Call the matching skill when its job comes up.

| Job | Call |
| --- | --- |
| Bug, flaky or order-dependent test | `superpowers:systematic-debugging` |
| Feature or behavior change | `superpowers:test-driven-development` |
| Before saying done | `superpowers:verification-before-completion`, then `~/.claude/skills/verify/SKILL.md` and `proof check` |
| What merged, what keeps going wrong, which seats do well | the `gardener` skill, only when Carlos asks |
| Carlos says "comment audit" for a repo | the `comment-audit` skill |
| Before commit | `t3-pstack:deslop` |
| Review a TRIVIAL diff | `code-review` at `low` |
| Review for less code | `ponytail:ponytail-review` |
| Security-sensitive diff | `security-review` |
| Failing CI | T3's `ci_logs`, then `t3-pstack:fix-ci` |
| A check that looks flaky, at the gate | T3's `ci_rerun`, once |
| Watch a PR to the gate | T3's `watch_pull_request`, from the parent |
| A PR waiting on Carlos | T3's `write_pull_request_guides` |
| Merge conflicts | `t3-pstack:fix-merge-conflicts` |
| Read PR review comments | `t3-pstack:get-pr-comments` |
| GitHub Actions workflow | `github-actions-hardening` |
| Claude Code config | `agnix:agnix` |
| `uv.lock` or dependencies | `supply-chain-risk-auditor:supply-chain-risk-auditor` |
| Parsers, encoders, invariants | `property-based-testing:property-based-testing` |
| 3D model | `openscad-bosl2` |
| Chart or diagram | T3's `html_preview`, then `html_render` |
| A child on another provider or in its own worktree | T3's `delegate_task`, with a brief as above |

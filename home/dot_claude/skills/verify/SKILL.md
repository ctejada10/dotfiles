---
name: verify
description: Use before calling a change done, before a review round and before a merge, to prove the change works on its final commit and record the proof with ~/.local/bin/proof. Also use when a repo has no verification skill yet, to seed one.
---

# verify

Carlos reviews the proof, not the diff. This skill is how a change gets its
proof: run the real thing the way a user or the machine would, on the final
commit, and record what happened with `~/.local/bin/proof`. It follows Lauren
Tan's verification skills: a fixed set of commands per repo, run the same way
every time, plus a feature map that says how to reach each feature.

## 1. Find the repo's own skill

If the repo has `.claude/skills/verify/SKILL.md`, read it in full and follow
it instead of the recipes below; its `feature-map.md` beside it says how to
reach each feature. Otherwise use the recipe for the repo below, and if the
work is DEEP, seed the repo's own skill (section 5) as its own commit in the
same PR.

## 2. Decide what proves this change

Write one line per change in the PR's What changed: the behavior it claims,
and the check that would show it. Prove the behavior that motivated the
change, not a passing build:

| Change | Proof |
| --- | --- |
| Bug fix | The reproduction from the TDD step, which failed before and passes now, plus the suite |
| Feature | The feature used the way a user reaches it (the feature map says how), plus the suite |
| Refactor | The behavior it must keep: the suite, and the same command's output before and after |
| UI | A screenshot or short recording of each screen it changed, plus the suite |
| Config or infra | A dry run or diff of what it would change on each machine or role it touches |
| Docs only | The repo's lint or link check if it has one; say "docs only" in Proof |

A check you can't run here (it needs another machine, a real account or a
secret this Mac doesn't hold) is not proof: name it in Proof as not proven,
and the merge waits for Carlos.

## 3. Run it on the final commit

`proof` is `~/.local/bin/proof`; call it by that path when a shell doesn't
have `~/.local/bin` on its PATH. Commit first. Records count only for the commit they ran on and only when no
tracked file was changed.

```
proof run <label> -- <command> [args...]     # a command: output, exit code and HEAD recorded
proof add <label> <file> <note>              # a screenshot, recording, trace or rendered file
proof check                                  # exit 0 when the head's proof holds
proof summary                                # lines to build the PR body's ## Proof from
```

Use short, stable labels (`suite`, `lint`, `repro-tabs`, `web-home`,
`chezmoi-diff`), so the same check has the same label across PRs. A new commit
needs its checks run again; rerun only what the new commit could change, then
the suite. Never write a proof line that `proof` didn't record.

## 4. Recipes

Run the targeted checks first, then the full gates. Use the exact commands.

### dotfiles

What each part does, and what proves a change to it:

| Path | Proof |
| --- | --- |
| Any change | `proof run suite -- bash tests/run.sh` |
| `home/` files chezmoi applies | `proof run apply-twice -- bash tests/apply-twice.sh` (throwaway homes, every role this OS takes) and `proof run roles -- bash tests/check-roles.sh` |
| zsh files | `proof run zsh -- bash tests/zsh-baseline.sh` |
| a hook in `home/dot_claude/hooks/` | its own test, `proof run <hook> -- bash tests/<hook>.sh` |
| `routing.md`, the model sheet | `proof run sheet -- bash tests/check-model-sheet.sh` and `proof run tstack -- bash tests/check-tstack.sh` |
| `ansible/` | `proof run ansible -- bash tests/ansible.sh`; the server playbook itself runs only in CI, so name it as proven by CI's playbook job |
| macOS settings, the Dock, Finder, Amethyst | their tests (`dock.sh`, `finder-view.sh`, `amethyst.sh`); the real apply runs only on a Mac, so say which Mac it was proven on |
| `~/.local/bin` tools | their test in `tests/`, and the tool's own `--help` or a run in a throwaway home |

Never run `chezmoi apply` on the mini's real home. `chezmoi --source <worktree> diff`
shows what an apply would change: keep its output with
`proof run chezmoi-diff -- chezmoi --source <worktree> diff`.

### hurin

- `proof run suite -- make test`, then `proof run lint -- make lint`. A subset needs `--no-cov`.
- Web: start `PYTHONPATH=src uv run gunicorn -b 127.0.0.1:8000 hurin.web.app:app` in the background, then
  `proof run web-<route> -- curl -fsS -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8000/<route>` for each
  route the change touches, and a Playwright screenshot of each page it changes kept with `proof add`. Stop the
  server after.
- Jobs and integrations: prove them only through the test suite, whose fixtures sandbox every real account.
  Never run a job, the scheduler or `docker compose up` to see what it does: they post to Monarch, delete from
  Plex and Trakt, write to the vault and notify Carlos's phone.

### rivendell

- `proof run suite -- make test`, then `proof run lint -- make lint`.
- The compose files: `proof run compose -- make check-compose`, which needs Docker, and
  `proof run stacks -- uv run pytest tests/test_stacks.py`. There is no coverage plugin, so never add `--no-cov`.
- The stack runs only on the server, so what a change does to the running containers can't be proven here:
  name it as not proven, and the merge waits for Carlos when it changes images, services, volumes or secrets.

### scripts

- `proof run suite -- uv run pytest`.
- The CLI: `proof run help-<command> -- uv run scripts <command> --help` for each command the change touches.
  Never run a command that calls the hurin API (each call spends a single-use nonce) or another live service.
- There is no CI, so every merge here waits for Carlos; the proof is what he reads.

### cad-a11y

- The mini has no conda, so run it in Docker: `docker compose up -d --build`, then for each page the change
  touches, a Playwright screenshot kept with `proof add`, and an axe run kept with `proof run axe-<page>`.
  Stop it with plain `docker compose down`, never `-v`: the volumes hold study data with no backup.
- Tests: `proof run suite -- docker compose run --rm <app service> python -m pytest -q` when the compose file
  has a service that can run them; otherwise name the suite as proven by CI.

### Any other repo

Read its AGENTS.md, CLAUDE.md, Makefile or CI config for its gates and run them through `proof run`. Then
start the thing the way a user would (a CLI's command, a server's endpoint, an app's screen) and record that too.

## 5. Seed the repo's own skill

Lauren Tan's verification skills have two parts, and the repo should own both:

1. **A fixed command per check** in `.claude/skills/verify/SKILL.md`: the recipe above, made exact for this
   repo, with any script it needs in `.claude/skills/verify/bin/`. Agents run it as written instead of writing
   a new script each session, so a check measures the same thing every time.
2. **A feature map**, `.claude/skills/verify/feature-map.md`: every feature as a user sees it, how to reach it
   (the command, the URL, the keys, the element to click), what it should do, and which check proves it.

Use t3-pstack's `create-verification-skill` to draft it, seeded from this repo's recipe above, as its own
commit in the PR. `.claude/` is on every repo's wait list, so that PR waits for Carlos: he approves each repo's
verification skill once. After that, any PR that adds or changes a feature updates the feature map in the same
PR, so it never goes stale.

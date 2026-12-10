# deckOS

New repository; there is no application code, build or tests yet.

## Layout
- `.claude/`: Claude Code setup (hooks, `reviewer` agent, `onboard` and `task-brief` skills).

## Commands
- Build: none yet
- Test: none yet
- Lint/format: none configured
Do not invent commands. The PR that adds the first code must also: fill in this section with
the exact commands, add CI that builds and tests on every PR (templates:
github.com/efegunay/ai-dev-architecture `templates/ci/`), and set up
`.claude/hooks/pre-commit-check.sh`. If cloud (Linux) sessions cannot build it, say so here and
write "not built or tested; CI runs it" in PRs.

## Done means
- Run the brief's acceptance command (or let CI run it) and quote the result in the PR.
- The PR's CI is green, once CI exists. Red: fix it, at most 2 rounds, then stop and report.
- Existing tests are locked (`.claude/hooks/test-lock.sh`). Fix code, not tests, unless the
  brief says "Tests: may change". New test files are fine.

## Risky areas (say so in the brief; reviewer looks harder)
- None yet. Add exact paths here when auth, data, network or privileged code appears.
- Network, pairing, auth and action code must follow `docs/security.md` (wire format: `docs/protocol.md`).

## Compact instructions
When compacting, keep: the brief and its acceptance command, the latest failing test output,
the current diff summary and open review findings. Drop file dumps already acted on.

## Code style
- Match the surrounding code. Record the chosen style here with the first code.

## Git
- Branch: `type/short-description`, type one of feat, fix, chore, docs, refactor, test
  (e.g. `fix/login-timeout`). If the platform assigns the branch name and you cannot pick
  your own, keep the assigned name.
- Commit subject and PR title: Conventional Commits, `type: imperative summary` in English,
  at most 70 chars (e.g. `fix: retry login after timeout`). Same types as branches, plus
  ci/build/perf; an optional scope is fine (`fix(auth): ...`). Body says what and why.
  One logical change per commit.
- Work on a branch and open a PR; never force-push or rewrite main.
- Before opening a PR, run the `reviewer` agent on the diff and fix BLOCKING findings.

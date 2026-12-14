---
name: devir
description: Compresses an active PR session into a <=35-line ignored .agents/handoff.md for safe, low-token continuation in a fresh chat.
---
TRIGGER: User invokes `/devir`.

PROCEDURE:
1. Inspect `git rev-parse --abbrev-ref HEAD`, `git rev-parse --short HEAD`, and `git status --short --untracked-files=all`.
2. If `.agents/handoff.md` already exists for a DIFFERENT branch or unrelated goal, DO NOT silently overwrite it; ask user to confirm overwrite or keep it.
3. Write `.agents/handoff.md` (HARD LIMIT: <=35 lines; NO secrets, NO raw logs, NO code blocks, NO large diffs) using this schema:

PR_GOAL: <1-sentence goal>
BRANCH: <current branch>
BASE_COMMIT: <short HEAD SHA>
WORKTREE_STATE: <1-line summary of staged/unstaged/untracked changes>
COMPLETED:
  - <finished items>
DECISIONS_LOCKED:
  - <finalized decisions + brief basis; conditional on evidence>
DO_NOT_RETRY:
  - <failed approaches + evidence/reason, or "none">
OPEN_ISSUES:
  - <failing checks, open findings, or incomplete work, or "none">
LAST_VERIFY: <last command + scope, or "none">
VERIFY_STATUS: <PASSED | FAILED | NONE | STALE>
NEXT_STEPS:
  1. <next concrete step + target path>
NEXT_VERIFY_COMMAND: <first command to run next>

4. Reply in 1 concise Turkish sentence confirming `.agents/handoff.md` is saved and telling user to start a fresh chat and type `devam`.

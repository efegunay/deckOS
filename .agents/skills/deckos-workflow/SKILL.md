---
name: deckos-workflow
description: >-
  Token-efficient development and PR workflow for deckOS. Use when starting a
  feature, bug fix, refactor, or PR on deckOS to scope work, minimize context
  and build cost, check security/protocol impact, and run the exact required
  verification commands.
---

# deckOS Development Workflow

## 1. Scope & Risk Check (Before Editing)

- Classify the task first:
  - **Small & clear** (single-file fix, copy/doc tweak, mechanical edit): skip deep exploration and move straight to execution.
  - **Multi-file, ambiguous, or risky**: investigate read-only, clarify open decisions once, then hand off a concrete plan.
- Check if the change touches a risky area from `GEMINI.md` (pairing/auth/TLS, `Protocol.swift`, `Input.swift`, `ActionRunner`, local sockets/HTTP listeners, Keychain, untrusted parsers, signing/Sparkle, `.github/workflows/`). If yes, read the relevant section of `docs/security.md` (and `docs/protocol.md` for wire changes) before editing and cite rule numbers in code comments.
- For SwiftUI changes (`Apps/DeckHost/`, `Apps/DeckRemote/`), also consult `swiftui-expert-skill` and `swiftui-pro`.
- **Surface relevant Antigravity skills & slash commands (1–2 lines, only when helpful):** Before starting non-trivial work, if any Antigravity built-in/workspace skill (e.g. `swiftui-expert-skill`, `swiftui-pro`, `run-workflow`, `generative_ui`, `conversations`, `automation`) or user slash command (`/plan`, `/grill-me`, `/boost`, `/teamwork`, `/compact`, `/browser`, `/schedule`, `/goal`) clearly fits the task, name it briefly with a one-line reason. Do not list unused ones on simple tasks.

## 2. Token & Context Discipline

- **Delegate broad exploration:** If a task needs scanning many files or unfamiliar subsystems, delegate read-only discovery to the `research` subagent so raw file dumps do not bloat the main conversation.
- **Read targeted slices:** Use `grep` / line ranges on large files instead of reading whole files unnecessarily; batch independent read-only calls in parallel.
- **Avoid redundant checks:** Do not re-read files already in context or run builds for untouched targets.

## 3. Minimal Verification Matrix

Run only what matches the changed paths:

| Changed paths | Required checks |
|---|---|
| `Packages/DeckCore/**` | `swift build --package-path Packages/DeckCore` & `swift test --package-path Packages/DeckCore` (also build `DeckHost` and `DeckRemote` when public API changes) |
| `Apps/DeckHost/**` | `xcodebuild build -project deckOS.xcodeproj -scheme DeckHost -destination 'generic/platform=macOS' CODE_SIGNING_ALLOWED=NO` |
| `Apps/DeckRemote/**` | `xcodebuild build -project deckOS.xcodeproj -scheme DeckRemote -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO` |
| `project.yml` | `xcodegen generate` first, then affected app scheme(s) |
| Any tracked code, UI text, or `.md` | `python3 scripts/check-english.py` |

Note: If `swift test` hits a macOS sandbox module-cache write error, pass `CLANG_MODULE_CACHE_PATH=/tmp/clang-cache` or run the test step outside the sandbox if needed.

## 4. Handoff & PR Checklist

- Work on a `type/short-description` branch; never force-push or rewrite `main`.
- If the shared workspace has concurrent edits or another branch checked out, create a clean temporary worktree (`git worktree add /tmp/<name> <branch>`), verify and commit only the scoped files there, and clean it up (`git worktree remove`) afterwards.
- Keep existing tests intact (tests are locked; modifying existing tests requires explicit `Tests: may change` PR authorization per `AGENTS.md`); add new tests for new logic.
- Run `git diff --check` before committing; use English Conventional Commits (<= 70 chars).
- In the PR description, include: what changed and why, exact verification command results, any `docs/security.md` / `docs/protocol.md` updates, and any manual Mac/iPad/iPhone test steps needed.
- Update the conversation title via the `conversations` skill to include the PR number (e.g. `Short task summary (#123)`).
- When asked to merge on green CI: run `gh pr checks <PR> --watch`, verify all checks succeed, inspect Codex/PR review comments (fix or answer real P0/P1 findings and leave security findings for the owner's decision per `CLAUDE.md`), then merge with `gh pr merge <PR> --squash --delete-branch` (and remove any temporary worktree).
- When asked to archive the conversation at completion, call `UpdateConversation` with `{"annotations": {"archived": true}}` as the final step after the PR is merged.

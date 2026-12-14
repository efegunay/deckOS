# deckOS: notes for Codex

Project guide: `CLAUDE.md` (layout, commands, risky areas). Design: `docs/protocol.md`,
`docs/security.md`. Code comments cite the rule they implement (`security.md K4`).

## Code Review Rules

- Treat `docs/security.md` as the spec. Flag any change that breaks a rule there, above all
  K1 (the iPad only sends input), K3 (network data never reaches a command line), K4 (scripts
  stay off until enabled on the Mac), K6 (narrow pre-auth surface) and K8 (action limits).
- Look harder at the files under "Risky areas" in `CLAUDE.md`: pairing and auth, input checks,
  listeners and sockets (127.0.0.1 only, peer checks), Keychain, untrusted file/JSON/script
  output, the action runner, and the self-hosted CI runner (`scripts/ci-runner.sh`, `runs-on`).
- Flag a wire format change that `docs/protocol.md` does not describe, and a changed existing
  test (tests are locked unless the PR says "Tests: may change").
- Do not comment on style or formatting.

## Shared Agent Workflow
- **Precedence:** Repository-specific policies, security/protocol docs, locked-test rules, and CI gates ALWAYS override generic defaults below.
- **Scopes & Verification:**
  - Stack: Swift 5.10 / SwiftUI (macOS 14.2+ DeckHost, iPadOS/iOS 17+ DeckRemote; DeckCore pure Foundation + Linux XCTest; XcodeGen)
  - Layout: `Packages/DeckCore/` (core package & tests), `Apps/DeckHost/`, `Apps/DeckRemote/`, `project.yml`, `docs/`, `scripts/`
  - Verify Scopes: `Packages/DeckCore/**` -> `swift build --package-path Packages/DeckCore` & `swift test --package-path Packages/DeckCore`; `Apps/DeckHost/**` -> `xcodebuild build -project deckOS.xcodeproj -scheme DeckHost -destination 'generic/platform=macOS' CODE_SIGNING_ALLOWED=NO`; `Apps/DeckRemote/**` -> `xcodebuild build -project deckOS.xcodeproj -scheme DeckRemote -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO`; `project.yml` -> `xcodegen generate` before app builds; tracked code/docs/UI text -> `python3 scripts/check-english.py`; DeckCore public API changes also require DeckHost and DeckRemote builds.
  - High-Risk Paths / Policies: `docs/security.md` (K1–K8 authoritative), `docs/protocol.md` (wire format), `docs/config.md`, `CLAUDE.md` "Risky areas" (pairing/auth/TLS, `Protocol.swift`, `Input.swift`, `ActionRunner.swift`, `127.0.0.1` listeners/sockets, Keychain, untrusted parsers, Sparkle/signing scripts, `.github/workflows/*.yml`), locked existing tests (`.claude/hooks/test-lock.sh`; edits require PR note "Tests: may change")
- **Surface:** Direct chat for work; `/devir` to hand off long PRs; `/bitir` (or `/bitir fast`) for closure. 1 PR = 1 fresh chat. Interactive chat replies in concise Turkish; code, docs, commits, PR drafts, and PR reviews in English.

## Execution Scope Lock
Rules below apply ONLY to modification requests. For pure Q&A, explanations, or brainstorming: DO NOT run git/verify commands, plans, or subagents.

## Defaults & Minimal Diff (Subject to Repo Precedence)
- **Minimal Diff:** Smallest change meeting the goal; no unrelated refactors, renames, or formatting sweeps.
- **Local Patterns & Existing Deps:** Mirror nearby code; add no new packages or speculative abstractions unless requested.
- **Narrow First, Full at Closure:** Run targeted checks during iteration; run all applicable integrated checks before closure.

## Discovery, Routing & Handoff
- **Handoff Resume:** On a coding task or `devam`, if `.agents/handoff.md` exists, validate `BRANCH`, `BASE_COMMIT`, and worktree state before reusing; do not auto-reuse or overwrite mismatched handoffs. Treat prior decisions/failures as conditional on evidence.
- **Discovery Chain:** Current structural index (e.g., Trail-Code MCP if active) -> targeted native search -> bounded source reads. Verify consequential assumptions against source; stop retrying unavailable tools.
- **Ambiguity Gate:** If scope spans multiple modules/policies AND behavior is materially ambiguous, present a <=3-bullet plan (max 2 short questions) before editing.
- **Routing:** Prefer warm direct edits for small, ambiguous, sensitive, or already-read work. Delegate to `hydrogen-worker` ONLY when deterministic, high-output, and net-beneficial (accounting for spec, integration, verification, and likely repair cost).
  - Parallelize ONLY when `WRITE_SCOPE`s are disjoint, shared contracts/APIs are fixed in advance, tasks have no cross-dependencies or artifact collisions, and combined verification is defined upfront. Pass `VERIFY: skip_parallel` to parallel workers; primary agent verifies integrated result.
  - Fallback: If subagent routing, `model: flash`, or clean context is unsupported, execute sequentially in the primary agent.
  - Failure Recovery: Inspect partial diffs on `PARTIAL`/`BLOCKED`; retry at most once only if cause is addressable, else take over directly.
- **Learnings:** Never auto-write `.trail/` files.

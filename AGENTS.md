# deckOS: notes for Codex

Project guide: `CLAUDE.md` (layout, commands, risky areas). Design: `docs/protocol.md`,
`docs/security.md`. Code comments cite the rule they implement (`security.md K4`).

## Code Review Rules

- Treat `docs/security.md` as the spec. Flag any change that breaks a rule there, above all
  K1 (the iPad only sends input), K3 (network data never reaches a command line), K4 (scripts
  stay off until enabled on the Mac), K6 (narrow pre-auth surface) and K8 (action limits).
- Look harder at the files under "Risky areas" in `CLAUDE.md`: pairing and auth, input checks,
  listeners and sockets (127.0.0.1 only, peer checks), Keychain, untrusted file/JSON/script
  output, the action runner, and `.github/workflows/*.yml` (public repo, fork PRs run them, no secrets).
- Flag a wire format change that `docs/protocol.md` does not describe, and a changed existing
  test (tests are locked unless the PR says "Tests: may change").
- Do not comment on style or formatting.

## Shared Agent Workflow
- **Precedence:** Repository-specific policies, security/protocol docs, locked-test rules, and CI gates ALWAYS override generic defaults below.
- **Verification:** the commands in `CLAUDE.md` "Commands" for the paths you changed, plus `python3 scripts/check-english.py` for tracked code/docs/UI text; DeckCore public API changes also require DeckHost and DeckRemote builds.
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

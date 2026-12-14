---
name: bitir
description: Runs mandatory local PR closure—change inventory, risk escalation, final integrated verification, optional trail check, single-pass local Codex review, two-dimensional completion status, safe handoff cleanup, and English commit/PR draft.
---
TRIGGER: User invokes `/bitir` (standard) or `/bitir fast` / `/bitir hizli` / `/bitir hızlı` (fast mode). <!-- tr-ok -->

PROCEDURE:
1. **Complete Change Inventory (Never Skipped):**
   - Run `git status --short --untracked-files=all`, `git diff --stat`, and `git diff --cached --stat`.
   - Flag leftover `TODO`, debug prints, or changes violating repository policies (e.g., locked tests, missing required docs).
   - Classify risk by behavioral effect and repository policy (NOT file extension alone):
     - **HIGH-RISK:** auth, credentials, pairing, listeners, scripts, sensitive input, security/protocol contracts, CI/build config, agent instructions, executable examples, or any repo-defined sensitive path (even 1-line edits).
     - **PROSE-ONLY:** pure non-executable documentation with no policy/protocol/CI/agent impact.
   - Fast mode may skip ONLY optional work on non-high-risk changes; it MUST NOT bypass applicable verification or mandatory review on high-risk changes.

2. **Mandatory Final Integrated Verification:**
   - Determine all applicable local verification scopes from repository config (e.g., package tests AND separate app builds where changed).
   - Reuse prior evidence ONLY if inputs, dependencies, environment, and scope are unchanged since that run. Any edit invalidates affected evidence.
   - Execute all missing/stale required checks. Record exact command, scope, outcome, and any environment limitation. Never infer success from empty output, started processes, or worker claims.

3. **Optional Trail-Code Check:**
   - If `trail` CLI exists, `.trail/` is non-empty, and change is not prose-only (and not fast-mode low-risk): run `trail check`. Record `PASSED`, `FINDINGS_REMAIN`, `FAILED`, `UNAVAILABLE`, or `SKIPPED_BY_POLICY`. Never hand-edit `.trail/` learnings; note intentional overrides in commit text.

4. **Independent Local Review (`codex review --uncommitted`):**
   - Skip (`SKIPPED_BY_POLICY`) ONLY for prose-only changes or non-high-risk fast mode when repository policy permits.
   - Run `codex review --uncommitted` read-only (covers staged, unstaged, and untracked files; NEVER alter Git index silently).
   - Record explicit state: `PASSED`, `FINDINGS_REMAIN`, `FAILED`, `UNAVAILABLE`, or `SKIPPED_BY_POLICY`. Timeout or missing CLI is `FAILED`/`UNAVAILABLE`, never approval.
   - Fix substantive bugs/regressions; keep owner-only security decisions open. Re-run invalidated checks after fixes. Re-run review at most once more (max 2 total passes) only if fixes were material or high-risk.

5. **Two-Dimensional Completion Status & Handoff Retirement:**
   - **Local Closure:** `BLOCKED` (failed required check or open blocking finding) > `UNVERIFIED` (missing required evidence, no known failure) > `READY` (all required local gates verified).
   - **Merge Eligibility:** Report hosted CI, GitHub PR review, and owner approvals separately as external/pending; NEVER infer hosted pass from local checks.
   - Remove `.agents/handoff.md` ONLY if Local Closure is `READY` AND handoff matches current branch/goal; otherwise retain it.

6. **Draft Output (NEVER run `git commit` or `git push`):**
   - Inspect only targeted `git diff -U2` hunks as needed.
   - Produce: (a) concise Turkish status summary (`Local Closure` + `Merge Eligibility` + review/check states), (b) English Conventional Commit draft, (c) English PR draft (`## Summary`, `## Verification`, `## Risks / Open Items`), and (d) concise Turkish 1-line reminder to open a fresh chat after committing.

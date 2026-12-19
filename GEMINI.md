# deckOS — Project Rules

Stream Deck-like controller: Mac menu bar host (`DeckHost`, macOS 14.2+) + iPad/iPhone remote (`DeckRemote`, iPadOS/iOS 17+).
Specs: `docs/security.md`, `docs/protocol.md`, `docs/config.md`, `docs/integrations-design.md`.

## Security & Protocol (Non-Negotiable)

- Treat `docs/security.md` as the authoritative spec (it wins over `docs/protocol.md` on conflict).
- Never violate K1–K8:
  - **K1:** Remote only sends input (only exceptions: single-use `prompt.answer`, Face ID–gated `claude.compose`, and host-given `claude.select`/`page.request`). No command, script, path, URL, or action definition ever comes from the network.
  - **K2–K3:** Actions live only in Mac config; network data never enters a shell/AppleScript command or template.
  - **K4:** Script actions and imported `claude.reply` actions stay disabled until explicitly enabled on the Mac.
  - **K5:** No privilege escalation (no root helper, `sudo`, launchd daemon, or SUID binary).
  - **K6–K8:** Narrow pre-auth surface (8 KiB, 10 s); release held keys and MIDI note-off on disconnect/layout change; enforce action limits (30 s timeout, max 4 concurrent, Mac confirmation for irreversible system actions).
- Update `docs/protocol.md` for any wire format change and `docs/security.md` for any security/capability change. Cite implemented rules in comments (e.g. `security.md K4`, `protocol.md 6.4`).
- Extra care in risky areas: pairing/auth/TLS pinning, input validation, local sockets & HTTP listeners (`127.0.0.1` only, peer uid/pid checks), Keychain, `ActionRunner`, untrusted external parsers (MIDI/SysEx, Accessibility labels, AppleScript, Open-Meteo, Claude/Codex hooks/JSON-RPC), Sparkle/signing scripts, and `.github/workflows/*.yml` (public repo — no secrets, no self-hosted runners).

## Architecture & SwiftUI

- **`Packages/DeckCore/`:** Pure Foundation, builds and tests on Linux (`XCTest`). No third-party dependencies on Apple platforms (`apple/swift-crypto` is Linux-only). Public model types are `Codable`, `Equatable`, `Sendable`.
- **`Apps/DeckHost/` & `Apps/DeckRemote/`:** Use `@Observable` for state objects. The two app targets do not share UI code.
- **Responsive layout:** Handle iPad, compact iPad windows (Slide Over, Split View, small Stage Manager windows), and iPhone via `horizontalSizeClass` and available width — not device idiom. Code that differs between macOS and iOS goes behind `#if os()` (`CLAUDE.md` "UI work"). Respect Dynamic Type, VoiceOver, Reduce Motion, and >= 44 pt touch targets.
- **Generated files:** Do not hand-edit `deckOS.xcodeproj`, `Apps/*/Info.plist`, or `Apps/*/*.entitlements`; edit `project.yml` and regenerate with `xcodegen generate`.
- **Style:** Match surrounding Swift code (4-space indent, ~110-col lines).

## Language & Localization

- Chat in the user's language (Turkish by default).
- All code, comments, UI strings, commit messages, and tracked Markdown docs must be **English** (`scripts/check-english.py` runs in Linux CI; mark intentional exceptions with `tr-ok`). Turkish UI translations belong only in `Localizable.xcstrings`.

## Testing & Verification

- Do not weaken or alter existing tests just to make changes pass. Only modify existing tests when the user explicitly requests it or behavior intentionally changes (and call it out). Add new tests for new logic.
- Run the relevant checks before finishing:
  - `DeckCore` changes: `swift test --package-path Packages/DeckCore`
  - Any code/doc/UI text change: `python3 scripts/check-english.py`
  - `Apps/**` or `project.yml` changes: `xcodegen generate`, then unsigned `xcodebuild` for the affected scheme (`DeckHost` on `generic/platform=macOS`, `DeckRemote` on `generic/platform=iOS Simulator`).

## Git

- Work on a branch (`type/short-description`: `feat`, `fix`, `chore`, `docs`, `refactor`, `test`). Never force-push or rewrite `main`.
- If the main working tree holds unrelated uncommitted edits or another active branch from a parallel session, do not switch branches or mix commits there — isolate the PR in a temporary `git worktree` and remove it after merging.
- Commit subjects: Conventional Commits in English, imperative, <= 70 chars (`type(scope): summary`). One logical change per commit.

## Conversation Titles

- Once the goal of a conversation is clear, rename the current conversation using the `conversations` skill (`UpdateConversation`) to a short, descriptive title (3–6 words).
- When working on or opening a PR, include its number in the title (e.g. `Logic mixer AX support (#126)`).
- When the user asks to archive the conversation after finishing, set `annotations.archived = true` via the `conversations` skill (`UpdateConversation`) only after all edits, merges, and final responses are complete.

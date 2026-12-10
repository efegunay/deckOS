# deckOS

Stream Deck-like controller: Mac host (DeckHost, macOS 14.2+) + iPad remote (DeckRemote,
iPadOS 17+). Design: `docs/protocol.md`, `docs/security.md`.

## Layout
- `Packages/DeckCore/`: Swift package, protocol messages, input validation, config and action
  models. Pure Foundation, builds on Linux. Tests in `Packages/DeckCore/Tests/`.
- `Apps/DeckHost/`, `Apps/DeckRemote/`: app skeletons. `project.yml` is the XcodeGen spec; the
  `.xcodeproj` and `Info.plist` files are generated, not committed.
- `.claude/`: Claude Code setup (hooks, `reviewer` agent, `onboard` and `task-brief` skills).

## Commands
- DeckCore build: `swift build --package-path Packages/DeckCore`
- DeckCore test: `swift test --package-path Packages/DeckCore`
- Cloud (no swift installed): `docker run --rm -v "$PWD/Packages/DeckCore:/pkg" -w /pkg swift:6.1-noble bash -c "swift build --scratch-path /tmp/b && swift test --scratch-path /tmp/b"`
  (start `dockerd` first if `docker info` fails).
- Apps (macOS only): `xcodegen generate`, then `xcodebuild build -project deckOS.xcodeproj -scheme DeckHost -destination 'generic/platform=macOS' CODE_SIGNING_ALLOWED=NO`
  (`-scheme DeckRemote -destination 'generic/platform=iOS Simulator'` for iPad). Cloud sessions
  cannot build the apps; CI does.
- Lint/format: none configured
- CI: `DeckCore (Linux)` on every PR; `Apps (macOS)` only when `Apps/**` or `project.yml` change.
- `.claude/hooks/pre-commit-check.sh` runs before `git commit`: whitespace check, and DeckCore
  build + tests when DeckCore files are staged.

## Done means
- Run the brief's acceptance command (or let CI run it) and quote the result in the PR.
- The PR's CI is green, once CI exists. Red: fix it, at most 2 rounds, then stop and report.
- Existing tests are locked (`.claude/hooks/test-lock.sh`). Fix code, not tests, unless the
  brief says "Tests: may change". New test files are fine.

## Risky areas (say so in the brief; reviewer looks harder)
- Add exact paths here when auth, data, network or privileged code appears.
- `Packages/DeckCore/Sources/DeckCore/Protocol.swift` (pre/post-auth allow list, limits),
  `Input.swift` (input validation), `HostConfig.swift` (import disables scripts),
  `Actions.swift` (script and value-taking actions): security rules K1, K3, K4, K8.
- Network, pairing, auth and action code must follow `docs/security.md` (wire format: `docs/protocol.md`).

## Compact instructions
When compacting, keep: the brief and its acceptance command, the latest failing test output,
the current diff summary and open review findings. Drop file dumps already acted on.

## Code style
- Match the surrounding code. Swift, 4-space indent, lines up to ~110 columns.
- DeckCore: Foundation only, no third-party dependencies; public model types are
  `Codable`, `Equatable`, `Sendable`. Tests use XCTest (runs on Linux).
- Comments cite the rule they implement (`protocol.md 6.4`, `security.md K4`).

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

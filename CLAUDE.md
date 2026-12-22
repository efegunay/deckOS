# deckOS

Stream Deck-like controller: Mac host (DeckHost, macOS 14.2+) + iPad remote (DeckRemote,
iPadOS 17+). Design: `docs/protocol.md`, `docs/security.md`; config format `docs/config.md`.
App integrations (FL Studio, Logic…) follow `docs/integrations-design.md`.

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
  (start `dockerd` first if `docker info` fails; behind the cloud proxy also pass
  `--network host -e HTTPS_PROXY -e GIT_SSL_CAINFO=/ca.crt -v "$SSL_CERT_FILE:/ca.crt:ro"`, the hook does).
- Apps (macOS only): `xcodegen generate`, then `xcodebuild build -project deckOS.xcodeproj -scheme DeckHost -destination 'generic/platform=macOS' CODE_SIGNING_ALLOWED=NO`
  (`-scheme DeckRemote -destination 'generic/platform=iOS Simulator'` for iPad). Cloud sessions
  cannot build the apps; CI does.
- Install DeckHost on the Mac (Developer ID + notarize, team in project.yml): `scripts/install-host.sh [--update]`;
  one-time setup in `docs/release.md`. Publish a .dmg + Sparkle update: `scripts/release-host.sh [version]`. iPad: `scripts/install-remote.sh [--update]` (paid team, devicectl).
- Lint/format: none configured
- CI: `DeckCore (Linux)` on every PR; `Apps (macOS)` only when `Apps/**` or `project.yml` change,
  on GitHub-hosted `macos-15` (free: the repo is public, MIT). No self-hosted runner on a public repo.
- `.claude/hooks/pre-commit-check.sh` runs before `git commit`: whitespace check, and DeckCore
  build + tests when DeckCore files are staged.

## Done means
- Run the brief's acceptance command (or let CI run it) and quote the result in the PR.
- The PR's CI is green, once CI exists. Red: fix it, at most 2 rounds, then stop and report.
- Codex reviews every PR on GitHub (rules in `AGENTS.md`). Before merging, read its comments:
  fix real P0/P1 findings or answer why not; a security finding stays open until Efe decides.
- Existing tests are locked (`.claude/hooks/test-lock.sh`). Fix code, not tests, unless the
  brief says "Tests: may change". New test files are fine.

## Risky areas (say so in the brief; reviewer looks harder)
- Add exact paths here when auth, data, network or privileged code appears.
- `Packages/DeckCore/Sources/DeckCore/Protocol.swift` (pre/post-auth allow list, limits),
  `Input.swift` (input validation), `HostConfig.swift` (import disables scripts),
  `Actions.swift` (script and value-taking actions): security rules K1, K3, K4, K8.
  `Icons.swift`, `KeySymbols.swift` (icon request limits, remote hash check, fixed symbol table;
  protocol.md 7.4).
- `DeckCrypto.swift`, `Pairing.swift`, `HostSession.swift`, `RemoteSession.swift`,
  `HostCertificate.swift` (DeckCore): pairing, auth, pre-auth limits, input checks (security.md 4, K1, K6, K7).
- `DeckCore/SourceAddress.swift`, `Apps/DeckHost/NetworkInterfaces.swift`: source address filter and VPN
  access (security.md 7, 9).
- `.github/workflows/*.yml`: public repo, fork PRs run them; no secrets, no self-hosted runner.
- `scripts/install-host.sh`, `project.yml` entitlements (Developer ID, notarize, keychain access group;
  security.md 4.1, 14); `scripts/release-host.sh`, `Apps/DeckHost/AppUpdater.swift`, `SU*` keys in
  `project.yml` (Sparkle updates, EdDSA key, release feed; security.md 14.2).
- `Apps/DeckHost/HostServer.swift`, `HostIdentity.swift`, `HostStore.swift`,
  `ActionRunner.swift`, `MixrClient.swift`, `OBSClient.swift` (listener, Keychain, devices.json/config.json, action
  runner, confirm prompt, permissions, Mixr socket client); `DeckCore/Mixr.swift` (Mixr API, security.md 8); `DeckCore/OBS.swift` and `OBSClient.swift`
  (obs-websocket on 127.0.0.1, OBS password in the Keychain, security.md 5.12); `DeckCore/MIDIOSC.swift`, `FLStudioMixer.swift`, `FLStudioFeedback.swift`, `FLStudioDetail.swift`,
  `Apps/DeckHost/FLStudioScript.swift` (FL Studio script, its untrusted answers), `DeckCore/AbletonLive.swift`,
  `Apps/DeckHost/AbletonScript.swift` (Ableton Live Remote Script, its untrusted SysEx), `DeckCore/LogicPro.swift`
  and the "deckOS Logic" port in `OutputSender.swift` (Mackie Control to Logic, its untrusted input),
  `Apps/DeckHost/OutputSender.swift` (CoreMIDI source, OSC UDP only to local addresses, held notes, security.md 5.13); `Apps/DeckRemote/RemoteConnection.swift`, `RemoteKeychain.swift`
  (pinning, device key).
- `DeckCore/LayoutVariants.swift` (per-screen page layouts sent to remotes; display only, protocol.md 7.1, K1);
  `DeckCore/LayoutMigration.swift`, `DefaultConfig.swift`, `HostStore.addMissingLayouts` (writes config.json at launch/Reload: backup, add only;
  config.md "Layouts after an update"); `DeckCore/NewLayout.swift`, `HostStore.useNewLayout`
  ("Use New Layout…": backup, replaces default pages, moves user keys; config.md "Use New Layout").
- `DeckCore/PageEditing.swift`, `Apps/DeckHost/PageEditorView.swift`, `PageEditorInspector.swift`: the Mac page
  editor writes config.json (validate, stale check, backup; no scripts or Claude replies, K2, K4; config.md "Page Editor").
- `DeckCore/Dynamic.swift`, `DynamicPages.swift`, `Apps/DeckHost/DesktopMonitor.swift`, `WindowMover.swift`:
  dynamic pages, app quit, window moves (security.md 5.1, protocol.md 7.5).
- `DeckCore/Dashboard.swift`, `NeedsYou.swift`, `Apps/DeckHost/ClaudeUsageMonitor.swift` (untrusted status
  line files, bridge script; security.md 5.2, protocol.md 7.6); `DeckCore/ClaudeTokens.swift`,
  `Apps/DeckHost/OTLPReceiver.swift` (local OTLP/HTTP listener on 127.0.0.1, security.md 5.3);
  `DeckCore/ClaudeSessions.swift` (Claude Code hook events, untrusted, security.md 5.4);
  `DeckCore/Push.swift` and the push route in `OTLPReceiver.swift` (token, untrusted pushed values,
  security.md 5.11).
- `DeckCore/ClaudeSettings.swift`, `Apps/DeckHost/SetupAssistant.swift`:
  first-run setup window, writes `~/.claude/settings.json` after a shown diff (backup),
  permission requests (security.md 5.2, 10).
- `DeckCore/ClaudePermission.swift` (permission prompt rules, prompt registry, hook script and its
  fixed output), `prompt.*` handling in `HostSession.swift`/`RemoteSession.swift`,
  `Apps/DeckHost/ClaudePermissionServer.swift` (Unix socket, peer uid, stale socket),
  `Apps/DeckHost/ClaudeUsageMonitor.swift` (installs the hook script), `Apps/DeckRemote/PromptCard.swift`:
  answering Claude Code permission prompts from the iPad (security.md 5.5, K1 exception, protocol.md 7.7).
- `DeckCore/ClaudeNewSession.swift` (folder rule, fixed script), `Apps/DeckHost/ClaudeLauncher.swift` (writes
  the `.command` file, opens Terminal/iTerm): new Claude Code session from the iPad (security.md 5.18).
- `DeckCore/ClaudeReply.swift` (reply text rule, helper registry and target, MCP lines),
  `claude.*` handling in `HostSession.swift`, `Apps/DeckHost/ClaudeChannelServer.swift`
  (`run/channel.sock`, peer uid/pid/executable checks), `ClaudeChannelHelper.swift` (DeckHost
  `--claude-channel` mode, entry point): fixed replies into Claude Code over channels (security.md 5.16).
- `DeckCore/NowPlaying.swift` (fixed AppleScript, untrusted script output, cover URL allow list),
  `part` in `Input.swift`/`HostSession.swift`, `Apps/DeckHost/NowPlayingMonitor.swift` (osascript,
  cover download via `BoundedDownloader.swift`): Now Playing card (security.md 5.6, protocol.md 6.1, 7.6).
- `DeckCore/Weather.swift` (Open-Meteo URLs and allow list, untrusted forecast JSON),
  `Apps/DeckHost/WeatherMonitor.swift`, `BoundedDownloader.swift` (the host's internet requests):
  weather tile (security.md 5.7).
- `DeckCore/CalendarTile.swift`, `Apps/DeckHost/CalendarMonitor.swift`: calendar data, titles hidden
  over VPN (security.md 5.9).
- `DeckCore/Codex.swift`, `Apps/DeckHost/CodexUsageMonitor.swift`: runs the user's `codex app-server`,
  fixed paths and lines, untrusted JSON-RPC output (security.md 5.15).
  `DeckCore/CodexHooks.swift`, `CodexActivity.swift`, `CodexPage.swift`, `Apps/DeckHost/CodexSetup.swift`,
  the `/v1/codex/hooks` route in `OTLPReceiver.swift`: Codex hook script, writes `~/.codex/hooks.json`,
  adds the Codex page to config.json (security.md 5.15).
- `DeckCore/Meeting.swift`, `Apps/DeckHost/MeetingMonitor.swift`: Zoom/Teams/Meet meeting keys, untrusted Accessibility labels and window
  titles, only booleans leave the Mac, never a start-share key (security.md 5.20).
- `DeckCore/FinalCut.swift` and the Final Cut action in `Apps/DeckHost/ActionRunner.swift`:
  fixed shortcuts scoped to the frontmost Final Cut process (security.md 5.21, K1 and K8).
- Network, pairing, auth and action code must follow `docs/security.md` (wire format: `docs/protocol.md`).

## Code map
- `demo/index.html` is a clickable map of the code. Its text is Turkish on purpose; content lives only in `demo/harita.js`.
- At the end of every task, before the commit: update only the entries your change affects and add the task first in
  `gorevler` (`node demo/denetle.mjs gorev` prints it; `commit` = the subject main gets: commit subject,
  same as the PR title, + ` (#N)`; fix N once the PR is open).
- `node demo/denetle.mjs | grep -v '^UYARI'` must end with "Harita güncel" (warnings about unlisted functions <!-- tr-ok -->
  are expected). No secrets or personal data in the map.

## Compact instructions
When compacting, keep: the brief and its acceptance command, the latest failing test output,
the current diff summary and open review findings. Drop file dumps already acted on.

## Code style
- Match the surrounding code. Swift, 4-space indent, lines up to ~110 columns.
- DeckCore: Foundation only, no third-party dependencies (exception: apple/swift-crypto, Linux only,
  security.md 12); public model types are
  `Codable`, `Equatable`, `Sendable`. Tests use XCTest (runs on Linux).
- Comments cite the rule they implement (`protocol.md 6.4`, `security.md K4`).

## UI work (SwiftUI)
- Arayüz (SwiftUI) işlerinde her zaman hem swiftui-expert-skill hem swiftui-pro skill'ini birlikte uygula. DeckOS macOS, iPad ve iPhone'da çalışır: her ekran için üç platformdaki davranışı ayrı düşün, platforma özel kodu #if os() ile ayır. <!-- tr-ok -->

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

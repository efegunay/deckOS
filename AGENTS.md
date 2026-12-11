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

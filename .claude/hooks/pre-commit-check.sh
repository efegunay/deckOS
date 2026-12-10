#!/bin/bash
# PreToolUse hook (Bash): before a `git commit`, check what is staged.
#  - Always: no whitespace errors or conflict markers (git diff --cached --check).
#  - If DeckCore files are staged: swift build + swift test, natively or via Docker
#    (swift:6.1-noble, the same image as CI). If neither is available, warn and let CI run it.
# Exit 2 blocks the commit and shows the message to Claude.
input="$(cat)"
cmd="$(printf '%s' "$input" | grep -oE '"command" *: *"([^"\\]|\\.)*"' | head -1)"
printf '%s' "$cmd" | grep -qE 'git( +-[Cc] +[^ ]+)* +commit' || exit 0

root="${CLAUDE_PROJECT_DIR:-.}"
cd "$root" || exit 0

if ! out="$(git diff --cached --check 2>&1)"; then
  printf 'Blocked: staged changes have whitespace errors or conflict markers:\n%s\n' "$out" >&2
  exit 2
fi

# The hook runs before the whole command, so `git add -A && git commit` or `git commit -a`
# has not staged anything yet: then also look at unstaged and untracked DeckCore files.
changed="$(git diff --cached --name-only)"
if printf '%s' "$cmd" | grep -qE 'git( +-[Cc] +[^ ]+)* +add|commit[^&;|]* -[a-zA-Z]*a'; then
  changed="$changed
$(git status --porcelain -- Packages/DeckCore)"
fi
printf '%s' "$changed" | grep -q 'Packages/DeckCore/' || exit 0

pkg="Packages/DeckCore"
if command -v swift >/dev/null 2>&1; then
  run=(bash -c "swift build --package-path $pkg && swift test --package-path $pkg")
elif command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  # DeckCore fetches swift-crypto: pass an HTTPS proxy and its CA through when one is set.
  net=()
  if [ -n "${HTTPS_PROXY:-}" ]; then
    net=(--network host -e HTTPS_PROXY="$HTTPS_PROXY")
    ca="${SSL_CERT_FILE:-$HOME/.ccr/ca-bundle.crt}"
    [ -f "$ca" ] && net+=(-v "$ca:/ca.crt:ro" -e GIT_SSL_CAINFO=/ca.crt)
  fi
  run=(docker run --rm "${net[@]}" -v "$PWD/$pkg:/pkg" -w /pkg swift:6.1-noble
       bash -c "swift build --scratch-path /tmp/build && swift test --scratch-path /tmp/build")
else
  echo "pre-commit-check: no swift or docker here; DeckCore not built locally, CI runs it." >&2
  exit 0
fi

if ! out="$("${run[@]}" 2>&1)"; then
  printf 'Blocked: DeckCore build or tests failed:\n%s\n' "$(printf '%s' "$out" | tail -40)" >&2
  exit 2
fi
exit 0

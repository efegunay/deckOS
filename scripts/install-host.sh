#!/bin/bash
# Build DeckHost (the deckOS Mac app) in Release and install it to /Applications, so it runs
# without Xcode. Run the same command again to update.
#
#   ./scripts/install-host.sh            build this clone as it is
#   ./scripts/install-host.sh --update   first switch to main and pull (clean tree only)
#
# Needs macOS 14.2+, Xcode 16+ (signed in to your Apple account: Xcode > Settings > Accounts)
# and XcodeGen (brew install xcodegen).
#
# Signing: the same team and "Apple Development" identity as an Xcode Run (project.yml
# DEVELOPMENT_TEAM; override with DECKOS_TEAM=XXXXXXXXXX). The installed copy then has the same
# code identity as the Xcode build, so macOS keeps its Keychain access (the host key, so the
# paired iPad keeps working; security.md 4.1, 6) and its Accessibility permission.
# Set DECKOS_INSTALL_DIR to install somewhere else (e.g. ~/Applications).
set -euo pipefail

say() { printf '\033[1m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[33mwarning:\033[0m %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

update=0
for arg in "$@"; do
    case "$arg" in
        --update) update=1 ;;
        -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown option: $arg (see --help)" ;;
    esac
done

INSTALL_DIR="${DECKOS_INSTALL_DIR:-/Applications}"
case "$INSTALL_DIR" in
    /*) ;;
    *) die "DECKOS_INSTALL_DIR must be an absolute path (got: $INSTALL_DIR)." ;;
esac
APP_NAME="DeckHost"

[ "$(uname)" = "Darwin" ] || die "DeckHost is a macOS app; run this on a Mac."

os="$(sw_vers -productVersion)"
IFS=. read -r major minor _ <<< "$os.0"
if [ "$major" -lt 14 ] || { [ "$major" -eq 14 ] && [ "${minor:-0}" -lt 2 ]; }; then
    die "DeckHost needs macOS 14.2 or newer (this Mac has $os)."
fi

if ! xcode="$(xcodebuild -version 2> /dev/null)"; then
    die "xcodebuild does not work. Install Xcode from the App Store, open it once, then run:
  sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
fi
xcode_major="$(printf '%s\n' "$xcode" | awk '/^Xcode /{split($2, v, "."); print v[1]; exit}')"
if [ -n "$xcode_major" ] && [ "$xcode_major" -lt 16 ]; then
    die "DeckHost needs Xcode 16 or newer (found: $(printf '%s\n' "$xcode" | head -1))."
fi
command -v xcodegen > /dev/null || die "XcodeGen is missing. Run: brew install xcodegen"

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ -f "$root/project.yml" ] || die "Run this from a deckOS clone (no project.yml in $root)."
cd "$root"

if [ "$update" -eq 1 ]; then
    [ -z "$(git status --porcelain)" ] || die "--update needs a clean tree; commit or stash first."
    say "Updating to the latest main"
    git fetch --quiet origin main
    git switch --quiet main
    git merge --quiet --ff-only origin/main || die "main has local commits; update it by hand."
fi
branch="$(git rev-parse --abbrev-ref HEAD 2> /dev/null || echo '?')"
commit="$(git rev-parse --short HEAD 2> /dev/null || echo '?')"
[ "$branch" = "main" ] || warn "building branch '$branch', not main (use --update for main)."

team_args=()
if [ -n "${DECKOS_TEAM:-}" ]; then
    [[ "$DECKOS_TEAM" =~ ^[A-Z0-9]{10}$ ]] || die "DECKOS_TEAM must be a 10-character team ID."
    team_args=("DEVELOPMENT_TEAM=$DECKOS_TEAM")
    expected_team="$DECKOS_TEAM"
else
    expected_team="$(awk '/^ *DEVELOPMENT_TEAM:/{print $2; exit}' project.yml)"
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
log="$work/build.log"

say "Generating the Xcode project"
xcodegen generate --quiet > "$log" 2>&1 || { tail -20 "$log" >&2; die "xcodegen failed."; }

say "Building $APP_NAME (Release, $branch @ $commit). This takes a minute or two."
if ! xcodebuild -project deckOS.xcodeproj -scheme "$APP_NAME" -configuration Release \
        -destination 'generic/platform=macOS' -derivedDataPath "$work/build" \
        -allowProvisioningUpdates "${team_args[@]+"${team_args[@]}"}" build > "$log" 2>&1; then
    grep -E "error:|Signing|provisioning" "$log" | head -20 >&2 || true
    tail -15 "$log" >&2
    die "Build failed (lines above). A signing error usually means Xcode is not signed in to the
  account of the team in project.yml (Xcode > Settings > Accounts)."
fi
app="$work/build/Build/Products/Release/$APP_NAME.app"
[ -d "$app" ] || die "Build finished but $app is missing."

# Never install an ad-hoc or unsigned copy: macOS would treat it as a different app and the
# installed DeckHost could not read its own Keychain key (the iPad would need pairing again).
codesign --verify --strict "$app" 2> /dev/null || die "The built app's signature does not verify."
sig="$(codesign -dvv "$app" 2>&1)"
team="$(printf '%s\n' "$sig" | awk -F= '/^TeamIdentifier=/{print $2}')"
authority="$(printf '%s\n' "$sig" | awk -F= '/^Authority=/{print $2; exit}')"
if [ -z "$team" ] || [ "$team" = "not set" ]; then
    die "The build is not signed with a team; set DEVELOPMENT_TEAM in project.yml or DECKOS_TEAM."
fi
[ "$team" = "$expected_team" ] || die "The build is signed by team $team, expected $expected_team."
case "$authority" in
    "Apple Development:"*) ;;
    *) die "The build is signed by '$authority', expected an Apple Development identity (as Xcode Run)." ;;
esac
say "Signed: $authority (team $team)"

target="$INSTALL_DIR/$APP_NAME.app"
# A different code identity than the installed copy (another certificate or team) would lose
# its Keychain key and permissions; stop instead of breaking the pairing.
if [ -d "$target" ] && [ -z "${DECKOS_ALLOW_NEW_IDENTITY:-}" ]; then
    new_req="$(codesign -d -r- "$app" 2>&1 | sed -n 's/^#* *designated => //p')"
    old_req="$(codesign -d -r- "$target" 2>&1 | sed -n 's/^#* *designated => //p')"
    if [ -n "$old_req" ] && [ "$new_req" != "$old_req" ]; then
        die "The new build's code identity differs from the installed copy:
  installed: $old_req
  new:       $new_req
macOS would treat it as another app (Keychain key, permissions). If that is intended, run
again with DECKOS_ALLOW_NEW_IDENTITY=1."
    fi
fi

if pgrep -x "$APP_NAME" > /dev/null; then
    # A signal, not an Apple Event: "quit app" would make macOS ask for Automation permission.
    say "Quitting the running $APP_NAME"
    pkill -TERM -x "$APP_NAME" 2> /dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x "$APP_NAME" > /dev/null || break; sleep 0.5; done
    pkill -KILL -x "$APP_NAME" 2> /dev/null || true
fi

mkdir -p "$INSTALL_DIR" 2> /dev/null || true
[ -w "$INSTALL_DIR" ] || die "Cannot write to $INSTALL_DIR. Set DECKOS_INSTALL_DIR=~/Applications and run again."
say "Installing to $target"
# Copy first, then swap, so a failed copy leaves the old app in place.
rm -rf "$target.new"
ditto "$app" "$target.new"
rm -rf "$target"
mv "$target.new" "$target"

say "Opening $APP_NAME"
open "$target"
cat << MSG

DeckHost ($commit) is in the menu bar (the grid icon). Xcode can stay closed.
- To start it at login: open the menu and turn on "Girişte aç".
- If macOS asks whether DeckHost may use its Keychain key, choose "Always Allow".
- To update later: $root/scripts/install-host.sh --update
MSG

#!/bin/bash
# Build DeckHost (the deckOS Mac app), sign it with Developer ID, notarize it and install it to
# /Applications, so it runs without Xcode. Run the same command again to update.
#
#   ./scripts/install-host.sh                 build this clone as it is
#   ./scripts/install-host.sh --update        first switch to main and pull (clean tree only),
#                                             then run the updated script
#   ./scripts/install-host.sh --skip-notarize sign and install, but no notarization and no .dmg
#   ./scripts/install-host.sh --new-identity  allow replacing a copy signed another way (once,
#                                             when moving from an Apple Development build)
#
# Needs macOS 14.2+, Xcode 16+ signed in to the team's paid Apple account (Xcode > Settings >
# Accounts), the "Developer ID Application" certificate in the login Keychain, XcodeGen
# (brew install xcodegen) and, for notarization, a notarytool profile (see docs/release.md).
#
# Signing (security.md 4.1, 14): Developer ID with the team in project.yml (override with
# DECKOS_TEAM=XXXXXXXXXX). The host key lives in the data protection Keychain under the team's
# keychain access group, so every later build of this team, Xcode Run included, finds the same
# key and the paired iPad keeps working. Notary profile name: DECKOS_NOTARY_PROFILE (default
# deckos-notary). Set DECKOS_INSTALL_DIR to install somewhere else (e.g. ~/Applications).
#
# Updates (security.md 14.2): if the Mac's Keychain has the Sparkle key (made once by
# scripts/release-host.sh), its public key goes into the app and the copy updates itself from
# the release feed; without it the copy builds as before and never updates itself. The build
# number is the commit count of HEAD, so a newer main always has a higher one. DECKOS_VERSION
# sets the version shown (default: MARKETING_VERSION in project.yml).
set -euo pipefail

say() { printf '\033[1m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[33mwarning:\033[0m %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

update=0
notarize=1
new_identity=0
rest=()
for arg in "$@"; do
    case "$arg" in
        --update) update=1; continue ;;
        --skip-notarize) notarize=0 ;;
        --new-identity) new_identity=1 ;;
        -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown option: $arg (see --help)" ;;
    esac
    rest+=("$arg")
done

INSTALL_DIR="${DECKOS_INSTALL_DIR:-/Applications}"
case "$INSTALL_DIR" in
    /*) ;;
    *) die "DECKOS_INSTALL_DIR must be an absolute path (got: $INSTALL_DIR)." ;;
esac
APP_NAME="DeckHost"
BUNDLE_ID="com.efegunay.deckos.host"
# "Open at Login" launch agent (LoginItem.swift): launchd restarts DeckHost after a crash.
AGENT_LABEL="com.efegunay.deckos.host.agent"
NOTARY_PROFILE="${DECKOS_NOTARY_PROFILE:-deckos-notary}"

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
    # Xcode rewrites Package.resolved on every build: put that build noise back before the check.
    git checkout -q -- Packages/DeckCore/Package.resolved 2> /dev/null || true
    [ -z "$(git status --porcelain)" ] || die "--update needs a clean tree; commit or stash first."
    say "Updating to the latest main"
    git fetch --quiet origin main
    git switch --quiet main
    git merge --quiet --ff-only origin/main || die "main has local commits; update it by hand."
    # bash keeps reading the old copy of this file: run the pulled one instead.
    exec "$root/scripts/install-host.sh" "${rest[@]+"${rest[@]}"}"
fi
branch="$(git rev-parse --abbrev-ref HEAD 2> /dev/null || echo '?')"
commit="$(git rev-parse --short HEAD 2> /dev/null || echo '?')"
[ "$branch" = "main" ] || warn "building branch '$branch', not main (use --update for main)."

target="$INSTALL_DIR/$APP_NAME.app"
# Another code identity than the installed copy loses its macOS permissions, and a copy from
# before Developer ID (login Keychain) also its host key: the iPad must pair once again.
# Checked here first (cheap) and again on the built app below.
if [ -d "$target" ] && [ "$new_identity" -eq 0 ]; then
    installed="$(codesign -dvv "$target" 2>&1 || true)"
    case "$(printf '%s\n' "$installed" | awk -F= '/^Authority=/{print $2; exit}')" in
        "Developer ID Application:"*) ;;
        *) die "The installed DeckHost is not signed with Developer ID (an older build).
macOS treats the new copy as another app. Once, when moving to Developer ID, this is expected:
the iPad pairs again and macOS asks for permissions again (docs/release.md). To go on, run:
  $root/scripts/install-host.sh --new-identity" ;;
    esac
fi

team_args=()
if [ -n "${DECKOS_TEAM:-}" ]; then
    [[ "$DECKOS_TEAM" =~ ^[A-Z0-9]{10}$ ]] || die "DECKOS_TEAM must be a 10-character team ID."
    team_args=("DEVELOPMENT_TEAM=$DECKOS_TEAM")
    team="$DECKOS_TEAM"
else
    team="$(awk '/^ *DEVELOPMENT_TEAM:/{print $2; exit}' project.yml)"
fi
[[ "$team" =~ ^[A-Z0-9]{10}$ ]] || die "No team ID in project.yml (DEVELOPMENT_TEAM) or DECKOS_TEAM."

# Fail before a long build: the certificate, and the notary profile (needs the network).
identities="$(security find-identity -v -p codesigning 2> /dev/null || true)"
# Signed by hash: after a renewal two certificates share the name and the name is ambiguous.
sign_hash="$(awk -v t="($team)\"" '/"Developer ID Application: / && index($0, t) {print $2}' \
    <<< "$identities" | tail -1)"
[ -n "$sign_hash" ] || die "No \"Developer ID Application\" certificate for team $team in the Keychain.
  Create it in Xcode > Settings > Accounts > Manage Certificates > + > Developer ID Application
  (see docs/release.md)."
if [ "$notarize" -eq 1 ]; then
    xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" > /dev/null 2>&1 \
        || die "The notarytool profile '$NOTARY_PROFILE' is missing or does not work. Create it once:
  xcrun notarytool store-credentials $NOTARY_PROFILE --apple-id <your Apple ID> --team-id $team
  (it asks for an app-specific password from account.apple.com; see docs/release.md), or run
  again with --skip-notarize."
fi

work="$(mktemp -d)"
# Xcode resolves DeckCore's packages again and rewrites Packages/DeckCore/Package.resolved; that
# is build noise, so put it back if it was clean, or the next --update or release sees a dirty tree.
resolved="Packages/DeckCore/Package.resolved"
resolved_was_clean=0
git diff --quiet -- "$resolved" 2> /dev/null && resolved_was_clean=1
restore_resolved() {
    [ "$resolved_was_clean" -eq 0 ] || git checkout -q -- "$resolved" 2> /dev/null || true
}
trap 'rm -rf "$work"; restore_resolved' EXIT
log="$work/build.log"

say "Generating the Xcode project"
xcodegen generate --quiet > "$log" 2>&1 || { tail -20 "$log" >&2; die "xcodegen failed."; }

# Swift packages (Sparkle) go into build/spm, so scripts/release-host.sh finds Sparkle's tools.
spm="$root/build/spm"
xcodebuild -resolvePackageDependencies -project deckOS.xcodeproj -scheme "$APP_NAME" \
    -clonedSourcePackagesDirPath "$spm" > "$log" 2>&1 \
    || { tail -20 "$log" >&2; die "Could not fetch the Swift packages (network?)."; }
version_args=("CURRENT_PROJECT_VERSION=$(git rev-list --count HEAD)")
if [ -n "${DECKOS_VERSION:-}" ]; then
    [[ "$DECKOS_VERSION" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || die "DECKOS_VERSION must look like 1.2.3."
    version_args+=("MARKETING_VERSION=$DECKOS_VERSION")
fi
# Only the public key is read; the private key stays in the Keychain (security.md 14.2).
sparkle_key="$("$spm/artifacts/sparkle/Sparkle/bin/generate_keys" -p 2> /dev/null | tail -1 || true)"
if [[ "$sparkle_key" =~ ^[A-Za-z0-9+/]{43}=$ ]]; then
    version_args+=("DECKOS_SPARKLE_PUBLIC_KEY=$sparkle_key")
else
    sparkle_key=""
    # release-host.sh: a release without the key would strand every copy installed from it.
    [ "${DECKOS_REQUIRE_SPARKLE_KEY:-0}" != 1 ] || die "Could not read the Sparkle key (Keychain prompt denied?)."
    warn "no Sparkle key in the Keychain: this copy will not update itself (docs/release.md)."
fi

build_failed() {
    grep -E "error:|Signing|provisioning|[Pp]rofile" "$log" | head -20 >&2 || true
    tail -15 "$log" >&2
    die "$1 failed (lines above). A signing error usually means Xcode is not signed in to the
  account of team $team (Xcode > Settings > Accounts)."
}

say "Building $APP_NAME (Release, $branch @ $commit). This takes a minute or two."
archive="$work/$APP_NAME.xcarchive"
xcodebuild -project deckOS.xcodeproj -scheme "$APP_NAME" -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$work/build" \
    -archivePath "$archive" -clonedSourcePackagesDirPath "$spm" -allowProvisioningUpdates \
    "${team_args[@]+"${team_args[@]}"}" "${version_args[@]}" archive > "$log" 2>&1 || build_failed "The build"

# Export re-signs with Developer ID; Xcode makes the Developer ID provisioning profile that
# allows the keychain access group (security.md 4.1).
say "Signing with Developer ID"
cat > "$work/export.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>developer-id</string>
    <key>signingStyle</key><string>automatic</string>
    <key>teamID</key><string>$team</string>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$work/export.plist" \
    -exportPath "$work/export" -allowProvisioningUpdates > "$log" 2>&1 || build_failed "Signing"
app="$work/export/$APP_NAME.app"
[ -d "$app" ] || die "Export finished but $app is missing."
[ -f "$app/Contents/Library/LaunchAgents/$AGENT_LABEL.plist" ] \
    || die "The app has no launch agent plist (project.yml copyFiles; security.md 14.1)."

# Never install a copy signed another way: it would not reach the host key (security.md 4.1).
codesign --verify --strict --deep "$app" 2> /dev/null || die "The app's signature does not verify."
sig="$(codesign -dvv "$app" 2>&1)"
signed_team="$(printf '%s\n' "$sig" | awk -F= '/^TeamIdentifier=/{print $2}')"
authority="$(printf '%s\n' "$sig" | awk -F= '/^Authority=/{print $2; exit}')"
[ "$signed_team" = "$team" ] || die "The app is signed by team '$signed_team', expected $team."
case "$authority" in
    "Developer ID Application:"*) ;;
    *) die "The app is signed by '$authority', expected a Developer ID Application identity." ;;
esac
# Without the access group the host key would fall back to the login Keychain (security.md 4.1).
codesign -d --entitlements - --xml "$app" > "$work/entitlements.plist" 2> /dev/null || true
group="$(/usr/libexec/PlistBuddy -c 'Print :keychain-access-groups:0' "$work/entitlements.plist" \
    2> /dev/null || true)"
[ "$group" = "$team.$BUNDLE_ID" ] \
    || die "The signed app has no keychain access group $team.$BUNDLE_ID (project.yml entitlements)."
say "Signed: $authority"
built_key="$(defaults read "$app/Contents/Info" SUPublicEDKey 2> /dev/null || true)"
[ "$built_key" = "$sparkle_key" ] || die "The app's Sparkle key is not the one from the Keychain."

if [ "$notarize" -eq 1 ]; then
    version="$(defaults read "$app/Contents/Info" CFBundleShortVersionString 2> /dev/null || echo 0)"
    mkdir -p "$root/build"
    dmg="$root/build/deckOS-$version-$commit.dmg"
    say "Making $(basename "$dmg")"
    mkdir "$work/dmg"
    ditto "$app" "$work/dmg/$APP_NAME.app"
    ln -s /Applications "$work/dmg/Applications"
    rm -f "$dmg"
    hdiutil create -quiet -volname deckOS -srcfolder "$work/dmg" -fs HFS+ -format UDZO "$dmg" \
        || die "hdiutil could not make the .dmg."
    codesign --sign "$sign_hash" --timestamp "$dmg" || die "Could not sign the .dmg."

    say "Notarizing (Apple's check usually takes a few minutes)"
    if ! xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait \
            > "$work/notary.log" 2>&1 || ! grep -q "status: Accepted" "$work/notary.log"; then
        cat "$work/notary.log" >&2
        id="$(awk '/^ *id:/{print $2; exit}' "$work/notary.log")"
        [ -z "$id" ] || xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" >&2 || true
        die "Notarization failed (log above)."
    fi
    # The ticket covers the app inside the .dmg too; staple both so they open offline.
    xcrun stapler staple -q "$dmg" || die "Could not staple the .dmg."
    xcrun stapler staple -q "$app" || die "Could not staple the app."
    spctl --assess --type execute "$app" 2> /dev/null || die "Gatekeeper rejects the notarized app."
    say "Notarized: $dmg"
else
    warn "not notarized (--skip-notarize): fine on this Mac, but do not give this copy to others."
fi

moved=0
if [ -d "$target" ]; then
    new_req="$(codesign -d -r- "$app" 2>&1 | sed -n 's/^#* *designated => //p' || true)"
    old_req="$(codesign -d -r- "$target" 2>&1 | sed -n 's/^#* *designated => //p' || true)"
    if [ "$new_req" != "$old_req" ]; then
        [ "$new_identity" -eq 1 ] || die "The installed DeckHost is signed another way:
  installed: $old_req
  new:       $new_req
macOS treats the new copy as another app. Once, when moving to Developer ID, this is expected:
the iPad pairs again and macOS asks for permissions again (docs/release.md). To go on, run:
  $root/scripts/install-host.sh --new-identity"
        moved=1
    fi
fi

# The menu bar app's process ids. `DeckHost --claude-channel` helpers run the same executable
# for open Claude Code sessions; they are left running and are expected to reconnect to the
# new copy on their own (security.md 5.16). So the name alone does not pick the process.
host_pids() {
    local pid args
    for pid in $(pgrep -x "$APP_NAME" || true); do
        # -ww: BSD ps cuts the line to the terminal width (79 with no terminal) even in a pipe.
        args="$(ps -ww -o args= -p "$pid" 2> /dev/null)" || continue
        # The helper is started as `<app>/Contents/MacOS/DeckHost --claude-channel` (argv[1]).
        case "$args " in
            *"/Contents/MacOS/$APP_NAME --claude-channel "*) continue ;;
        esac
        printf '%s\n' "$pid"
    done
}

pids="$(host_pids)"
if [ -n "$pids" ]; then
    # A signal, not an Apple Event: "quit app" would make macOS ask for Automation permission.
    # DeckHost exits 0 on SIGTERM, so launchd does not start the old copy again (security.md 14.1).
    # Only the ids picked above get a signal, also the last-resort SIGKILL.
    say "Quitting the running $APP_NAME"
    # shellcheck disable=SC2086 # one id per word
    kill -TERM $pids 2> /dev/null || true
    alive="$pids"
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        left=""
        for pid in $alive; do
            if kill -0 "$pid" 2> /dev/null; then left="$left $pid"; fi
        done
        alive="$left"
        [ -n "$alive" ] || break
        sleep 0.5
    done
    # shellcheck disable=SC2086
    [ -z "$alive" ] || kill -KILL $alive 2> /dev/null || true
fi

mkdir -p "$INSTALL_DIR" 2> /dev/null || true
[ -w "$INSTALL_DIR" ] || die "Cannot write to $INSTALL_DIR. Set DECKOS_INSTALL_DIR=~/Applications and run again."
say "Installing to $target"
# Copy first, then swap, so a failed copy leaves the old app in place.
rm -rf "$target.new"
ditto "$app" "$target.new"
rm -rf "$target"
mv "$target.new" "$target"

if [ "$moved" -eq 1 ]; then
    # The old copy's permissions name a code identity that no longer exists; clear only
    # DeckHost's, so macOS asks again instead of showing a switch that does nothing.
    say "Resetting DeckHost's macOS permissions (asked again at first use)"
    tccutil reset All "$BUNDLE_ID" > /dev/null 2>&1 || warn "tccutil could not reset DeckHost's permissions."
fi

say "Opening $APP_NAME"
agent="gui/$(id -u)/$AGENT_LABEL"
if launchctl print "$agent" > /dev/null 2>&1; then
    # "Open at Login" is on: start launchd's copy (-k replaces one launchd restarted after a kill).
    launchctl kickstart -k "$agent" || open "$target"
else
    open "$target"
fi
cat << MSG

DeckHost ($commit) is in the menu bar (the grid icon). Xcode can stay closed.
- To start it at login and again after a crash: open the menu and turn on "Open at Login".
- To update later: $root/scripts/install-host.sh --update
MSG
if [ "$moved" -eq 1 ]; then
    cat << MSG
- New signature: on the iPad open Settings > "Forget This Mac", then pair again (Mac menu:
  "Pair Device…") and remove the old iPad entry. Give Accessibility again when asked.
MSG
fi

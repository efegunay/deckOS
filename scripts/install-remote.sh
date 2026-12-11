#!/bin/bash
# Build DeckRemote (the deckOS iPad and iPhone app), sign it with the team's paid account and
# install it on a connected iPad (or iPhone), so it runs for a year instead of 7 days (security.md 14). Run
# again to update.
#
#   ./scripts/install-remote.sh            build this clone as it is
#   ./scripts/install-remote.sh --update   first switch to main and pull (clean tree only),
#                                          then run the updated script
#   ./scripts/install-remote.sh --iphone   install on an iPhone instead of an iPad (only
#                                          iPhones are looked for, never an iPad)
#
# Needs a Mac with Xcode 16+ signed in to the team's account (Xcode > Settings > Accounts),
# XcodeGen (brew install xcodegen) and the iPad connected by cable or on the same network,
# paired with this Mac once (Xcode > Window > Devices and Simulators) with Developer Mode on.
# With more than one iPad in reach the one on the cable is used, or DECKOS_DEVICE=<identifier>.
# Signing: Apple Development with the team in project.yml (override with DECKOS_TEAM). The
# iPad's pairing (device key, pinned fingerprint) is in its Keychain under the team's access
# group, so updates of the same team keep it (security.md 6).
set -euo pipefail

say() { printf '\033[1m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[33mwarning:\033[0m %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

update=0
kind="iPad"
for arg in "$@"; do
    case "$arg" in
        --update) update=1 ;;
        --iphone) kind="iPhone" ;;
        -h|--help) sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown option: $arg (see --help)" ;;
    esac
done

APP_NAME="DeckRemote"
BUNDLE_ID="com.efegunay.deckos.remote"

[ "$(uname)" = "Darwin" ] || die "Run this on a Mac."
if ! xcode="$(xcodebuild -version 2> /dev/null)"; then
    die "xcodebuild does not work. Install Xcode from the App Store, open it once, then run:
  sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
fi
xcode_major="$(printf '%s\n' "$xcode" | awk '/^Xcode /{split($2, v, "."); print v[1]; exit}')"
if [ -n "$xcode_major" ] && [ "$xcode_major" -lt 16 ]; then
    die "Needs Xcode 16 or newer (found: $(printf '%s\n' "$xcode" | head -1))."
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
    if [ "$kind" = "iPhone" ]; then exec "$root/scripts/install-remote.sh" --iphone; fi
    exec "$root/scripts/install-remote.sh"
fi
branch="$(git rev-parse --abbrev-ref HEAD 2> /dev/null || echo '?')"
commit="$(git rev-parse --short HEAD 2> /dev/null || echo '?')"
[ "$branch" = "main" ] || warn "building branch '$branch', not main (use --update for main)."

if [ -n "${DECKOS_TEAM:-}" ]; then
    [[ "$DECKOS_TEAM" =~ ^[A-Z0-9]{10}$ ]] || die "DECKOS_TEAM must be a 10-character team ID."
    team="$DECKOS_TEAM"
else
    team="$(awk '/^ *DEVELOPMENT_TEAM:/{print $2; exit}' project.yml)"
fi
[[ "$team" =~ ^[A-Z0-9]{10}$ ]] || die "No team ID in project.yml (DEVELOPMENT_TEAM) or DECKOS_TEAM."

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

# Find the iPad or iPhone: devicectl's JSON, read with plutil (no Python needed).
say "Looking for the $kind"
xcrun devicectl list devices --json-output "$work/devices.json" > /dev/null 2>&1 \
    || die "devicectl could not list devices (Xcode 15+ needed)."
field() { plutil -extract "result.devices.$1.$2" raw -o - "$work/devices.json" 2> /dev/null || true; }
count="$(plutil -extract result.devices raw -o - "$work/devices.json" 2> /dev/null || echo 0)"
device=""; udid=""; name=""; found=0; seen=""
wired=0; wired_device=""; wired_udid=""; wired_name=""
for ((i = 0; i < count; i++)); do
    [ "$(field "$i" hardwareProperties.deviceType)" = "$kind" ] || continue
    [ "$(field "$i" hardwareProperties.reality)" = "physical" ] || continue
    # devicectl also lists paired devices that are off or away.
    [ "$(field "$i" connectionProperties.pairingState)" = "paired" ] || continue
    [ "$(field "$i" connectionProperties.tunnelState)" != "unavailable" ] || continue
    this_id="$(field "$i" identifier)"
    this_name="$(field "$i" deviceProperties.name)"
    if [ -n "${DECKOS_DEVICE:-}" ] && [ "$DECKOS_DEVICE" != "$this_id" ] \
            && [ "$DECKOS_DEVICE" != "$this_name" ]; then
        continue
    fi
    found=$((found + 1))
    seen="$seen
  $this_name ($this_id)"
    device="$this_id"; udid="$(field "$i" hardwareProperties.udid)"; name="$this_name"
    if [ "$(field "$i" connectionProperties.transportType)" = "wired" ]; then
        wired=$((wired + 1)); wired_device="$device"; wired_udid="$udid"; wired_name="$name"
    fi
done
# Other devices of the family can be reachable over Wi-Fi: the one on the cable wins.
if [ "$found" -gt 1 ] && [ "$wired" -eq 1 ]; then
    found=1; device="$wired_device"; udid="$wired_udid"; name="$wired_name"
fi
[ "$found" -gt 0 ] || die "No reachable $kind found${DECKOS_DEVICE:+ named '$DECKOS_DEVICE'}. Connect it
  (cable or same Wi-Fi), unlock it and check Xcode > Window > Devices and Simulators."
[ "$found" -eq 1 ] || die "More than one $kind found; connect yours by cable or run again with
  DECKOS_DEVICE=<identifier>:$seen"
[ -n "$udid" ] || die "devicectl gave no UDID for $name."
say "$kind: $name"

say "Generating the Xcode project"
xcodegen generate --quiet > "$log" 2>&1 || { tail -20 "$log" >&2; die "xcodegen failed."; }

# Building for this device (not a generic iOS device) with device registration allowed lets Xcode
# add it to the team and to the provisioning profile.
say "Building $APP_NAME (Release, $branch @ $commit). This takes a minute or two."
if ! xcodebuild -project deckOS.xcodeproj -scheme "$APP_NAME" -configuration Release \
        -destination "platform=iOS,id=$udid" -derivedDataPath "$work/build" \
        -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
        DEVELOPMENT_TEAM="$team" build > "$log" 2>&1; then
    grep -E "error:|Signing|provisioning|[Pp]rofile" "$log" | head -20 >&2 || true
    tail -15 "$log" >&2
    die "Build failed (lines above). A signing error usually means Xcode is not signed in to the
  account of team $team (Xcode > Settings > Accounts)."
fi
app="$work/build/Build/Products/Release-iphoneos/$APP_NAME.app"
[ -d "$app" ] || die "Build finished but $app is missing."

# The point of this script: the team's paid account. A free account's profile ends in 7 days.
security cms -D -i "$app/embedded.mobileprovision" > "$work/profile.plist" 2> /dev/null \
    || die "The app has no readable provisioning profile."
profile_team="$(plutil -extract TeamIdentifier.0 raw -o - "$work/profile.plist" 2> /dev/null || true)"
expires="$(plutil -extract ExpirationDate raw -o - "$work/profile.plist" 2> /dev/null || true)"
[ "$profile_team" = "$team" ] || die "The app is signed for team '$profile_team', expected $team."
expires_s="$(date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$expires" +%s 2> /dev/null || true)"
[ -n "$expires_s" ] || die "Could not read the provisioning profile's expiry date ('$expires')."
devices_plist="$(plutil -extract ProvisionedDevices xml1 -o - "$work/profile.plist" 2> /dev/null || true)"
grep -q "<string>$udid</string>" <<< "$devices_plist" \
    || die "The provisioning profile does not include $name ($udid)."
days=$(( (expires_s - $(date +%s)) / 86400 ))
[ "$days" -gt 30 ] || die "The provisioning profile ends in $days days ($expires): that is a
  free account's profile. Sign in with the paid account of team $team in Xcode."
say "Signed for team $team; profile valid until ${expires%%T*} ($days days)"

say "Installing on $name"
if ! xcrun devicectl device install app --device "$device" "$app" > "$log" 2>&1; then
    tail -15 "$log" >&2
    die "Install failed (lines above). If deckOS on the $kind was installed with another team
  (for example a free account), delete it on the $kind first, run this again and pair again
  (docs/release.md). Keep the $kind unlocked during the install."
fi
xcrun devicectl device process launch --device "$device" "$BUNDLE_ID" > /dev/null 2>&1 \
    || warn "installed, but could not open deckOS on the $kind (open it by hand)."

cat << MSG

deckOS ($commit) is on $name, signed until ${expires%%T*}.
- To update later: $root/scripts/install-remote.sh --update
MSG

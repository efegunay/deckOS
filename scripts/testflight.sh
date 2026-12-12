#!/bin/bash
# Build DeckRemote (the deckOS iPad app) for the App Store, sign it with the team's distribution
# certificate and upload it to TestFlight. The iPad (and later the iPhone) then installs and
# updates deckOS from the TestFlight app: no cable, no Developer Mode, no profile to renew
# (docs/release.md 5, security.md 14).
#
#   ./scripts/testflight.sh               upload this clone as it is (clean tree only)
#   ./scripts/testflight.sh --update      first switch to main and pull, then upload
#   ./scripts/testflight.sh --no-upload   archive and export the .ipa only (checks signing)
#   ./scripts/testflight.sh --external    also allow external testers (a group or the public
#                                         link, after Beta App Review); default: internal only
#
# Needs a Mac with Xcode 16+ and XcodeGen (brew install xcodegen), and the app record
# com.efegunay.deckos.remote in App Store Connect (docs/release.md 5, once). Signing and upload
# use the Apple account in Xcode > Settings > Accounts (Admin or Account Holder of the team),
# or an App Store Connect API key when these are set:
#   DECKOS_ASC_KEY_ID       the key's ID (10 characters)
#   DECKOS_ASC_ISSUER_ID    the issuer ID shown above the keys list (a UUID)
#   DECKOS_ASC_KEY_PATH     the .p8 file (default ~/.appstoreconnect/private_keys/AuthKey_<ID>.p8)
# Other environment: DECKOS_TEAM (team ID, default from project.yml), DECKOS_BUILD_NUMBER
# (default: UTC time as yymmdd.HHMM, always higher than the last one).
set -euo pipefail

say() { printf '\033[1m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[33mwarning:\033[0m %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

update=0; upload=1; external=0
for arg in "$@"; do
    case "$arg" in
        --update) update=1 ;;
        --no-upload) upload=0 ;;
        --external) external=1 ;;
        -h|--help) sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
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

# A TestFlight build must match a commit: the build number and the commit are printed together.
# Xcode rewrites Package.resolved on every build: put that build noise back before the check.
git checkout -q -- Packages/DeckCore/Package.resolved 2> /dev/null || true
[ -z "$(git status --porcelain)" ] || die "The tree has changes; commit or stash them first."
if [ "$update" -eq 1 ]; then
    say "Updating to the latest main"
    git fetch --quiet origin main
    git switch --quiet main
    git merge --quiet --ff-only origin/main || die "main has local commits; update it by hand."
    # bash keeps reading the old copy of this file: run the pulled one instead.
    args=()
    [ "$upload" -eq 1 ] || args+=(--no-upload)
    [ "$external" -eq 0 ] || args+=(--external)
    exec "$root/scripts/testflight.sh" ${args[@]+"${args[@]}"}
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

version="$(awk '/^ *MARKETING_VERSION:/{gsub(/"/, "", $2); print $2; exit}' project.yml)"
[[ "$version" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || die "No MARKETING_VERSION in project.yml."
# Each upload needs a higher build number than the last one of this version: the UTC day and
# minute as yymmdd.HHMM (without the leading zero of the hour, which App Store Connect compares
# as a number).
if [ -n "${DECKOS_BUILD_NUMBER:-}" ]; then
    build="$DECKOS_BUILD_NUMBER"
else
    now="$(date -u +%y%m%d%H%M)"
    build="${now:0:6}.$((10#${now:6:4}))"
fi
[[ "$build" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] && [ "${#build}" -le 18 ] \
    || die "DECKOS_BUILD_NUMBER must be up to three numbers joined by dots, e.g. 261211.1830."

# Authentication: an App Store Connect API key if one is set, else the account in Xcode. The key
# is only passed to xcodebuild by path; it is never copied or printed (security.md 14).
auth=()
if [ -n "${DECKOS_ASC_KEY_ID:-}" ] || [ -n "${DECKOS_ASC_ISSUER_ID:-}" ]; then
    [[ "${DECKOS_ASC_KEY_ID:-}" =~ ^[A-Z0-9]{10}$ ]] \
        || die "DECKOS_ASC_KEY_ID must be the 10-character key ID."
    [[ "${DECKOS_ASC_ISSUER_ID:-}" =~ ^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$ ]] \
        || die "DECKOS_ASC_ISSUER_ID must be the issuer ID (a UUID) from App Store Connect."
    key="${DECKOS_ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_$DECKOS_ASC_KEY_ID.p8}"
    [ -f "$key" ] || die "No API key file at $key (DECKOS_ASC_KEY_PATH)."
    if [ -n "$(find "$key" -perm +044 2> /dev/null)" ]; then
        warn "$key can be read by others; run: chmod 600 \"$key\""
    fi
    auth=(-authenticationKeyPath "$key" -authenticationKeyID "$DECKOS_ASC_KEY_ID"
          -authenticationKeyIssuerID "$DECKOS_ASC_ISSUER_ID")
    say "Signing in with App Store Connect API key $DECKOS_ASC_KEY_ID"
else
    say "Signing in with the Apple account in Xcode (team $team)"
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

# The archive goes where Xcode's Organizer finds it, for crash logs from TestFlight.
archives="$HOME/Library/Developer/Xcode/Archives/$(date -u +%Y-%m-%d)"
mkdir -p "$archives"
archive="$archives/$APP_NAME $version ($build).xcarchive"
say "Archiving $APP_NAME $version ($build) from $branch @ $commit. This takes a few minutes."
if ! xcodebuild archive -project deckOS.xcodeproj -scheme "$APP_NAME" -configuration Release \
        -destination 'generic/platform=iOS' -archivePath "$archive" \
        -allowProvisioningUpdates ${auth[@]+"${auth[@]}"} \
        DEVELOPMENT_TEAM="$team" CURRENT_PROJECT_VERSION="$build" > "$log" 2>&1; then
    grep -E "error:|Signing|provisioning|[Pp]rofile" "$log" | head -20 >&2 || true
    tail -15 "$log" >&2
    die "Archive failed (lines above). A signing error usually means Xcode is not signed in to the
  account of team $team (Xcode > Settings > Accounts), or the API key has no access."
fi
plist="$archive/Info.plist"
app_prop() { plutil -extract "ApplicationProperties.$1" raw -o - "$plist" 2> /dev/null || true; }
archived_id="$(app_prop CFBundleIdentifier)"
[ "$archived_id" = "$BUNDLE_ID" ] || die "The archive is '$archived_id', expected $BUNDLE_ID."
archived_build="$(app_prop CFBundleVersion)"
[ "$archived_build" = "$build" ] || die "The archive's build number is '$archived_build', not $build."

# app-store-connect: Apple Distribution signing, made by Xcode for the team when needed.
# testFlightInternalTestingOnly (default): the build goes only to the team's own testers, so there
# is no beta review and it cannot reach outside testers. --external sets it to false: the build
# can then also be added to an external group, which Apple reviews first (security.md 14).
destination="upload"; [ "$upload" -eq 1 ] || destination="export"
internal_only="<true/>"; [ "$external" -eq 0 ] || internal_only="<false/>"
cat > "$work/ExportOptions.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>app-store-connect</string>
    <key>destination</key><string>$destination</string>
    <key>teamID</key><string>$team</string>
    <key>signingStyle</key><string>automatic</string>
    <key>manageAppVersionAndBuildNumber</key><false/>
    <key>testFlightInternalTestingOnly</key>$internal_only
    <key>uploadSymbols</key><true/>
</dict>
</plist>
PLIST

if [ "$upload" -eq 1 ] && [ "$external" -eq 1 ]; then
    say "Signing and uploading to App Store Connect (internal and external testing)"
elif [ "$upload" -eq 1 ]; then
    say "Signing and uploading to App Store Connect (internal testing only)"
else
    say "Signing and exporting the .ipa (no upload)"
fi
export_dir="$work/export"
if ! xcodebuild -exportArchive -archivePath "$archive" -exportPath "$export_dir" \
        -exportOptionsPlist "$work/ExportOptions.plist" \
        -allowProvisioningUpdates ${auth[@]+"${auth[@]}"} > "$log" 2>&1; then
    grep -E "error:|rror [0-9]|Signing|[Pp]rofile|[Cc]ertificate|already|bundle|record" "$log" \
        | head -20 >&2 || true
    tail -15 "$log" >&2
    die "Export failed (lines above). If App Store Connect has no app $BUNDLE_ID yet, add it once
  (docs/release.md 5). A duplicate build number: run again a minute later."
fi

if [ "$upload" -eq 0 ]; then
    out="$root/build/testflight"
    mkdir -p "$out"
    ipa="$(find "$export_dir" -maxdepth 1 -name '*.ipa' | head -1)"
    [ -n "$ipa" ] || die "Export finished but there is no .ipa."
    cp "$ipa" "$out/$APP_NAME-$version-$build.ipa"
    cat << MSG

Signed for the App Store, not uploaded: $out/$APP_NAME-$version-$build.ipa
- Archive: $archive
MSG
    exit 0
fi

cat << MSG

deckOS $version ($build) from $branch @ $commit is uploaded.
- App Store Connect processes it for about 5 to 15 minutes, then the TestFlight app on the iPad
  shows the update (with automatic updates on, it installs by itself).
- Archive (for crash logs in Xcode > Organizer): $archive
- Next time: $root/scripts/testflight.sh --update
MSG
if [ "$external" -eq 1 ]; then
    cat << MSG
- External testers: once it is processed, App Store Connect > deckOS > TestFlight > the external
  group (e.g. Public Beta) > Builds > + > $version ($build). The first build of a version goes to
  Beta App Review (about a day); later builds of the same version usually do not
  (docs/release.md 5.1).
MSG
fi

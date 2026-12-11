#!/bin/bash
# Publish a DeckHost release: a signed, notarized .dmg that anyone opens and drags to
# Applications, and the Sparkle feed that installed copies check for updates (security.md 14.2).
#
#   ./scripts/release-host.sh            version = MARKETING_VERSION major.minor + build number
#   ./scripts/release-host.sh 0.3.0      this version (also raise MARKETING_VERSION in project.yml,
#                                        or the next default version goes back)
#   ./scripts/release-host.sh --dry-run  build, sign and write the feed, but publish nothing
#
# Runs on the Mac, from a clean main that matches origin/main. It runs install-host.sh (so this
# Mac gets the same build), signs the .dmg and the feed with the Sparkle key from the login
# Keychain (made here on the first run; back it up, see docs/release.md) and creates release
# v<version> in the repo named by the feed URL in project.yml (DECKOS_UPDATE_FEED,
# efegunay/deckos-releases: public, binaries only; the source repo stays private). Installed
# copies read https://github.com/<repo>/releases/latest/download/appcast.xml
# Needs everything install-host.sh needs, plus gh signed in (gh auth login).
set -euo pipefail

say() { printf '\033[1m==> %s\033[0m\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

dry_run=0
version=""
for arg in "$@"; do
    case "$arg" in
        --dry-run) dry_run=1 ;;
        -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        -*) die "unknown option: $arg (see --help)" ;;
        *) [ -z "$version" ] || die "only one version, please."; version="$arg" ;;
    esac
done

[ "$(uname)" = "Darwin" ] || die "Run this on the Mac."
command -v gh > /dev/null || die "gh is missing. Run: brew install gh && gh auth login"

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
# The repo comes from the feed URL built into the app, so copies always find what is published.
feed="$(awk '/^ *DECKOS_UPDATE_FEED:/{print $2; exit}' project.yml)"
REPO="$(sed -nE 's#^https://github\.com/([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)/releases/latest/download/appcast\.xml$#\1#p' \
    <<< "$feed")"
[ -n "$REPO" ] || die "DECKOS_UPDATE_FEED in project.yml is not a GitHub latest-release appcast URL."
[ -z "$(git status --porcelain)" ] || die "The tree is not clean; commit or stash first."
[ "$(git rev-parse --abbrev-ref HEAD)" = "main" ] || die "Release from main (git switch main)."
git fetch --quiet origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] \
    || die "main is not origin/main. Run: git pull --ff-only"

# The source repo is private: never publish into it, Sparkle could not download from there.
source_repo="$(gh repo view --json nameWithOwner -q .nameWithOwner 2> /dev/null || true)"
lower() { tr '[:upper:]' '[:lower:]' <<< "$1"; }
[ "$(lower "$REPO")" != "$(lower "$source_repo")" ] || die "The release repo must not be the source repo."

build="$(git rev-list --count HEAD)"
if [ -z "$version" ]; then
    base="$(awk -F'"' '/^ *MARKETING_VERSION:/{print $2; exit}' project.yml)"
    version="$(cut -d. -f1-2 <<< "$base").$build"
fi
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "The version must look like 1.2.3 (got: $version)."
tag="v$version"

if [ "$dry_run" -eq 0 ]; then
    gh auth status > /dev/null 2>&1 || die "gh is not signed in. Run: gh auth login"
    if ! gh repo view "$REPO" > /dev/null 2>&1; then
        say "Creating the public release repo $REPO (binaries only)"
        gh repo create "$REPO" --public --add-readme \
            --description "Signed deckOS Mac builds and the update feed (no source code)" > /dev/null
    fi
    [ "$(gh repo view "$REPO" --json visibility -q .visibility)" = "PUBLIC" ] \
        || die "$REPO must be public: Sparkle downloads without a token."
    ! gh release view "$tag" --repo "$REPO" > /dev/null 2>&1 || die "$REPO already has $tag."
fi

# Sparkle's tools come from the pinned package (project.yml), fetched into build/spm.
say "Fetching Sparkle's tools"
xcodegen generate --quiet > /dev/null
xcodebuild -resolvePackageDependencies -project deckOS.xcodeproj -scheme DeckHost \
    -clonedSourcePackagesDirPath "$root/build/spm" > /dev/null 2>&1 \
    || die "Could not fetch the Swift packages (network?)."
bin="$root/build/spm/artifacts/sparkle/Sparkle/bin"
[ -x "$bin/sign_update" ] || die "Sparkle's sign_update is missing in $bin."

if ! "$bin/generate_keys" -p > /dev/null 2>&1; then
    say "Making the Sparkle signing key (once; it stays in the login Keychain)"
    "$bin/generate_keys" > /dev/null
    cat << MSG
Back up the private key now, or no later update can reach installed copies:
  $bin/generate_keys -x ~/Desktop/sparkle-key.txt
then save the file's text in your password manager and delete the file.
MSG
fi

say "Building $tag (build $build)"
DECKOS_VERSION="$version" DECKOS_REQUIRE_SPARKLE_KEY=1 "$root/scripts/install-host.sh"

commit="$(git rev-parse --short HEAD)"
built="$root/build/deckOS-$version-$commit.dmg"
[ -f "$built" ] || die "install-host.sh made no $built."
out="$root/build/release-$version"
rm -rf "$out"
mkdir -p "$out"
dmg="$out/deckOS-$version.dmg"
cp "$built" "$dmg"

# The app in the .dmg must carry this key, or copies installed from it never update again.
mnt="$(mktemp -d)"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$mnt" "$dmg" || die "Could not open $dmg."
app_key="$(defaults read "$mnt/DeckHost.app/Contents/Info" SUPublicEDKey 2> /dev/null || true)"
app_build="$(defaults read "$mnt/DeckHost.app/Contents/Info" CFBundleVersion 2> /dev/null || true)"
hdiutil detach -quiet "$mnt" || true
key="$("$bin/generate_keys" -p 2> /dev/null | tail -1)"
[ -n "$app_key" ] && [ "$app_key" = "$key" ] || die "The app in the .dmg lacks the Keychain's Sparkle key."
[ "$app_build" = "$build" ] || die "The app's build is '$app_build', expected $build."

say "Signing the .dmg and the feed with the Sparkle key"
enclosure="$("$bin/sign_update" "$dmg")" || die "sign_update failed (Keychain access?)."
[[ "$enclosure" =~ ^sparkle:edSignature=\"[A-Za-z0-9+/=]+\"\ length=\"[0-9]+\"$ ]] \
    || die "Unexpected sign_update output: $enclosure"
min_os="$(awk '/^ *macOS:/{gsub(/"/, "", $2); print $2; exit}' project.yml)"
url="https://github.com/$REPO/releases/download/$tag/$(basename "$dmg")"
cat > "$out/appcast.xml" << XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>deckOS</title>
    <item>
      <title>deckOS $version</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <link>https://github.com/$REPO/releases/tag/$tag</link>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$min_os</sparkle:minimumSystemVersion>
      <enclosure url="$url" type="application/octet-stream" $enclosure/>
    </item>
  </channel>
</rss>
XML
"$bin/sign_update" "$out/appcast.xml" > /dev/null || die "Could not sign the feed."
"$bin/sign_update" --verify "$out/appcast.xml" > /dev/null || die "The signed feed does not verify."

if [ "$dry_run" -eq 1 ]; then
    say "Dry run: nothing published. Files: $out"
    exit 0
fi

say "Publishing $tag to $REPO"
gh release create "$tag" "$dmg" "$out/appcast.xml" --repo "$REPO" --latest \
    --title "deckOS $version" \
    --notes "deckOS $version (build $build, $commit). Open the .dmg and drag deckOS to Applications. Installed copies update from the menu: Check for Updates…" \
    > /dev/null
cat << MSG

Published: https://github.com/$REPO/releases/tag/$tag
Installed copies find it on their next check (deckOS menu > Check for Updates…).
MSG

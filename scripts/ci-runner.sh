#!/bin/bash
# Run the macOS CI jobs of efegunay/deckOS and efegunay/mixr on this Mac instead of on paid
# GitHub-hosted macOS runners (private repos bill macOS minutes at 10x).
#
#   ./scripts/ci-runner.sh install     create the CI user, install one runner per repo, start them
#   ./scripts/ci-runner.sh status      show the runner services, last log lines and disk use
#   ./scripts/ci-runner.sh uninstall   stop and unregister the runners (the CI user stays;
#                                      remove it with: sudo sysadminctl -deleteUser deckci)
#
# Run as your own admin user, not with sudo: the script asks for your password where it needs
# root. Needs Xcode (license accepted), XcodeGen (brew install xcodegen) and, to skip pasting
# tokens, the GitHub CLI signed in (gh auth login). Without gh it prints the page to copy the
# one-time token from.
#
# Isolation: the runners run as "deckci", a hidden standard (non-admin) user with its own home,
# from LaunchDaemons, so jobs cannot reach your login Keychain or signing identities; CI builds
# unsigned (CODE_SIGNING_ALLOWED=NO). macOS lets every local user list other homes, so install
# offers to close yours (chmod go-rwx ~). Each runner serves one private repo only (both run as
# deckci, so they can see each other's work folders), and the workflows skip pull requests from
# forks. Set DECKCI_REPOS to change the repos (default "efegunay/deckOS efegunay/mixr").
set -euo pipefail

say() { printf '\033[1m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[33mwarning:\033[0m %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

ci_user=deckci
ci_home=/Users/$ci_user
label=efe-mac
repos=${DECKCI_REPOS:-"efegunay/deckOS efegunay/mixr"}

[ "$(uname -s)" = Darwin ] || die "Run this on the Mac."
[ "$(uname -m)" = arm64 ] || die "Only Apple silicon Macs are supported."
[ "$(id -u)" -ne 0 ] || die "Run as your own user, not with sudo."

slug() { basename "$1" | tr '[:upper:]' '[:lower:]'; }   # efegunay/deckOS -> deckos
plist_path() { echo "/Library/LaunchDaemons/com.efegunay.ci-runner.$(slug "$1").plist"; }
runner_dir() { echo "$ci_home/runners/$(slug "$1")"; }
as_ci() { sudo -u "$ci_user" -H "$@"; }
have_gh() { command -v gh > /dev/null && gh auth status > /dev/null 2>&1; }

# Registration and removal tokens are one-time and expire after an hour. Uses gh when it is
# signed in, otherwise asks for the token from the repo's runner page. Prints the token or "".
token() { # kind (registration|remove), repo
    local t=""
    if have_gh; then
        t=$(gh api -X POST "repos/$2/actions/runners/$1-token" --jq .token 2> /dev/null) || t=""
        case "$t" in [A-Za-z0-9]*) echo "$t"; return ;; esac
    fi
    if [ "$1" = registration ]; then
        echo "Open https://github.com/$2/settings/actions/runners/new, copy the value after --token" >&2
    else
        echo "Open https://github.com/$2/settings/actions/runners, pick the runner, Remove, copy the token" >&2
    fi
    read -r -p "$1 token for $2: " t
    echo "$t"
}

ensure_user() {
    if id "$ci_user" > /dev/null 2>&1; then
        say "User $ci_user exists."
        return
    fi
    say "Creating the hidden standard user $ci_user (no admin rights, random password)."
    # The password is never stored: nobody logs in as this user, launchd starts its jobs.
    sudo sysadminctl -addUser "$ci_user" -fullName "deckOS CI" -home "$ci_home" \
        -password "$(openssl rand -base64 24)" || true
    # sysadminctl can exit 0 on failure; check before touching the record.
    id "$ci_user" > /dev/null 2>&1 || die "Could not create $ci_user."
    sudo dscl . -create "/Users/$ci_user" IsHidden 1
    sudo createhomedir -c -u "$ci_user" > /dev/null 2>&1 || true
}

# xcodebuild test may ask for Developer Tools access; nobody can answer a prompt for deckci.
ensure_devtools() {
    sudo DevToolsSecurity -enable > /dev/null
    sudo dseditgroup -o edit -a "$ci_user" -t user _developer
}

# Every local user is in "staff" and macOS homes are group-listable: close yours to deckci.
check_home() {
    if ! sudo -u "$ci_user" test -r "$HOME"; then
        say "$ci_user cannot read $HOME."
        return
    fi
    warn "$ci_user (and so any CI job) can read the files in $HOME that are not private."
    local a
    read -r -p "Close your home folder to other users (chmod go-rwx $HOME)? [Y/n] " a
    case "$a" in
        n | N) warn "Left open. CI jobs can read your non-private files." ;;
        *) chmod go-rwx "$HOME" && say "Closed $HOME to other users." ;;
    esac
}

download_runner() { # dir
    local api=repos/actions/runner/releases/latest json version url sha tmp
    if have_gh; then
        json=$(gh api "$api") || die "Could not reach the GitHub API."
    else
        json=$(curl -fsSL "https://api.github.com/$api") || die "Could not reach api.github.com."
    fi
    version=$(printf '%s' "$json" | grep -o '"tag_name": *"v[^"]*"' | head -1 | sed 's/.*"v//; s/"$//')
    [ -n "$version" ] || die "Could not read the latest runner version."
    # The release notes carry the SHA-256 of every package between these markers.
    sha=$(printf '%s' "$json" \
        | sed -n 's/.*BEGIN SHA osx-arm64 -->\([0-9a-f]\{64\}\)<!-- END.*/\1/p' | head -1)
    [ -n "$sha" ] || die "Could not read the runner checksum."
    url=https://github.com/actions/runner/releases/download/v$version/actions-runner-osx-arm64-$version.tar.gz
    say "Downloading actions runner $version."
    tmp=$(mktemp -d)
    curl -fsSL -o "$tmp/runner.tar.gz" "$url"
    echo "$sha  $tmp/runner.tar.gz" | shasum -a 256 -c - > /dev/null || die "Checksum mismatch."
    as_ci mkdir -p "$1"
    sudo tar -xzf "$tmp/runner.tar.gz" -C "$1"
    sudo chown -R "$ci_user:staff" "$1"
    rm -rf "$tmp"
}

write_plist() { # repo, PATH
    local dir plist
    dir=$(runner_dir "$1")
    plist=$(plist_path "$1")
    sudo tee "$plist" > /dev/null <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>com.efegunay.ci-runner.$(slug "$1")</string>
    <key>UserName</key><string>$ci_user</string>
    <key>WorkingDirectory</key><string>$dir</string>
    <key>ProgramArguments</key><array><string>$dir/run.sh</string></array>
    <key>EnvironmentVariables</key>
    <dict>
        <key>HOME</key><string>$ci_home</string>
        <key>PATH</key><string>$2</string>
    </dict>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    <key>Nice</key><integer>5</integer>
    <key>StandardOutPath</key><string>$dir/launchd.log</string>
    <key>StandardErrorPath</key><string>$dir/launchd.log</string>
</dict>
</plist>
EOF
    sudo chown root:wheel "$plist"
    sudo chmod 644 "$plist"
}

install() {
    xcode-select -p > /dev/null 2>&1 || die "Xcode is missing."
    xcodebuild -version > /dev/null 2>&1 || die "Accept the Xcode license: sudo xcodebuild -license accept"
    command -v xcodegen > /dev/null || die "XcodeGen is missing. Run: brew install xcodegen"
    sudo -v
    ensure_user
    ensure_devtools
    check_home
    local repo dir plist t path i
    path="$(dirname "$(command -v xcodegen)"):/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    for repo in $repos; do
        dir=$(runner_dir "$repo")
        plist=$(plist_path "$repo")
        say "Runner for $repo in $dir"
        sudo launchctl bootout system "$plist" > /dev/null 2>&1 || true
        [ -x "$dir/config.sh" ] || download_runner "$dir"
        if [ ! -f "$dir/.runner" ]; then
            t=$(token registration "$repo")
            [ -n "$t" ] || die "No registration token for $repo."
            # The token goes in on stdin, not on sudo's logged command line.
            printf '%s\n' "$t" | as_ci env PATH="$path" bash -c 'read -r t && cd "$1" &&
                ./config.sh --unattended --replace --url "$2" --token "$t" --name "$3" \
                --labels "$4" --work _work' _ "$dir" "https://github.com/$repo" \
                "$(scutil --get LocalHostName)-$(slug "$repo")" "$label" \
                || die "Registering the runner for $repo failed (token expired?)."
        fi
        # The runner hands the PATH in .path to jobs.
        printf '%s\n' "$path" | as_ci tee "$dir/.path" > /dev/null
        write_plist "$repo" "$path"
        for i in 1 2 3 4 5; do
            sudo launchctl bootstrap system "$plist" 2> /dev/null && break
            [ "$i" -lt 5 ] || die "launchctl bootstrap failed for $plist."
            sleep 2
        done
    done
    say "Done. Runners show as Idle under each repo's Settings > Actions > Runners."
    say "Keep the Mac awake while CI runs; queued jobs wait until it is."
}

uninstall() {
    local repo dir plist
    for repo in $repos; do
        dir=$(runner_dir "$repo")
        plist=$(plist_path "$repo")
        say "Removing the runner for $repo"
        sudo launchctl bootout system "$plist" > /dev/null 2>&1 || true
        sudo rm -f "$plist"
        if [ -f "$dir/.runner" ]; then
            if ! token remove "$repo" | as_ci bash -c 'read -r t && cd "$1" &&
                    ./config.sh remove --token "$t"' _ "$dir"; then
                warn "Could not unregister; delete it under Settings > Actions > Runners."
                sudo rm -f "$dir/.runner" "$dir/.credentials" "$dir/.credentials_rsaparams"
            fi
        fi
    done
}

status() {
    local repo dir
    for repo in $repos; do
        dir=$(runner_dir "$repo")
        say "$repo"
        sudo launchctl print "system/com.efegunay.ci-runner.$(slug "$repo")" 2> /dev/null \
            | grep -E '^\s+(state|pid|last exit code) =' || echo "  not loaded"
        sudo tail -3 "$dir/launchd.log" 2> /dev/null || true
    done
    # DerivedData and work folders grow; delete them when this gets large.
    sudo du -sh "$ci_home/runners" "$ci_home/Library/Developer/Xcode/DerivedData" 2> /dev/null || true
}

case "${1:-}" in
    install) install ;;
    uninstall) uninstall ;;
    status) status ;;
    *) sed -n '2,10p' "$0"; exit 2 ;;
esac

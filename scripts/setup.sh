#!/bin/bash
# One command for the whole deckOS setup on a Mac: DeckHost, Mixr, the Dashboard pages, Claude
# Code and the iPad app. Run it again at any time; every step checks first and redoes only what
# is needed.
#
#   git clone https://github.com/efegunay/deckOS.git ~/deckOS && ~/deckOS/scripts/setup.sh
#   ~/deckOS/scripts/setup.sh                     first setup (old configs: redo the Dashboard pages)
#   ~/deckOS/scripts/setup.sh --update            later: pull main and update everything
#   ~/deckOS/scripts/setup.sh --dry-run           show what would happen, change nothing
#
# Options:
#   --update              keep the pages as they are (no layout step)
#   --dry-run             only look and print the steps
#   --yes                 do not ask before changing ~/.claude/settings.json, Claude Code's MCP
#                         list and ~/.zshrc (the changes are still printed)
#   --restore-config FILE put your own config.json backup back (no layout step after it)
#   --layout              lay out the Dashboard pages even with --update or --restore-config
#   --reset-permissions   reset DeckHost's macOS permissions (done anyway on a first install)
#   --new-identity        passed to install-host.sh (moving from an Apple Development build)
#   --skip-notarize       passed to install-host.sh
#   --no-mixr, --no-ipad, --no-claude   leave out that step
#
# Environment: DECKOS_DIR (clone, default ~/deckOS), DECKOS_DEVICE (the iPad's identifier or
# name, see install-remote.sh), DECKOS_TEAM, DECKOS_NOTARY_PROFILE, DECKOS_INSTALL_DIR.
#
# Things only a person can do (macOS permission dialogs, pairing on the iPad) are listed at the
# end. Security: security.md 4.1 and 14 (signing), 5.2-5.5 and 5.16 (Claude Code). Nothing in
# ~/.claude is changed without showing the change and a "y".
set -euo pipefail

# Everything runs inside main, called on the last line, so a download cut off midway runs nothing.
main() {

say() { printf '\033[1m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[33mwarning:\033[0m %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

REPO_URL="https://github.com/efegunay/deckOS.git"
MIXR_INSTALL_URL="https://raw.githubusercontent.com/efegunay/mixr/main/scripts/install.sh"
BUNDLE_ID="com.efegunay.deckos.host"
AGENT_LABEL="com.efegunay.deckos.host.agent"
INSTALL_DIR="${DECKOS_INSTALL_DIR:-/Applications}"
HOST_APP="$INSTALL_DIR/DeckHost.app"
HOST_BIN="$HOST_APP/Contents/MacOS/DeckHost"
SUPPORT="$HOME/Library/Application Support/deckOS"
CONFIG="$SUPPORT/config.json"

dry=0; yes=0; layout=1; force_layout=0; reset_tcc=0; restore=""
mixr=1; ipad=1; claude=1
host_args=()
all_args=("$@")
while [ $# -gt 0 ]; do
    case "$1" in
        --update) layout=0 ;;
        --dry-run) dry=1 ;;
        --yes) yes=1 ;;
        --layout) force_layout=1 ;;
        --reset-permissions) reset_tcc=1 ;;
        --restore-config)
            [ $# -ge 2 ] || die "--restore-config needs a file."
            restore="$2"; layout=0; shift ;;
        --new-identity|--skip-notarize) host_args+=("$1") ;;
        --no-mixr) mixr=0 ;;
        --no-ipad) ipad=0 ;;
        --no-claude) claude=0 ;;
        -h|--help)
            if [ -f "${BASH_SOURCE[0]:-}" ]; then
                sed -n '2,29p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            else
                echo "See scripts/setup.sh in the deckOS repository."
            fi
            exit 0 ;;
        *) die "unknown option: $1 (see --help)" ;;
    esac
    shift
done
# An explicit --layout wins over --update and --restore-config, in any order.
[ "$force_layout" -eq 0 ] || layout=1

# Runs a command, or in --dry-run only prints it.
run() {
    if [ "$dry" -eq 1 ]; then
        printf '   would run:'; printf ' %q' "$@"; printf '\n'
    else
        "$@"
    fi
}
# y/N on the terminal (stdin may be the curl pipe). --yes answers y; --dry-run answers n.
confirm() {
    [ "$dry" -eq 0 ] || return 1
    [ "$yes" -eq 0 ] || return 0
    local answer=""
    if [ -r /dev/tty ]; then
        printf '%s [y/N] ' "$1" > /dev/tty
        read -r answer < /dev/tty || answer=""
    fi
    case "$answer" in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

tmpfiles=()
cleanup() { rm -f "${tmpfiles[@]+"${tmpfiles[@]}"}"; }
trap cleanup EXIT
temp() { local f; f="$(mktemp)"; tmpfiles+=("$f"); printf '%s\n' "$f"; }
manual=()   # steps for the person, printed at the end
skipped=()  # steps that did not finish, printed at the end
todo() { manual+=("$*"); }
failed() { skipped+=("$*"); warn "$*"; }

[ "$(uname)" = "Darwin" ] || die "deckOS runs on a Mac; run this on the Mac."
[ "$dry" -eq 0 ] || say "Dry run: nothing is changed."

# 1. The clone, on the latest main. ---------------------------------------------------------
script="${BASH_SOURCE[0]:-}"
root=""
if [ -n "$script" ] && [ -f "$script" ]; then
    root="$(cd "$(dirname "$script")/.." && pwd)"
    [ -f "$root/project.yml" ] || root=""
fi
if [ -z "$root" ]; then
    root="${DECKOS_DIR:-$HOME/deckOS}"
    case "$root" in /*) ;; *) die "DECKOS_DIR must be an absolute path (got: $root)." ;; esac
fi

if [ "${DECKOS_SETUP_PULLED:-}" != "$root" ]; then
    if [ ! -d "$root/.git" ]; then
        [ ! -e "$root" ] || die "$root exists but is not a deckOS clone. Set DECKOS_DIR to another folder."
        say "Cloning deckOS to $root"
        command -v git > /dev/null || die "git is missing. Install Xcode (App Store) and open it once."
        run git clone --quiet "$REPO_URL" "$root"
    else
        say "Updating $root to the latest main"
        # Xcode rewrites Package.resolved on every build: put that build noise back before the check.
        [ "$dry" -eq 1 ] \
            || git -C "$root" checkout -q -- Packages/DeckCore/Package.resolved 2> /dev/null || true
        if [ -n "$(git -C "$root" status --porcelain)" ]; then
            msg="$root has uncommitted changes; commit or stash them, then run this again."
            [ "$dry" -eq 1 ] || die "$msg"
            warn "$msg"
        fi
        run git -C "$root" fetch --quiet origin main
        run git -C "$root" switch --quiet main
        run git -C "$root" merge --quiet --ff-only origin/main \
            || die "main in $root has local commits; update it by hand."
    fi
    if [ "$dry" -eq 0 ]; then
        # bash keeps reading the old copy of this file: run the pulled one instead.
        export DECKOS_SETUP_PULLED="$root"
        exec /bin/bash "$root/scripts/setup.sh" "${all_args[@]+"${all_args[@]}"}"
    fi
fi
if [ ! -f "$root/project.yml" ]; then
    # Only in --dry-run: the clone does not exist yet, so its scripts cannot be asked.
    say "Dry run stops here: the next steps run the scripts of the clone."
    exit 0
fi
if [ -d "$root/.git" ]; then
    say "deckOS: $(git -C "$root" rev-parse --abbrev-ref HEAD) @ $(git -C "$root" rev-parse --short HEAD)"
fi

# Quit and open DeckHost so it reads config.json again (the same as Reload in the menu).
restart_host() {
    local agent pid args pids="" alive
    agent="gui/$(id -u)/$AGENT_LABEL"
    if launchctl print "$agent" > /dev/null 2>&1; then
        run launchctl kickstart -k "$agent"
        return
    fi
    for pid in $(pgrep -x DeckHost || true); do
        args="$(ps -ww -o args= -p "$pid" 2> /dev/null)" || continue
        # Leave Claude Code's channel helpers alone (security.md 5.16, install-host.sh).
        case "$args " in *"/Contents/MacOS/DeckHost --claude-channel "*) continue ;; esac
        run kill -TERM "$pid" || true
        pids="$pids $pid"
    done
    if [ "$dry" -eq 0 ]; then
        # Wait until it has quit (it force-exits after 3 s): open would only bring it forward.
        for _ in $(seq 1 20); do
            alive=0
            for pid in $pids; do kill -0 "$pid" 2> /dev/null && alive=1; done
            [ "$alive" -eq 1 ] || break
            sleep 0.5
        done
    fi
    run open "$HOST_APP"
}

# 2. DeckHost. ------------------------------------------------------------------------------
fresh=0
[ -d "$HOST_APP" ] || fresh=1
say "DeckHost: $([ "$fresh" -eq 1 ] && echo "installing" || echo "updating") $HOST_APP"
host_log="$(temp)"
if [ "$dry" -eq 1 ]; then
    run "$root/scripts/install-host.sh" "${host_args[@]+"${host_args[@]}"}"
elif ! "$root/scripts/install-host.sh" "${host_args[@]+"${host_args[@]}"}" 2>&1 | tee "$host_log"; then
    if grep -q -- "--new-identity" "$host_log"; then
        echo
        if confirm "The installed DeckHost is signed another way. Replace it (the iPad pairs once again)?"; then
            host_args+=(--new-identity)
            "$root/scripts/install-host.sh" "${host_args[@]}" || die "DeckHost install failed (above)."
        else
            die "Stopped. Run again with --new-identity when ready (docs/release.md 2)."
        fi
    else
        die "DeckHost install failed (above)."
    fi
fi
new_identity=0
case " ${host_args[*]+"${host_args[*]}"} " in
    *" --new-identity "*)
        new_identity=1
        todo "iPad: Settings > Forget This Mac, then Mac menu > Pair Device… and Scan Code on the iPad;
     remove the old iPad entry in deckOS Settings > Devices." ;;
esac

# 3. macOS permissions: stale entries from older builds show switches that do nothing. -------
# Only on a first install or when asked: an update keeps the permissions (install-host.sh resets
# them itself after --new-identity).
if [ "$reset_tcc" -eq 1 ] || { [ "$fresh" -eq 1 ] && [ "$new_identity" -eq 0 ]; }; then
    say "Resetting DeckHost's macOS permissions (macOS asks again at first use)"
    run tccutil reset All "$BUNDLE_ID" || failed "tccutil could not reset DeckHost's permissions."
    todo "Allow DeckHost when macOS asks (Accessibility, Automation, Calendar) at the first key that needs it."
fi

# 4. Mixr. ----------------------------------------------------------------------------------
if [ "$mixr" -eq 1 ]; then
    say "Mixr: $([ -d "/Applications/Mixr.app" ] && echo "updating" || echo "installing")"
    if [ "$dry" -eq 1 ]; then
        echo "   would run: curl -fsSL $MIXR_INSTALL_URL | bash"
    else
        mixr_script="$(temp)"
        if curl -fsSL "$MIXR_INSTALL_URL" -o "$mixr_script" && bash "$mixr_script"; then
            todo "Mixr menu > Allow Access, then allow audio recording (again after an update if asked)."
        else
            failed "Mixr install failed (above); run: curl -fsSL $MIXR_INSTALL_URL | bash"
        fi
    fi
fi

# 5. config.json: restore a backup, then the Dashboard layout, then Reload. -----------------
if [ "$dry" -eq 0 ]; then
    # A first launch writes the example config.json; wait for it.
    for _ in $(seq 1 20); do [ -f "$CONFIG" ] && break; sleep 0.5; done
fi
changed_config=0
if [ -n "$restore" ]; then
    [ -f "$restore" ] || die "--restore-config: $restore not found."
    python3 -c 'import json, sys; json.load(open(sys.argv[1], encoding="utf-8"))' "$restore" \
        || die "--restore-config: $restore is not valid JSON."
    say "Restoring config.json from $restore"
    if [ -f "$CONFIG" ]; then
        backup="$CONFIG.backup-$(date +%Y%m%d-%H%M%S)"
        run cp -p "$CONFIG" "$backup"
        echo "   current config.json kept as $backup"
    fi
    run mkdir -p "$SUPPORT"
    run cp "$restore" "$CONFIG"
    run chmod 600 "$CONFIG"
    changed_config=1
fi
# pano-layout.py writes the old layout 3 pages. A config already on the five-tab layout (layoutVersion 4
# or later: a new install, or Use New Layout) must not go back to it (docs/config.md "Use New Layout").
if [ "$layout" -eq 1 ] && [ -f "$CONFIG" ] && python3 -c '
import json, sys
v = json.load(open(sys.argv[1], encoding="utf-8")).get("layoutVersion")
sys.exit(0 if isinstance(v, int) and not isinstance(v, bool) and v >= 4 else 1)' "$CONFIG" 2>/dev/null; then
    say "Dashboard pages: already on the five-tab layout, nothing to lay out"
    echo "   (an edited config moves to it with Settings > General > Layout > Use New Layout...)"
    layout=0
fi
if [ "$layout" -eq 1 ]; then
    say "Laying out the Dashboard pages (scripts/pano-layout.py)"
    if [ "$dry" -eq 1 ]; then
        if [ -f "$CONFIG" ]; then
            python3 "$root/scripts/pano-layout.py" --dry-run "$CONFIG" || true
        else
            echo "   would run: python3 scripts/pano-layout.py (config.json is written at first launch)"
        fi
    elif [ -f "$CONFIG" ]; then
        if python3 "$root/scripts/pano-layout.py" "$CONFIG"; then
            changed_config=1
        else
            failed "pano-layout.py failed (above); config.json not changed."
        fi
    else
        failed "No config.json yet (DeckHost did not start?); run this again later."
    fi
fi
if [ "$changed_config" -eq 1 ]; then
    say "Reloading DeckHost"
    restart_host
fi

# 6. Claude Code: bridge scripts and settings, then the reply channel. -----------------------
if [ "$claude" -eq 1 ]; then
    say "Claude Code bridge (limits, tokens, sessions, permission card)"
    bridge_json="$(temp)"
    bridge_arg="--install-claude-bridge"
    [ "$dry" -eq 0 ] || bridge_arg="--claude-bridge-settings"
    # An old DeckHost would open its menu instead of printing: check the binary knows the flag.
    if [ ! -x "$HOST_BIN" ] || ! grep -aq -- "--claude-bridge-settings" "$HOST_BIN"; then
        if [ "$dry" -eq 1 ]; then
            echo "   would write the bridge scripts and add them to ~/.claude/settings.json (after the install)"
        else
            failed "This DeckHost cannot set up the bridge from Terminal; use Set Up… in the panel."
        fi
    elif "$HOST_BIN" "$bridge_arg" > "$bridge_json"; then
        settings_args=("$bridge_json")
        [ "$dry" -eq 0 ] || settings_args=(--dry-run "$bridge_json")
        [ "$yes" -eq 0 ] || settings_args=(--yes "${settings_args[@]}")
        set +e
        python3 "$root/scripts/claude-settings.py" "${settings_args[@]}"
        status=$?
        set -e
        case "$status" in
            0) [ "$dry" -eq 1 ] || todo "Restart Claude Code so new sessions use the bridge." ;;
            3) skipped+=("Claude Code settings.json not changed (you said no); Set Up… in the panel copies it.") ;;
            *) failed "Could not update ~/.claude/settings.json (above)." ;;
        esac
    else
        failed "DeckHost could not write the bridge scripts (above)."
    fi

    say "Claude Code replies from the iPad (deckos channel)"
    if ! command -v claude > /dev/null; then
        echo "   Claude Code (claude) is not installed; skipped."
    else
        if claude mcp get deckos > /dev/null 2>&1; then
            echo "   The deckos channel is already registered."
        else
            echo "   Adds to Claude Code: claude mcp add --scope user deckos -- '$HOST_BIN' --claude-channel"
            if confirm "Register DeckHost as Claude Code's deckos channel?"; then
                claude mcp add --scope user deckos -- "$HOST_BIN" --claude-channel \
                    || failed "claude mcp add failed (above)."
            elif [ "$dry" -eq 0 ]; then
                skipped+=("deckos channel not registered (you said no).")
            fi
        fi
        alias_line="alias claude-deck='claude --dangerously-load-development-channels server:deckos'"
        rc="$HOME/.zshrc"
        case "${SHELL:-}" in
            */zsh|"") ;;
            *) echo "   Your shell is ${SHELL}: add the alias line below to its startup file yourself." ;;
        esac
        if [ -f "$rc" ] && grep -q "alias claude-deck=" "$rc"; then
            echo "   The claude-deck alias is already in ~/.zshrc."
        else
            echo "   Adds to ~/.zshrc: $alias_line"
            if confirm "Add the claude-deck alias to ~/.zshrc?"; then
                printf '\n# deckOS: Claude Code with replies from the iPad (security.md 5.16)\n%s\n' \
                    "$alias_line" >> "$rc"
                todo "Open a new Terminal tab and start Claude Code with claude-deck to reply from the iPad."
            elif [ "$dry" -eq 0 ]; then
                skipped+=("claude-deck alias not added (you said no).")
            fi
        fi
        todo "For replies and the permission card: in deckOS Settings > Claude, turn on the iPad under
     Can Reply to Claude and Send Claude Permission Prompts to Devices (off by default, security.md 5.5)."
    fi
fi

# 7. iPad. ----------------------------------------------------------------------------------
if [ "$ipad" -eq 1 ]; then
    say "iPad: DeckRemote"
    devices="$(temp)"
    ipads=""; wired=0; wired_id=""
    if xcrun devicectl list devices --json-output "$devices" > /dev/null 2>&1; then
        # The same filter as install-remote.sh: paired, physical iPads in reach.
        count="$(plutil -extract result.devices raw -o - "$devices" 2> /dev/null || echo 0)"
        for ((i = 0; i < count; i++)); do
            f() { plutil -extract "result.devices.$i.$1" raw -o - "$devices" 2> /dev/null || true; }
            [ "$(f hardwareProperties.deviceType)" = "iPad" ] || continue
            [ "$(f hardwareProperties.reality)" = "physical" ] || continue
            [ "$(f connectionProperties.pairingState)" = "paired" ] || continue
            [ "$(f connectionProperties.tunnelState)" != "unavailable" ] || continue
            transport="$(f connectionProperties.transportType)"
            ipads="$ipads
     $(f deviceProperties.name) ($(f identifier), $transport)"
            if [ "$transport" = "wired" ]; then
                wired=$((wired + 1)); wired_id="$(f identifier)"
            fi
        done
    fi
    # Other iPads of the family can be in reach over Wi-Fi: install only on the one named in
    # DECKOS_DEVICE, or on the only iPad on the cable. Never guess.
    target=""
    if [ -n "${DECKOS_DEVICE:-}" ]; then
        target="$DECKOS_DEVICE"
    elif [ "$wired" -eq 1 ]; then
        target="$wired_id"
    fi
    [ -z "$ipads" ] || echo "   iPads in reach:$ipads"
    if [ -z "$target" ]; then
        if [ "$wired" -gt 1 ]; then
            why="more than one iPad on a cable"
        else
            why="no iPad on a cable"
        fi
        skipped+=("iPad not updated ($why): connect yours by cable and run this again, set
     DECKOS_DEVICE=<identifier from the list above>, or install deckOS from TestFlight
     (scripts/testflight.sh, docs/release.md 5).")
        echo "   $why and no DECKOS_DEVICE; skipped."
    else
        echo "   Installing on $target"
        run env DECKOS_DEVICE="$target" "$root/scripts/install-remote.sh" \
            || failed "iPad install failed (above)."
        [ "$fresh" -eq 0 ] || todo "iPad: allow Local Network and Camera, then Mac menu > Pair Device… and Scan Code."
    fi
fi

# 8. What is left. --------------------------------------------------------------------------
echo
if [ "$dry" -eq 1 ]; then
    say "Dry run finished; nothing was changed."
else
    say "deckOS is set up."
fi
if [ "${#skipped[@]}" -gt 0 ]; then
    echo "Not done:"
    for line in "${skipped[@]}"; do echo "  - $line"; done
fi
if [ "${#manual[@]}" -gt 0 ]; then
    echo "Left for you (only a person can do these):"
    for line in "${manual[@]}"; do echo "  - $line"; done
fi
echo "Update later: $root/scripts/setup.sh --update"

}

main "$@"

#!/usr/bin/env python3
"""Adds deckOS's Claude Code bridge to ~/.claude/settings.json (docs/setup-and-testing.md 1.6).

Reads the settings that `DeckHost --install-claude-bridge` (or `--claude-bridge-settings`)
prints, a JSON object with `statusLine`, `env` and `hooks`, and merges only those deckOS entries
into the settings file. Everything else in the file is kept (security.md 5.2):

- statusLine: set when there is none. A status line command of your own is kept and passed to the
  bridge as its argument, so the terminal looks the same. One that already runs the bridge is kept.
- env: missing keys are added. A key you set to another value is left alone and reported.
- hooks: deckOS hook entries (commands under deckOS/bin/) are replaced by the new ones; your own
  hooks are kept as they are.

DeckHost's setup window applies the same rules (DeckCore ClaudeSettings.swift, whose tests use this
script's output): change both together.

The change is shown as a diff first and written only after a "y" (or with --yes). A backup is
written next to the file first. Running it again with the same input changes nothing.

Usage: python3 scripts/claude-settings.py [--dry-run] [--yes] BRIDGE_JSON [settings.json]
"""
import copy
import difflib
import json
import os
import shlex
import shutil
import sys
import tempfile
import time

DEFAULT_PATH = "~/.claude/settings.json"
# Every deckOS script lives here (ClaudeBridge.scriptURL); a command naming it is ours.
MARKER = "/deckOS/bin/deckos-claude-"


def is_ours(command):
    return isinstance(command, str) and MARKER in command


def group_is_ours(group):
    hooks = group.get("hooks") if isinstance(group, dict) else None
    return isinstance(hooks, list) and bool(hooks) and all(
        isinstance(h, dict) and is_ours(h.get("command")) for h in hooks)


def merge(settings, bridge):
    """Returns (new settings, notes). `settings` is not changed."""
    out = copy.deepcopy(settings)
    notes = []

    want = bridge["statusLine"]
    have = out.get("statusLine")
    if not isinstance(have, dict) or not have.get("command"):
        out["statusLine"] = want
    elif is_ours(have.get("command")):
        pass  # already the bridge, perhaps with the user's own command as its argument
    elif have.get("type", "command") == "command":
        line = dict(have)
        line["command"] = want["command"] + " " + shlex.quote(have["command"])
        out["statusLine"] = line
        notes.append("your status line command is kept; the bridge runs it")
    else:
        notes.append("statusLine is not a command; left alone (no Claude limits on the iPad)")

    env = out.get("env")
    if env is None:
        env = out["env"] = {}
    if not isinstance(env, dict):
        notes.append("env is not an object; left alone (no token tiles on the iPad)")
    else:
        for key, value in bridge["env"].items():
            if key not in env:
                env[key] = value
            elif env[key] != value:
                notes.append("env %s is %r, not %r: left alone, token tiles may stay empty"
                             % (key, env[key], value))

    hooks = out.get("hooks")
    if hooks is None:
        hooks = out["hooks"] = {}
    if not isinstance(hooks, dict):
        notes.append("hooks is not an object; left alone (no session list on the iPad)")
        return out, notes
    # Drop every old deckOS hook first, so a rerun or a changed script path leaves one copy.
    for event in list(hooks):
        groups = hooks[event]
        if not isinstance(groups, list):
            continue
        kept = []
        for group in groups:
            if group_is_ours(group):
                continue
            if isinstance(group, dict) and isinstance(group.get("hooks"), list):
                inner = [h for h in group["hooks"] if not (isinstance(h, dict) and is_ours(h.get("command")))]
                if not inner:
                    continue
                group = dict(group, hooks=inner)
            kept.append(group)
        if kept or not groups or event in bridge["hooks"]:
            hooks[event] = kept
        else:
            del hooks[event]  # held only deckOS hooks that are no longer used
    for event, groups in bridge["hooks"].items():
        current = hooks.get(event)
        if not isinstance(current, list):
            if current is not None:
                notes.append("hooks.%s is not a list; left alone" % event)
                continue
            current = hooks[event] = []
        current.extend(groups)
    return out, notes


def check_bridge(bridge):
    if not isinstance(bridge, dict):
        raise ValueError("bridge settings are not a JSON object")
    line = bridge.get("statusLine")
    if not isinstance(line, dict) or not is_ours(line.get("command")):
        raise ValueError("bridge settings have no deckOS statusLine")
    if not isinstance(bridge.get("env"), dict) or not isinstance(bridge.get("hooks"), dict):
        raise ValueError("bridge settings have no env or hooks")
    for groups in bridge["hooks"].values():
        if not isinstance(groups, list) or not all(group_is_ours(g) for g in groups):
            raise ValueError("bridge hooks name a command outside deckOS/bin")


def dump(obj):
    return json.dumps(obj, ensure_ascii=False, indent=2) + "\n"


def ask(question):
    # stdin may be the `curl | bash` pipe: ask on the terminal itself.
    try:
        # Two handles: a tty is not seekable, so one "r+" text handle fails on Linux.
        with open("/dev/tty", "w") as out, open("/dev/tty") as answer:
            out.write(question)
            out.flush()
            return answer.readline().strip().lower() in ("y", "yes")
    except OSError:
        return False


def main(argv):
    dry = "--dry-run" in argv
    yes = "--yes" in argv
    args = [a for a in argv if a not in ("--dry-run", "--yes")]
    if not 1 <= len(args) <= 2 or any(a.startswith("-") for a in args):
        print(__doc__.strip().splitlines()[-1], file=sys.stderr)
        return 2
    path = os.path.expanduser(args[1] if len(args) > 1 else DEFAULT_PATH)
    try:
        with open(args[0], encoding="utf-8") as f:
            bridge = json.load(f)
        check_bridge(bridge)
        exists = os.path.exists(path)
        if exists:
            with open(path, encoding="utf-8") as f:
                text = f.read()
            settings = json.loads(text)
            if not isinstance(settings, dict):
                raise ValueError("%s is not a JSON object" % path)
        else:
            text, settings = "", {}
        merged, notes = merge(settings, bridge)
    except (OSError, ValueError, KeyError, TypeError) as e:
        print("Error, %s not touched: %s" % (path, e), file=sys.stderr)
        return 1
    for note in notes:
        print("note: " + note)
    if merged == settings:
        print("%s already has the deckOS bridge; nothing to change." % path)
        return 0
    new_text = dump(merged)
    sys.stdout.writelines(difflib.unified_diff(
        (text if exists else "").splitlines(True), new_text.splitlines(True),
        path if exists else "/dev/null", path))
    if dry:
        print("(--dry-run: %s not changed)" % path)
        return 0
    if not yes and not ask("Write these deckOS entries to %s (a backup is kept)? [y/N] " % path):
        print("Skipped; %s not changed." % path)
        return 3
    directory = os.path.dirname(os.path.realpath(path))
    os.makedirs(directory, mode=0o700, exist_ok=True)
    if exists:
        backup = "%s.deckos-backup-%s" % (path, time.strftime("%Y%m%d-%H%M%S"))
        n = 1
        while os.path.exists(backup):  # never overwrite an earlier backup
            n += 1
            backup = "%s.deckos-backup-%s-%d" % (path, time.strftime("%Y%m%d-%H%M%S"), n)
        shutil.copy2(path, backup)
        os.chmod(backup, 0o600)
        print("backup: %s" % backup)
        mode = os.stat(path).st_mode & 0o777
    else:
        mode = 0o600
    path = os.path.realpath(path)  # keep a symlinked settings.json a symlink
    fd, tmp = tempfile.mkstemp(dir=directory, prefix=".settings-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(new_text)
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise
    print("written: %s. Restart Claude Code (env applies to new sessions)." % path)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

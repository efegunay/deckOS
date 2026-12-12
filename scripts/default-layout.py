#!/usr/bin/env python3
"""Writes docs/examples/default-config.json: the config a new DeckHost install starts with
(DeckCore DefaultConfig.swift, config.md "Format"). Five tabs on the remote (protocol.md 7.3):
Home (Needs You, Claude rings, a Now Playing / weather / calendar stack, a Mac stack), AI
(Claude; DeckHost adds the Codex page when it finds Codex), Audio (Mixr page + Music), Deck
(keys + Apps). After changing it, run it and paste the file into DefaultConfig.swift
(`defaultConfigJSON`); DefaultConfigTests checks the two match byte for byte.

Usage: scripts/default-layout.py [output path]
"""
import json
import sys
from pathlib import Path


def slot(col, row, cs=1, rs=1):
    s = {"col": col, "row": row}
    if cs != 1:
        s["colSpan"] = cs
    if rs != 1:
        s["rowSpan"] = rs
    return s


def tile(cid, col, row, show, cs=1, rs=1, stack=None):
    c = {"controlID": cid, "kind": "key", "col": col, "row": row, "show": show}
    if cs != 1:
        c["colSpan"] = cs
    if rs != 1:
        c["rowSpan"] = rs
    if stack:
        c["stack"] = stack
    return c


def key(cid, col, row, title, action):
    return {"controlID": cid, "kind": "key", "col": col, "row": row, "title": title, "action": action}


def app(bundle):
    return {"type": "app.open", "bundleID": bundle}


def shortcut(code, mods):
    return {"type": "keyboard.shortcut", "shortcut": {"keyCode": code, "modifiers": mods}}


STACK = ["anaMuzik", "anaHava", "anaTakvim"]
MAC = ["anaCPU", "anaBellek", "anaGPU", "anaAg", "anaEnCokCPU"]


def members(ids, s):
    return {i: dict(s) for i in ids}


home = {
    "pageID": "ana",
    "title": "Home",
    "controls": [
        tile("anaIhtiyac", 0, 0, "home.needsYou", 3, 3),
        tile("anaHalkalar", 3, 0, "claude.rings", 2),
        tile("anaMuzik", 3, 1, "media.nowPlaying", 2, stack="anaYigin"),
        tile("anaHava", 3, 1, "weather", 2, stack="anaYigin"),
        tile("anaTakvim", 3, 1, "calendar.next", 2, stack="anaYigin"),
        tile("anaCPU", 3, 2, "mac.cpu", 2, stack="anaMac"),
        tile("anaBellek", 3, 2, "mac.memory", 2, stack="anaMac"),
        tile("anaGPU", 3, 2, "mac.gpu", 2, stack="anaMac"),
        tile("anaAg", 3, 2, "mac.network", 2, stack="anaMac"),
        tile("anaEnCokCPU", 3, 2, "mac.topApps", 2, stack="anaMac"),
    ],
    "layouts": {
        "padPortrait": {"anaIhtiyac": slot(0, 0, 3, 2), "anaHalkalar": slot(0, 2, 3),
                        **members(STACK, slot(0, 3, 3)), **members(MAC, slot(0, 4, 3))},
        "phonePortrait": {"anaIhtiyac": slot(0, 0, 4, 2), "anaHalkalar": slot(0, 2, 4, 2),
                          **members(STACK, slot(0, 4, 2, 2)), **members(MAC, slot(2, 4, 2, 2))},
        # iPhone sideways: rows are short, so the rings and the Now Playing stack get two rows and
        # Needs You and the Mac stack share the bottom row (the Home tab's badge counts waits).
        "phoneLandscape": {"anaHalkalar": slot(0, 0, 2, 2), **members(STACK, slot(2, 0, 3, 2)),
                           "anaIhtiyac": slot(0, 2, 3), **members(MAC, slot(3, 2, 2))},
    },
}

claude = {
    "pageID": "claude",
    "title": "Claude",
    "controls": [
        tile("claudeHalkalar", 0, 0, "claude.rings", 2, 2),
        tile("claudeOturumlar", 2, 0, "claude.sessionList", 3, 2),
        tile("claudeMacDisi", 0, 2, "claude.offMac", 4),
        key("claudeYeni", 4, 2, "New Session", {"type": "claude.newSession"}),
    ],
    "layouts": {
        "padPortrait": {"claudeHalkalar": slot(0, 0, 3, 2), "claudeOturumlar": slot(0, 2, 3, 2),
                        "claudeMacDisi": slot(0, 4, 2), "claudeYeni": slot(2, 4)},
        "phonePortrait": {"claudeHalkalar": slot(0, 0, 4, 2), "claudeOturumlar": slot(0, 2, 4, 3),
                          "claudeMacDisi": slot(0, 5, 2), "claudeYeni": slot(2, 5, 2)},
    },
}

audio = {"pageID": "audio", "title": "Mixer", "dynamic": "audio"}

music = {
    "pageID": "muzik",
    "title": "Music",
    "controls": [tile("muzikKart", 0, 0, "media.nowPlaying", 5, 3)],
    "layouts": {
        "padPortrait": {"muzikKart": slot(0, 0, 3, 5)},
        "phonePortrait": {"muzikKart": slot(0, 0, 4, 6)},
    },
}

deck = {
    "pageID": "main",
    "title": "Deck",
    "controls": [
        key("safari", 0, 0, "Safari", app("com.apple.Safari")),
        key("finder", 1, 0, "Finder", app("com.apple.finder")),
        key("notes", 2, 0, "Notes", app("com.apple.Notes")),
        key("music", 3, 0, "Music", app("com.apple.Music")),
        key("calculator", 4, 0, "Calculator", app("com.apple.calculator")),
        key("spotlight", 0, 1, "Spotlight", shortcut(49, ["command"])),
        key("screenshot", 1, 1, "Screenshot", shortcut(21, ["command", "shift"])),
        key("lock", 2, 1, "Lock Screen", {"type": "system", "action": "lockScreen"}),
        key("sleep", 3, 1, "Sleep", {"type": "system", "action": "sleep"}),
    ],
}

apps = {"pageID": "apps", "title": "Apps", "dynamic": "apps"}

config = {
    "schemaVersion": 1,
    "pages": [home, claude, audio, music, deck, apps],
    "settings": {"allowScripts": False, "allowVPN": False},
    "layoutVersion": 4,
}

out = Path(sys.argv[1]) if len(sys.argv) > 1 else \
    Path(__file__).resolve().parent.parent / "docs/examples/default-config.json"
out.write_text(json.dumps(config, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
print(out)

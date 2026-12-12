#!/usr/bin/env python3
"""Puts the iPad pages of config.json in the phonebox order (docs/config.md "Phonebox layout").

Pages after the run: Home, Claude, Mac, Music, Deck, the user's other pages, then the dynamic
Apps / Audio pages. Deck is the user's own key page ("main"). Each data source has one place
(docs/config.md "Phonebox layout"): Home's bottom row is a Dock of up to 5 keys, moved from
Deck's top row the first time (app.open keys only) and kept on later runs. Page keys on Deck are
removed (page dots, swipe and the overview reach every page), and so is the old "media" page when
it holds only media keys. Temporary test pages (pageID ending in "Test", "muzikTam") and the old
"pano" page are removed, together with page keys and autoPages rules that pointed to them.
Settings and unknown fields are kept. A backup is written next to the file first.

Usage: python3 scripts/pano-layout.py [--dry-run] [path/to/config.json]
Then: deckOS menu -> Reload (⌘R). Running it again gives the same result.
A new install already starts with this layout (DeckCore DefaultConfig.swift is
docs/examples/phonebox-config.json); run it for a config edited before the Dashboard pages, or to
restore this order. After an app update you do not need it: DeckHost adds the layouts below
itself, once per `layoutVersion` (DeckCore LayoutMigration.swift, docs/config.md "Layouts after an update"). Keep PANO_LAYOUTS and
LayoutMigration.swift in step; LayoutMigrationTests compares them through
docs/examples/phonebox-config.json.
Only the layout file is touched; the iPad never sees it (security.md K2).
"""
import json
import os
import shutil
import sys
import tempfile
import time

DEFAULT_PATH = "~/Library/Application Support/deckOS/config.json"

# pageIDs this script owns; a rerun replaces them.
PANO_IDS = ["ana", "claude", "durum", "muzik"]
# Pages that earlier test steps added (pano/test-sirasi-*.md) or that the Dashboard pages replace.
OLD_IDS = {"pano", "muzikTam"}
# The sample config's media-key page: its keys are on the Now Playing card and the Music fader.
MEDIA_ID = "media"
# Home's bottom row: the Dock (docs/config.md "Phonebox layout").
DOCK_ROW = 2
# The tiles earlier versions of this script put in Home's row 2, before the Dock.
PRE_DOCK_IDS = {"anaCPU", "anaGPU", "anaBellek", "anaAg", "anaClaude5"}


def tile(cid, col, row, show, cs=1, rs=1, stack=None):
    c = {"controlID": cid, "kind": "key", "col": col, "row": row, "show": show}
    if cs != 1:
        c["colSpan"] = cs
    if rs != 1:
        c["rowSpan"] = rs
    if stack:
        c["stack"] = stack
    return c


def stacked(cid, show):
    # Smart Stack on Home: same slot for every member (docs/config.md "Smart Stack").
    return tile(cid, 3, 0, show, cs=2, rs=2, stack="anaYigin")


# The 5 x 3 grid of each Dashboard page, drawn after the phonebox screens (tasarim/9-*.png).
PANO_PAGES = [
    # Row 2 is the Dock: filled by arrange() with the user's own keys.
    {"pageID": "ana", "title": "Home", "controls": [
        tile("anaSaat", 0, 0, "clock", cs=3, rs=2),
        stacked("anaMuzik", "media.nowPlaying"),
        stacked("anaOturumlar", "claude.sessionList"),
        stacked("anaHava", "weather"),
        stacked("anaTakvim", "calendar.next"),
    ]},
    {"pageID": "claude", "title": "Claude", "controls": [
        # The 5-hour and weekly limits and the session's context as Activity-style rings.
        tile("claudeHalkalar", 0, 0, "claude.rings", cs=2, rs=2),
        tile("claudeOturumlar", 2, 0, "claude.sessionList", cs=3, rs=2),
        tile("claudeToken", 0, 2, "claude.tokenRate", cs=2),
        tile("claudeMacDisi", 2, 2, "claude.offMac"),
        # Opens the "Write..." sheet on the device: typed text goes to the session (security.md 5.16).
        {"controlID": "claudeYaz", "kind": "key", "col": 3, "row": 2, "title": "Write",
         "action": {"type": "claude.compose"}},
        # Opens a new Claude Code session with the deckOS channel on the Mac (security.md 5.18).
        {"controlID": "claudeYeni", "kind": "key", "col": 4, "row": 2, "title": "New Session",
         "action": {"type": "claude.newSession"}},
    ]},
    {"pageID": "durum", "title": "Mac", "controls": [
        tile("durumCPU", 0, 0, "mac.cpu", cs=2, rs=2),
        tile("durumBellek", 2, 0, "mac.memory", cs=2, rs=2),
        tile("durumGPU", 0, 2, "mac.gpu", cs=2),
        tile("durumAg", 2, 2, "mac.network", cs=2),
        tile("durumEnCokCPU", 4, 0, "mac.topApps", rs=3),
    ]},
    {"pageID": "muzik", "title": "Music", "controls": [
        tile("muzikKart", 0, 0, "media.nowPlaying", cs=4, rs=3),
        {"controlID": "muzikSes", "kind": "fader", "col": 4, "row": 0, "rowSpan": 3, "title": "Volume",
         "action": {"type": "mixr.output.volume"}},
    ]},
]


def at(col, row, cs=1, rs=1):
    slot = {"col": col, "row": row}
    if cs != 1:
        slot["colSpan"] = cs
    if rs != 1:
        slot["rowSpan"] = rs
    return slot


STACK_IDS = ["anaMuzik", "anaOturumlar", "anaHava", "anaTakvim"]


def stack_at(slot):
    # Every member of a Smart Stack sits at the same place (docs/config.md "Layouts").
    return {cid: dict(slot) for cid in STACK_IDS}


# The layout update this output is (HostConfig.currentLayoutVersion in DeckCore; 2 = the default
# pages, which are this script's output for the old sample; 3 = the Claude page's New Session key;
# 4 = the Claude page's Write key).
# Written to the file, so DeckHost does not apply an update to it a second time at its next launch.
LAYOUT_VERSION = 4


# Own layouts for iPad portrait (3 x 5) and iPhone portrait (4 x 6), drawn after the approved
# redesign (deckos/yeni-arayuz): widget sizes on the Home Screen grid, no gaps. iPhone landscape
# (5 x 3) uses the base grid as it is. Controls a layout does not name (the Dock keys) go to the
# first free cells in base order (docs/config.md "Layouts"). A layout the user already has on one
# of these pages (Mac page editor) is kept.
PANO_LAYOUTS = {
    "ana": {
        "padPortrait": {"anaSaat": at(0, 0, 3, 1), **stack_at(at(0, 1, 3, 2))},
        # Rows 2-4: the Smart Stack; row 5: the Dock (layouts_for).
        "phonePortrait": {"anaSaat": at(0, 0, 4, 2), **stack_at(at(0, 2, 4, 3))},
    },
    "claude": {
        "padPortrait": {
            "claudeHalkalar": at(0, 0, 3, 2), "claudeOturumlar": at(0, 2, 3, 1),
            "claudeToken": at(0, 3, 2, 1), "claudeYeni": at(2, 3),
            "claudeMacDisi": at(0, 4, 2, 1), "claudeYaz": at(2, 4),
        },
        "phonePortrait": {
            "claudeHalkalar": at(0, 0, 4, 2), "claudeToken": at(0, 2, 2, 1), "claudeYaz": at(0, 3, 2, 1),
            "claudeMacDisi": at(2, 2, 2, 1), "claudeYeni": at(2, 3, 2, 1), "claudeOturumlar": at(0, 4, 4, 2),
        },
    },
    "durum": {
        "padPortrait": {
            "durumCPU": at(0, 0, 2, 2), "durumEnCokCPU": at(2, 0, 1, 2),
            "durumBellek": at(0, 2, 3, 1), "durumGPU": at(0, 3, 3, 1), "durumAg": at(0, 4, 3, 1),
        },
        "phonePortrait": {
            "durumCPU": at(0, 0, 2, 2), "durumBellek": at(2, 0, 2, 2),
            "durumGPU": at(0, 2, 2, 2), "durumAg": at(2, 2, 2, 2), "durumEnCokCPU": at(0, 4, 4, 2),
        },
    },
    "muzik": {
        "padPortrait": {"muzikKart": at(0, 0, 3, 4), "muzikSes": at(0, 4, 3, 1)},
        "phonePortrait": {"muzikKart": at(0, 0, 4, 5), "muzikSes": at(0, 5, 4, 1)},
    },
}


# iPhone portrait has 4 columns: the Dock is the bottom row (6) with its first 4 keys, like the
# iPhone's own Dock; a 5th key is hidden in the layout, and the iPhone draws it in the Dock row
# with the others (protocol.md 7.1 "Dock row").
PHONE_DOCK_ROW = 5
PHONE_DOCK_KEYS = 4


# Layouts earlier versions of this script wrote, so a later run recognises them as its own.
PREVIOUS_LAYOUTS = {
    "claude": [{
        # Layout version 3, before the Write key.
        "padPortrait": {
            "claudeHalkalar": at(0, 0, 3, 2), "claudeOturumlar": at(0, 2, 3, 1),
            "claudeToken": at(0, 3, 2, 1), "claudeYeni": at(2, 3), "claudeMacDisi": at(0, 4, 3, 1),
        },
        "phonePortrait": {
            "claudeHalkalar": at(0, 0, 4, 2), "claudeToken": at(0, 2, 2, 2),
            "claudeMacDisi": at(2, 2, 2, 1), "claudeYeni": at(2, 3, 2, 1), "claudeOturumlar": at(0, 4, 4, 2),
        },
    }, {
        # Layout version 2, before the New Session key.
        "padPortrait": {
            "claudeHalkalar": at(0, 0, 3, 2), "claudeOturumlar": at(0, 2, 3, 1),
            "claudeToken": at(0, 3, 3, 1), "claudeMacDisi": at(0, 4, 3, 1),
        },
        "phonePortrait": {
            "claudeHalkalar": at(0, 0, 4, 2), "claudeToken": at(0, 2, 2, 2),
            "claudeMacDisi": at(2, 2, 2, 2), "claudeOturumlar": at(0, 4, 4, 2),
        },
    }, {
        "padPortrait": {
            "claude5Saat": at(0, 0), "claudeHafta": at(1, 0), "claudeBaglam": at(2, 0),
            "claudeToken": at(0, 1, 3, 1), "claudeOturumlar": at(0, 2, 3, 2),
            "claudeMacDisi": at(0, 4, 3, 1),
        },
        "phonePortrait": {
            "claude5Saat": at(0, 0, 2, 2), "claudeHafta": at(2, 0, 2, 2),
            "claudeToken": at(0, 2, 2, 2), "claudeBaglam": at(2, 2, 2, 1),
            "claudeMacDisi": at(2, 3, 2, 1), "claudeOturumlar": at(0, 4, 4, 2),
        },
    }],
    "ana": [{
        "padPortrait": PANO_LAYOUTS["ana"]["padPortrait"],
        "phonePortrait": {"anaSaat": at(0, 0, 4, 2), **stack_at(at(0, 2, 4, 2))},
    }],
}


def is_script_layout(pid, own, dock_ids):
    """True when `own` is what this script (now or earlier) wrote, whatever the Dock held then."""
    if not isinstance(own, dict):
        return False
    stripped = json.loads(json.dumps(own))
    phone = stripped.get("phonePortrait")
    if pid == "ana" and isinstance(phone, dict):
        # Dock keys of that run: one-cell entries in the Dock row, or hidden; never the tiles.
        tiles = {"anaSaat", *STACK_IDS}
        stripped["phonePortrait"] = {cid: slot for cid, slot in phone.items()
                                     if cid in tiles or cid not in dock_ids and not _dock_slot(slot)}
    known = [PANO_LAYOUTS.get(pid)] + PREVIOUS_LAYOUTS.get(pid, [])
    return any(stripped == k for k in known if k is not None)


def _dock_slot(slot):
    return isinstance(slot, dict) and (slot == {"hidden": True} or slot.get("row") == PHONE_DOCK_ROW)


def layouts_for(pid, dock):
    """This script's layouts for a page, with the Home Dock's keys placed on iPhone portrait."""
    default = PANO_LAYOUTS.get(pid)
    if default is None:
        return None
    layouts = json.loads(json.dumps(default))
    if pid == "ana" and dock:
        phone = layouts.setdefault("phonePortrait", {})
        for i, c in enumerate(sorted(dock, key=lambda c: c["col"])):
            if i < PHONE_DOCK_KEYS:
                phone[c["controlID"]] = at(i, PHONE_DOCK_ROW)
            else:
                phone[c["controlID"]] = {"hidden": True}
    return layouts


def is_temporary(page):
    pid = page.get("pageID", "")
    return pid in OLD_IDS or pid.endswith("Test")


def is_media_page(page):
    """The sample config's media page: only media keys and a back key, nothing of the user's."""
    if page.get("pageID") != MEDIA_ID or page.get("dynamic"):
        return False
    controls = page.get("controls")
    if not isinstance(controls, list) or not controls:
        return False
    for c in controls:
        action = c.get("action") if isinstance(c, dict) else None
        if not isinstance(action, dict):
            return False
        if action.get("type") == "media.key":
            continue
        if action.get("type") == "page" and action.get("back") is True:
            continue
        return False
    return True


def is_page_key(control):
    action = control.get("action") or {}
    return isinstance(action, dict) and action.get("type") == "page"


def is_dock_key(control, row):
    """A plain one-cell key in `row` that is not a tile, a stack member or a page key."""
    return (isinstance(control, dict) and control.get("kind") == "key" and control.get("row") == row
            and "show" not in control and "stack" not in control
            and control.get("colSpan", 1) == 1 and control.get("rowSpan", 1) == 1
            and isinstance(control.get("col"), int) and 0 <= control["col"] < 5
            and not is_page_key(control))


def pack_deck(controls, report):
    """Deck left with an empty top row (its app keys went to the Dock): its keys move up and left
    in reading order, like Home Screen icons, so no holes are left. Only a page of one-cell keys
    without own layouts, on the 5 x 3 base grid; a Deck with anything in row 0 stays as it is."""
    keys = [c for c in controls if isinstance(c, dict)]
    if not keys or len(keys) != len(controls) or len(keys) > 15:
        return controls
    if any(c.get("row") == 0 for c in keys):
        return controls
    if any(c.get("kind") != "key" or c.get("colSpan", 1) != 1 or c.get("rowSpan", 1) != 1
           or "stack" in c or "show" in c or not isinstance(c.get("row"), int)
           or not isinstance(c.get("col"), int) for c in keys):
        return controls
    ordered = sorted(keys, key=lambda c: (c["row"], c["col"]))
    for i, c in enumerate(ordered):
        c["col"], c["row"] = i % 5, i // 5
    report.append("packed: Deck keys moved up and left to fill the empty top row")
    return ordered


def page_target(control):
    action = control.get("action") or {}
    if action.get("type") == "page":
        return action.get("pageID")
    return None


def arrange(config):
    """Returns (new config, report lines). Raises ValueError when the file cannot be arranged."""
    pages = config.get("pages")
    if not isinstance(pages, list) or not pages:
        raise ValueError("config.json has no pages")
    report = []
    rest = []
    dock = None  # the Dock of an earlier run, kept as it is
    own_layouts = {}  # layouts the user made for these pages (Mac page editor), kept
    for page in pages:
        if not isinstance(page, dict):
            raise ValueError("a page is not a JSON object")
        pid = page.get("pageID")
        if pid == "ana" and isinstance(page.get("controls"), list):
            row2 = [c for c in page["controls"] if isinstance(c, dict) and c.get("row") == DOCK_ROW]
            # This script's own pre-Dock tiles in row 2: fill the Dock from Deck this time.
            if not any(c.get("controlID") in PRE_DOCK_IDS for c in row2):
                dock = [c for c in row2 if is_dock_key(c, DOCK_ROW)]
                for c in row2:
                    if not is_dock_key(c, DOCK_ROW):
                        report.append("removed: %s from the Home Dock (not a one-cell key)"
                                      % c.get("controlID"))
        if pid in PANO_IDS and isinstance(page.get("layouts"), dict) and page["layouts"]:
            own_layouts[pid] = page["layouts"]
        if pid in PANO_IDS:
            report.append("rewritten: %s (%s)" % (pid, page.get("title", "")))
            continue  # replaced below
        if is_temporary(page) or is_media_page(page):
            report.append("removed: %s (%s)" % (pid, page.get("title", "")))
            continue
        rest.append(page)

    kept_ids = set(PANO_IDS) | {p.get("pageID") for p in rest}
    for page in rest:
        controls = page.get("controls")
        if not isinstance(controls, list):
            continue
        keep = []
        for c in controls:
            target = page_target(c)
            if target is not None and target not in kept_ids:
                report.append("removed: key %s (went to page %s)" % (c.get("controlID"), target))
                continue
            keep.append(c)
        # A stack left with one member would make the host refuse the file (SmartStack rules).
        for name in {c.get("stack") for c in keep if c.get("stack")}:
            members = [c for c in keep if c.get("stack") == name]
            if len(members) < 2:
                for c in members:
                    del c["stack"]
        page["controls"] = keep

    # Deck: the user's key page. "main" if it exists, else the first page that is not dynamic.
    static = [p for p in rest if not p.get("dynamic")]
    deck = next((p for p in static if p.get("pageID") == "main"), static[0] if static else None)
    others = [p for p in static if p is not deck]
    dynamic = [p for p in rest if p.get("dynamic")]
    if deck is not None:
        deck["title"] = "Deck"
        controls = deck.get("controls") if isinstance(deck.get("controls"), list) else []
        # Page dots, swipe and the overview reach every page; page keys only took key space.
        for c in [c for c in controls if isinstance(c, dict) and is_page_key(c)]:
            report.append("removed: key %s (page key on Deck)" % c.get("controlID"))
        controls = [c for c in controls if not (isinstance(c, dict) and is_page_key(c))]
        if dock is None:
            # First run: Deck's top-row app keys move to the Dock, in the same columns.
            moved = [c for c in controls if is_dock_key(c, 0)
                     and (c.get("action") or {}).get("type") == "app.open"]
            controls = [c for c in controls if not any(c is m for m in moved)]
            dock = []
            for c in moved:
                c["row"] = DOCK_ROW
                dock.append(c)
                report.append("moved: key %s from Deck to the Home Dock" % c.get("controlID"))
        if not deck.get("layouts"):
            controls = pack_deck(controls, report)
        deck["controls"] = controls

    used = {c.get("controlID") for p in rest for c in (p.get("controls") or [])}
    for page in PANO_PAGES:
        for c in page["controls"]:
            if c["controlID"] in used:
                raise ValueError("controlID already in use: %s" % c["controlID"])

    new_pages = json.loads(json.dumps(PANO_PAGES))  # fresh copies
    dock = dock or []
    dock_ids = {c.get("controlID") for c in dock}
    pano_ids = {c["controlID"] for page in PANO_PAGES for c in page["controls"]}
    for c in dock:
        if c.get("controlID") in used or c.get("controlID") in pano_ids:
            raise ValueError("controlID already in use: %s" % c.get("controlID"))
    if len(dock_ids) != len(dock) or len({c["col"] for c in dock}) != len(dock):
        raise ValueError("the Home Dock has two keys with the same controlID or column")
    new_pages[0]["controls"] += dock
    for page in new_pages:
        pid = page["pageID"]
        default = layouts_for(pid, dock)
        own = own_layouts.get(pid)
        # An earlier run's layouts (another Dock, or before the iPhone Dock row) are this script's.
        if own is not None and own != default and not is_script_layout(pid, own, dock_ids):
            # The user's own layout (Mac page editor), minus controls this run removed, so the
            # host does not refuse the file (docs/config.md "Layouts").
            ids = {c.get("controlID") for c in page["controls"]}
            kept = {}
            for name, slots in own.items():
                if not isinstance(slots, dict):
                    continue
                kept[name] = {cid: slot for cid, slot in slots.items() if cid in ids}
                for cid in sorted(set(slots) - ids):
                    report.append("removed: %s from your %s layout on %s" % (cid, name, pid))
            page["layouts"] = kept
            report.append("kept: your own layouts on %s" % pid)
        elif default is not None:
            page["layouts"] = default
    new_pages += ([deck] if deck is not None else []) + others + dynamic
    config["pages"] = new_pages

    rules = config.get("autoPages")
    if isinstance(rules, list):
        keep = [r for r in rules if not isinstance(r, dict) or r.get("page") in kept_ids]
        if len(keep) != len(rules):
            report.append("removed: %d automatic page rule(s)" % (len(rules) - len(keep)))
        config["autoPages"] = keep

    version = config.get("layoutVersion")
    if isinstance(version, bool) or not isinstance(version, int) or version < LAYOUT_VERSION:
        config["layoutVersion"] = LAYOUT_VERSION

    report.append("order: " + ", ".join(p.get("title", p.get("pageID", "?")) for p in new_pages))
    return config, report


def main(argv):
    dry = "--dry-run" in argv
    args = [a for a in argv if a != "--dry-run"]
    if len(args) > 1 or any(a.startswith("-") for a in args):
        print("Usage: python3 scripts/pano-layout.py [--dry-run] [config.json]", file=sys.stderr)
        return 2
    path = os.path.expanduser(args[0] if args else DEFAULT_PATH)
    try:
        with open(path, encoding="utf-8") as f:
            config = json.load(f)
        if not isinstance(config, dict):
            raise ValueError("config.json is not a JSON object")
        config, report = arrange(config)
    except (OSError, ValueError, TypeError, AttributeError) as e:
        print("Error, file not touched: %s" % e, file=sys.stderr)
        return 1
    for line in report:
        print(line)
    if dry:
        print("(--dry-run: file not changed)")
        return 0
    backup = "%s.backup-%s" % (path, time.strftime("%Y%m%d-%H%M%S"))
    n = 1
    while os.path.exists(backup):  # never overwrite an earlier backup
        n += 1
        backup = "%s.backup-%s-%d" % (path, time.strftime("%Y%m%d-%H%M%S"), n)
    shutil.copy2(path, backup)
    os.chmod(backup, 0o600)
    path = os.path.realpath(path)  # keep a symlinked config.json a symlink
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".config-")  # 0600, security.md 6
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(config, f, ensure_ascii=False, indent=2)
            f.write("\n")
        os.chmod(tmp, 0o600)
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise
    print("backup: %s" % backup)
    print("done. In the menu bar: deckOS -> Reload (⌘R).")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

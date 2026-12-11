#!/usr/bin/env python3
"""Puts the iPad pages of config.json in the phonebox order (docs/config.md "Phonebox düzeni").

Pages after the run: Ana, Claude, Durum, Müzik, Deck, the user's other pages, then the dynamic
Uygulamalar / Ses pages. Deck is the user's own key page ("main"); its keys, Mixr controls and
shortcuts are kept as they are. Temporary test pages (pageID ending in "Test", "muzikTam") and
the old "pano" page are removed, together with page keys and autoPages rules that pointed to
them. Settings and unknown fields are kept. A backup is written next to the file first.

Usage: python3 scripts/pano-layout.py [--dry-run] [path/to/config.json]
Then: deckOS menu -> Yeniden yükle (⌘R). Running it again gives the same result.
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
# Pages that earlier test steps added (pano/test-sirasi-*.md) or that the Pano pages replace.
OLD_IDS = {"pano", "muzikTam"}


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
    # Smart stack on Ana: same slot for every member (docs/config.md "Akıllı yığın").
    return tile(cid, 3, 0, show, cs=2, rs=2, stack="anaYigin")


# The 5 x 3 grid of each Pano page, drawn after the phonebox screens (tasarim/9-*.png).
PANO_PAGES = [
    {"pageID": "ana", "title": "Ana", "controls": [
        tile("anaSaat", 0, 0, "clock", cs=3, rs=2),
        stacked("anaMuzik", "media.nowPlaying"),
        stacked("anaOturumlar", "claude.sessionList"),
        stacked("anaHava", "weather"),
        stacked("anaTakvim", "calendar.next"),
        tile("anaCPU", 0, 2, "mac.cpu"),
        tile("anaGPU", 1, 2, "mac.gpu"),
        tile("anaBellek", 2, 2, "mac.memory"),
        tile("anaAg", 3, 2, "mac.network"),
        tile("anaClaude5", 4, 2, "claude.fiveHour"),
    ]},
    {"pageID": "claude", "title": "Claude", "controls": [
        tile("claude5Saat", 0, 0, "claude.fiveHour"),
        tile("claudeHafta", 1, 0, "claude.sevenDay"),
        tile("claudeBaglam", 2, 0, "claude.sessions"),
        tile("claudeToken", 3, 0, "claude.tokenRate", cs=2, rs=2),
        tile("claudeOturumlar", 0, 1, "claude.sessionList", cs=3, rs=2),
        tile("claudeBaglanti", 3, 2, "deckos.connection", cs=2),
    ]},
    {"pageID": "durum", "title": "Durum", "controls": [
        tile("durumCPU", 0, 0, "mac.cpu", cs=2),
        tile("durumGPU", 2, 0, "mac.gpu", cs=2),
        tile("durumBellek", 0, 1, "mac.memory", cs=2),
        tile("durumAg", 2, 1, "mac.network", cs=2),
        tile("durumEnCokCPU", 4, 0, "mac.topApps", rs=3),
        tile("durumTakvim", 0, 2, "calendar.next", cs=2),
        tile("durumHava", 2, 2, "weather", cs=2),
    ]},
    {"pageID": "muzik", "title": "Müzik", "controls": [
        tile("muzikKart", 0, 0, "media.nowPlaying", cs=5, rs=3),
    ]},
]


def is_temporary(page):
    pid = page.get("pageID", "")
    return pid in OLD_IDS or pid.endswith("Test")


def page_target(control):
    action = control.get("action") or {}
    if action.get("type") == "page":
        return action.get("pageID")
    return None


def arrange(config):
    """Returns (new config, report lines). Raises ValueError when the file cannot be arranged."""
    pages = config.get("pages")
    if not isinstance(pages, list) or not pages:
        raise ValueError("config.json'da sayfa yok")
    report = []
    rest = []
    for page in pages:
        if not isinstance(page, dict):
            raise ValueError("sayfa bir JSON nesnesi değil")
        pid = page.get("pageID")
        if pid in PANO_IDS:
            report.append("yeniden yazıldı: %s (%s)" % (pid, page.get("title", "")))
            continue  # replaced below
        if is_temporary(page):
            report.append("kaldırıldı: %s (%s)" % (pid, page.get("title", "")))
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
                report.append("kaldırıldı: %s tuşu (%s sayfasına gidiyordu)" % (c.get("controlID"), target))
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

    used = {c.get("controlID") for p in rest for c in (p.get("controls") or [])}
    for page in PANO_PAGES:
        for c in page["controls"]:
            if c["controlID"] in used:
                raise ValueError("controlID zaten kullanılıyor: %s" % c["controlID"])

    new_pages = json.loads(json.dumps(PANO_PAGES))  # fresh copies
    new_pages += ([deck] if deck is not None else []) + others + dynamic
    config["pages"] = new_pages

    rules = config.get("autoPages")
    if isinstance(rules, list):
        keep = [r for r in rules if not isinstance(r, dict) or r.get("page") in kept_ids]
        if len(keep) != len(rules):
            report.append("kaldırıldı: %d otomatik sayfa kuralı" % (len(rules) - len(keep)))
        config["autoPages"] = keep

    report.append("sıra: " + ", ".join(p.get("title", p.get("pageID", "?")) for p in new_pages))
    return config, report


def main(argv):
    dry = "--dry-run" in argv
    args = [a for a in argv if a != "--dry-run"]
    if len(args) > 1 or any(a.startswith("-") for a in args):
        print("Kullanım: python3 scripts/pano-layout.py [--dry-run] [config.json]", file=sys.stderr)
        return 2
    path = os.path.expanduser(args[0] if args else DEFAULT_PATH)
    try:
        with open(path, encoding="utf-8") as f:
            config = json.load(f)
        if not isinstance(config, dict):
            raise ValueError("config.json bir JSON nesnesi değil")
        config, report = arrange(config)
    except (OSError, ValueError, TypeError, AttributeError) as e:
        print("Hata, dosyaya dokunulmadı: %s" % e, file=sys.stderr)
        return 1
    for line in report:
        print(line)
    if dry:
        print("(--dry-run: dosya değişmedi)")
        return 0
    backup = "%s.yedek-%s" % (path, time.strftime("%Y%m%d-%H%M%S"))
    n = 1
    while os.path.exists(backup):  # never overwrite an earlier backup
        n += 1
        backup = "%s.yedek-%s-%d" % (path, time.strftime("%Y%m%d-%H%M%S"), n)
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
    print("yedek: %s" % backup)
    print("tamam. Menü çubuğunda deckOS -> Yeniden yükle (⌘R).")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

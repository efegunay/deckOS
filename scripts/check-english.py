#!/usr/bin/env python3
"""Lists Turkish text left in deckOS user-facing files: app code, DeckCore sources, scripts and docs.

The UI and docs are English (Turkish can come back later as a localization). A line is reported when
it has a Turkish letter, or a common Turkish word inside a string literal or comment (code) or
anywhere (Markdown). Test files are skipped: some use Turkish input on purpose. A line that must keep
Turkish (a place name, a data key) carries the marker `tr-ok`. Exit status 1 when anything is found.

Usage: python3 scripts/check-english.py
"""
import os
import re
import subprocess
import sys

TURKISH_LETTERS = re.compile("[çğıöşüÇĞİÖŞÜ]")
WORDS = """ve ile bir yok icin için veya sayfa sayfasi uygulama uygulamalar dosya cihaz cihazlar kural kurallar
eylem betik betikler dakika saniye oturum oturumlar kapat kapali kapalı açık yeni eski sonra önce
bekle bekliyor ekran anahtar tamam iptal panoya gibi sadece yalnizca zaten artik henuz simdi bugun
yarin hafta saat izin onay ayar ayarlar ayarlari hazir hazirlanamadi bulunamadi okunamadi yazilamadi
olmali olarak degil uyku medya sessiz oynat duraklat geri ileri sonraki onceki muzik kaydet bitti
unut eslestir baglan baglanti adres sehir hava takvim etkinlik toplanti kutucuk yigin pano kisayol
tuslar oturumu kilitle ekrani""".split()
WORD_RE = re.compile(r"(?<![\w./-])(" + "|".join(sorted(set(WORDS), key=len, reverse=True)) + r")(?![\w/-])",
                     re.IGNORECASE)
LITERAL_OR_COMMENT = re.compile(r'"(?:[^"\\]|\\.)*"|//.*$|#.*$|/\*.*?\*/|^\s*\*.*$|^\s*///.*$')
CODE_EXT = (".swift", ".py", ".sh", ".yml", ".yaml", ".plist", ".json")
TEXT_EXT = (".md",)


def tracked(root):
    try:
        out = subprocess.run(["git", "-C", root, "ls-files"], capture_output=True, text=True, check=True).stdout
        return out.splitlines()
    except (OSError, subprocess.CalledProcessError):  # no git (or a CI container that refuses the repo)
        paths = []
        for top, dirs, names in os.walk(root):
            dirs[:] = [d for d in dirs if not d.startswith(".") or d in (".github",)]
            dirs[:] = [d for d in dirs if d != ".build"]
            paths += [os.path.relpath(os.path.join(top, n), root) for n in names]
        return paths


def files(root):
    for path in tracked(root):
        if "/Tests/" in path or path.startswith((".claude/", ".agents/")) or path == "scripts/check-english.py":
            continue
        if path.endswith(CODE_EXT + TEXT_EXT):
            yield path


def hits(path, text):
    fenced = False
    for number, line in enumerate(text.splitlines(), 1):
        if path.endswith(TEXT_EXT) and line.lstrip().startswith("```"):
            fenced = not fenced
        if "tr-ok" in line:
            continue
        if TURKISH_LETTERS.search(line):
            yield number, line
            continue
        if fenced:
            continue  # JSON and shell examples: ids only (Turkish letters are still checked above)
        parts = [line] if path.endswith(TEXT_EXT) else [m.group(0) for m in LITERAL_OR_COMMENT.finditer(line)]
        # Code spans in Markdown and `...` in comments hold identifiers (pageIDs such as `ana`).
        # Lowercase one-word literals are ids (pageID "ana"); a capitalized one is display text.
        if any(WORD_RE.search(re.sub(r"`[^`]*`", "", p)) for p in parts
               if " " in p.strip(' "') or re.match(r'"[A-Z]', p)):
            yield number, line


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    found = 0
    for path in files(root):
        with open(os.path.join(root, path), encoding="utf-8", errors="replace") as f:
            text = f.read()
        for number, line in hits(path, text):
            found += 1
            print("%s:%d: %s" % (path, number, line.strip()[:160]))
    print("%d Turkish line(s) found" % found, file=sys.stderr)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Applications par défaut (Réglages › Général › Applications par défaut).

    default-apps.py list            → JSON [{key, label, current, apps: [{id, name, icon}]}]
    default-apps.py set <rôle> <id>  → écrit le choix pour tous les types du rôle (xdg-mime default → ~/.config/mimeapps.list)
    default-apps.py --test           → auto-test

Un rôle couvre plusieurs types (navigateur : http, https, html…). Les candidats sont les .desktop installés qui
déclarent le type principal du rôle (MimeType=). Le navigateur est aussi réglé par `xdg-settings`, et le terminal
écrit ~/.config/xdg-terminals.list (lu par xdg-terminal-exec) en plus de [general] terminal de Quick-Bar.
"""
import configparser
import glob
import json
import os
import subprocess
import sys

HOME = os.path.expanduser("~")
ROLES = [
    ("browser", "Navigateur web", ["x-scheme-handler/https", "x-scheme-handler/http", "text/html", "application/xhtml+xml"]),
    ("files", "Gestionnaire de fichiers", ["inode/directory"]),
    ("text", "Éditeur de texte", ["text/plain", "text/markdown", "application/x-shellscript", "text/x-python", "application/json",
                                  "application/toml", "text/x-csrc", "text/x-c++src", "application/xml", "text/x-log"]),
    ("image", "Images", ["image/png", "image/jpeg", "image/webp", "image/gif", "image/bmp", "image/svg+xml", "image/tiff"]),
    ("video", "Vidéos", ["video/mp4", "video/x-matroska", "video/webm", "video/quicktime", "video/x-msvideo"]),
    ("audio", "Musique", ["audio/mpeg", "audio/flac", "audio/ogg", "audio/x-wav", "audio/opus", "audio/mp4"]),
    ("pdf", "PDF", ["application/pdf"]),
    ("archive", "Archives", ["application/zip", "application/x-tar", "application/gzip", "application/x-7z-compressed",
                             "application/vnd.rar", "application/x-xz", "application/zstd"]),
    ("mail", "Courriel", ["x-scheme-handler/mailto"]),
]
DIRS = [f"{HOME}/.local/share/applications", f"{HOME}/.local/share/flatpak/exports/share/applications",
        "/var/lib/flatpak/exports/share/applications", "/usr/local/share/applications", "/usr/share/applications"]


def parse_desktop(text):
    """Section [Desktop Entry] d'un .desktop → dict (None si masqué ou invalide)."""
    cp = configparser.RawConfigParser(strict=False, interpolation=None)
    cp.optionxform = str
    try:
        cp.read_string(text)
        e = cp["Desktop Entry"]
    except Exception:
        return None
    if e.get("NoDisplay", "").lower() == "true" or e.get("Hidden", "").lower() == "true":
        return None
    name = e.get("Name[fr]") or e.get("Name") or ""
    return {"name": name, "icon": e.get("Icon", ""), "mimes": [m for m in e.get("MimeType", "").split(";") if m],
            "terminal": "TerminalEmulator" in e.get("Categories", "")}


def entries():
    """id → entrée, le premier dossier de DIRS gagne (comme XDG)."""
    out = {}
    for d in DIRS:
        for p in sorted(glob.glob(f"{d}/*.desktop")):
            i = os.path.basename(p)
            if i in out:
                continue
            try:
                e = parse_desktop(open(p, encoding="utf-8", errors="ignore").read())
            except OSError:
                continue
            if e:
                out[i] = e
    return out


def current(mime):
    r = subprocess.run(["xdg-mime", "query", "default", mime], capture_output=True, text=True)
    return r.stdout.strip()


def candidates(ents, mime):
    apps = [{"id": i, "name": e["name"], "icon": e["icon"]} for i, e in ents.items() if mime in e["mimes"]]
    return sorted(apps, key=lambda a: a["name"].lower())


def do_list():
    ents = entries()
    out = []
    for key, label, mimes in ROLES:
        cur = current(mimes[0])
        apps = candidates(ents, mimes[0])
        if cur and cur not in [a["id"] for a in apps]:   # appli masquée (NoDisplay, ex. feh) ou qui ne déclare pas le type
            e = ents.get(cur)
            apps.insert(0, {"id": cur, "name": e["name"] if e else cur.removesuffix(".desktop"), "icon": e["icon"] if e else ""})
        out.append({"key": key, "label": label, "current": cur, "apps": apps})
    term = [{"id": i, "name": e["name"], "icon": e["icon"]} for i, e in ents.items() if e["terminal"]]
    out.append({"key": "terminal", "label": "Terminal", "current": "", "apps": sorted(term, key=lambda a: a["name"].lower())})
    print(json.dumps(out, ensure_ascii=False))


def do_set(key, app):
    if key == "terminal":
        with open(f"{HOME}/.config/xdg-terminals.list", "w") as f:
            f.write(app + "\n")
        return 0
    mimes = dict((k, m) for k, _, m in ROLES).get(key)
    if not mimes:
        print(f"rôle inconnu : {key}", file=sys.stderr)
        return 1
    subprocess.run(["xdg-mime", "default", app] + mimes, check=False)
    if key == "browser":
        subprocess.run(["xdg-settings", "set", "default-web-browser", app], capture_output=True)
    return 0


def test():
    e = parse_desktop("[Desktop Entry]\nName=Zen\nName[fr]=Zen FR\nIcon=zen\nMimeType=text/html;x-scheme-handler/https;\n"
                      "Categories=Network;WebBrowser;\n[Desktop Action new]\nName=Nouvelle\n")
    assert e == {"name": "Zen FR", "icon": "zen", "mimes": ["text/html", "x-scheme-handler/https"], "terminal": False}, e
    assert parse_desktop("[Desktop Entry]\nName=X\nNoDisplay=true\n") is None
    assert parse_desktop("pas un desktop") is None
    t = parse_desktop("[Desktop Entry]\nName=kitty\nCategories=System;TerminalEmulator;\n")
    assert t["terminal"] is True
    ents = {"a.desktop": {"name": "b", "icon": "", "mimes": ["image/png"], "terminal": False},
            "c.desktop": {"name": "A", "icon": "", "mimes": ["image/png", "image/jpeg"], "terminal": False},
            "d.desktop": {"name": "z", "icon": "", "mimes": ["video/mp4"], "terminal": False}}
    assert [a["id"] for a in candidates(ents, "image/png")] == ["c.desktop", "a.desktop"]
    assert all(len(m) and "/" in m[0] for _, _, m in ROLES)
    print("ok")


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["--test"]:
        test()
    elif a[:1] == ["list"]:
        do_list()
    elif a[:1] == ["set"] and len(a) == 3:
        sys.exit(do_set(a[1], a[2]))
    else:
        print(__doc__)
        sys.exit(1)

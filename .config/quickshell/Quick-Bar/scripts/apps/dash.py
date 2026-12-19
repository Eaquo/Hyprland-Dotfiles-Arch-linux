#!/usr/bin/env python3
"""Données du lanceur « Tableau » (menus/templates/Apps.qml, [menu] apps_layout = "tableau").

    dash.py           → JSON {"game": {...} | null, "files": [...]}
    dash.py --test    → auto-test

games : les 5 derniers jeux lancés (game = le premier)
game  : le dernier jeu lancé dans Steam, jeux Steam (localconfig.vdf : LastPlayed, Playtime) et raccourcis
        non-Steam (shortcuts.vdf : LastPlayTime). Images : scripts/game/game_art.sh <id de grille>.
        launch = URL steam://rungameid/… (un raccourci non-Steam a un identifiant 64 bits).
files : les 20 derniers fichiers ouverts (~/.local/share/recently-used.xbel) qui existent encore.
"""
import glob
import html
import json
import os
import re
import subprocess
import sys
import time
from urllib.parse import unquote, urlparse

HOME = os.path.expanduser("~")
STEAM = f"{HOME}/.local/share/Steam"
HERE = os.path.dirname(os.path.abspath(__file__))
SKIP = re.compile(r"proton|steam linux runtime|steamworks|redistributable", re.I)


def ago(ts, now=None):
    """Âge lisible d'un horodatage Unix, en français."""
    d = (now or time.time()) - ts
    if d < 3600:
        return f"il y a {max(1, int(d // 60))} min"
    if d < 86400:
        return f"il y a {int(d // 3600)} h"
    if d < 2 * 86400:
        return "hier"
    if d < 7 * 86400:
        return f"il y a {int(d // 86400)} jours"
    return time.strftime("%d/%m", time.localtime(ts))


def playtime(minutes):
    h, m = divmod(int(minutes), 60)
    return f"{h} h {m:02d}" if h else f"{m} min"


def shortcut_ids(appid):
    """appid signé de shortcuts.vdf → (id de grille 32 bits, id de lancement 64 bits)."""
    grid = appid & 0xFFFFFFFF
    return grid, (grid << 32) | 0x02000000


def recent_games(n=5):
    """Les n derniers jeux lancés (jeux Steam et raccourcis non-Steam), du plus récent au plus ancien."""
    try:
        import vdf
    except ImportError:
        return []
    cands = []  # (horodatage, nom, id de grille, url, minutes)
    names = {}
    for lib in [f"{STEAM}/steamapps"] + [os.path.join(p, "steamapps") for p in _libraries()]:
        for acf in glob.glob(f"{lib}/appmanifest_*.acf"):
            try:
                st = vdf.load(open(acf, encoding="utf-8", errors="ignore"))["AppState"]
                names[st["appid"]] = st.get("name", "")
            except Exception:
                pass
    for user in glob.glob(f"{STEAM}/userdata/[1-9]*/config"):
        try:
            apps = vdf.load(open(f"{user}/localconfig.vdf", encoding="utf-8", errors="ignore"))
            apps = apps["UserLocalConfigStore"]["Software"]["Valve"]["Steam"]["apps"]
        except Exception:
            apps = {}
        for aid, a in apps.items():
            ts, name = int(a.get("LastPlayed", 0) or 0), names.get(aid, "")
            if ts and name and not SKIP.search(name):
                cands.append((ts, name, int(aid), f"steam://rungameid/{aid}", int(a.get("Playtime", 0) or 0)))
        try:
            sc = vdf.binary_load(open(f"{user}/shortcuts.vdf", "rb"))["shortcuts"]
        except Exception:
            sc = {}
        for sh in sc.values():
            ts = int(sh.get("LastPlayTime", 0) or 0)
            if ts:
                grid, run = shortcut_ids(int(sh.get("appid", 0)))
                cands.append((ts, sh.get("AppName", "") or sh.get("appname", ""), grid, f"steam://rungameid/{run}", 0))
    cands.sort(key=lambda c: -c[0])
    seen, top = set(), []
    for c in cands:
        if c[2] not in seen:
            seen.add(c[2]); top.append(c)
        if len(top) == n:
            break

    def art(grid):
        try:
            out = subprocess.run([f"{HERE}/../game/game_art.sh", str(grid)], capture_output=True, text=True, timeout=20).stdout.split("\n")
            return [x.strip() for x in (out + ["", "", ""])[:3]]       # bannière, logo, couleurs vives
        except Exception:
            return ["", "", ""]
    from concurrent.futures import ThreadPoolExecutor
    with ThreadPoolExecutor(max_workers=5) as ex:
        arts = list(ex.map(art, [c[2] for c in top]))
    return [{"name": name, "id": grid, "launch": url, "last": ago(ts), "playtime": playtime(m) if m else "",
             "hero": a[0], "logo": a[1], "colors": [c for c in a[2].split(",") if c.startswith("#")]} for (ts, name, grid, url, m), a in zip(top, arts)]


def _libraries():
    try:
        import vdf
        lf = vdf.load(open(f"{STEAM}/steamapps/libraryfolders.vdf", encoding="utf-8"))["libraryfolders"]
        return [v["path"] for v in lf.values() if isinstance(v, dict) and v.get("path")]
    except Exception:
        return []


def parse_xbel(text, now=None, exists=os.path.exists, limit=5):
    """Bookmarks de recently-used.xbel → [{name, path, mime, ago}], du plus récent au plus ancien."""
    out = []
    for m in re.finditer(r'<bookmark\s+href="([^"]+)"[^>]*?modified="([^"]+)"[^>]*>(.*?)</bookmark>', text, re.S):
        href, mod, body = m.groups()
        if not href.startswith("file://"):
            continue
        path = unquote(urlparse(html.unescape(href)).path)
        if not exists(path):
            continue
        mime = (re.search(r'mime-type\s+type="([^"]+)"', body) or [None, ""])[1]
        ts = time.mktime(time.strptime(mod[:19], "%Y-%m-%dT%H:%M:%S")) - time.timezone
        out.append({"name": os.path.basename(path), "path": path, "mime": mime, "ts": ts})
    out.sort(key=lambda x: -x["ts"])
    seen, res = set(), []
    for f in out:
        if f["path"] in seen:
            continue
        seen.add(f["path"])
        f["ago"] = ago(f.pop("ts"), now)
        res.append(f)
    return res[:limit]


def recent_files():
    try:
        return parse_xbel(open(f"{HOME}/.local/share/recently-used.xbel", encoding="utf-8", errors="ignore").read(), limit=20)
    except OSError:
        return []


def icon_path(name):
    """Nom d'icône → fichier (thème hicolor, flatpak, pixmaps), en couleurs d'origine (pas le thème recoloré)."""
    if not name or name.startswith("/"):
        return name if name and os.path.exists(name) else ""
    roots = [f"{HOME}/.local/share/icons", f"{HOME}/.local/share/flatpak/exports/share/icons",
             "/var/lib/flatpak/exports/share/icons", "/usr/share/icons"]
    for size in ("256x256", "128x128", "scalable", "512x512", "96x96", "64x64", "48x48"):
        for r in roots:
            for ext in ("png", "svg"):
                p = f"{r}/hicolor/{size}/apps/{name}.{ext}"
                if os.path.exists(p):
                    return p
    for ext in ("png", "svg", "xpm"):
        if os.path.exists(f"/usr/share/pixmaps/{name}.{ext}"):
            return f"/usr/share/pixmaps/{name}.{ext}"
    return ""


def list_icons():
    """Noms des icônes d'applis installées (hicolor, flatpak, pixmaps), pour le chercheur de logo."""
    roots = [f"{HOME}/.local/share/icons/hicolor", f"{HOME}/.local/share/flatpak/exports/share/icons/hicolor",
             "/var/lib/flatpak/exports/share/icons/hicolor", "/usr/share/icons/hicolor"]
    names = set()
    for r in roots:
        for p in glob.glob(f"{r}/*/apps/*"):
            n = os.path.basename(p).rsplit(".", 1)[0]
            if not n.endswith("-symbolic"):
                names.add(n)
    for p in glob.glob("/usr/share/pixmaps/*.*"):
        names.add(os.path.basename(p).rsplit(".", 1)[0])
    return sorted(names, key=str.lower)


def test():
    now = 1_800_000_000
    assert ago(now - 120, now) == "il y a 2 min"
    assert ago(now - 3 * 3600, now) == "il y a 3 h"
    assert ago(now - 30 * 3600, now) == "hier"
    assert ago(now - 3 * 86400, now) == "il y a 3 jours"
    assert playtime(760) == "12 h 40" and playtime(45) == "45 min"
    grid, run = shortcut_ids(-750338836)          # Phantom Blade Zero (raccourci non-Steam)
    assert grid == 3544628460 and run == (3544628460 << 32) | 0x02000000
    xbel = ('<bookmark href="file:///home/x/a%20b.pdf" added="x" modified="2026-12-18T10:00:00Z" visited="x">'
            '<info><metadata><mime:mime-type type="application/pdf"/></metadata></info></bookmark>'
            '<bookmark href="file:///home/x/gone.txt" added="x" modified="2026-12-18T11:00:00Z" visited="x"></bookmark>'
            '<bookmark href="https://web" added="x" modified="2026-12-18T12:00:00Z" visited="x"></bookmark>'
            '<bookmark href="file:///home/x/c.blend" added="x" modified="2026-12-18T09:00:00Z" visited="x">'
            '<mime:mime-type type="application/x-blender"/></bookmark>')
    r = parse_xbel(xbel, now=1_766_052_000, exists=lambda p: "gone" not in p)
    assert [f["name"] for f in r] == ["a b.pdf", "c.blend"], r
    assert r[0]["mime"] == "application/pdf" and r[0]["path"] == "/home/x/a b.pdf"
    assert icon_path("") == "" and icon_path("/nonexistent/x.png") == ""
    print("ok")


if __name__ == "__main__":
    if "--test" in sys.argv:
        test()
    elif sys.argv[1:2] == ["--list-icons"]:
        print(json.dumps(list_icons()))
    elif sys.argv[1:2] == ["--icons"]:
        print(json.dumps({n: icon_path(n) for n in sys.argv[2:]}))
    else:
        g = recent_games()
        print(json.dumps({"games": g, "game": g[0] if g else None, "files": recent_files()}, ensure_ascii=False))

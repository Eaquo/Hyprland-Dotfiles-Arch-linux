"""Images d'un écran de démarrage Plymouth « chase » Hyprland × CachyOS, d'après plymouth-nixos-chase
(github.com/DanielTallon/nix-packages) : une lumière fait le tour du logo dans le sens horaire, une traînée
s'estompe derrière elle, le reste du logo est atténué. Le logo NixOS est fait de 6 lambdas séparés ; ces
logos-ci ne le sont pas (la goutte Hyprland est un seul tracé), donc la lumière est un faisceau qui tourne
autour du centre du logo au lieu de passer d'un morceau à l'autre.

Usage : python3 chase.py <disposition> <dossier> [images] [traînée°] [atténuation] [hauteur]
  disposition  drop   : goutte Hyprland animée + « CachyOS » en dessous
               cachy  : logo CachyOS animé + mot « Hyprland » en dessous
               duo    : goutte Hyprland et logo CachyOS côte à côte, tous deux animés
               layers : plan T1+B en deux calques (goutte + texte « ❯ cachyos » puis reflet)
  images       nombre d'images pour un tour (36)
  traînée°     longueur de la traînée en degrés (120)
  atténuation  luminosité d'une zone éteinte, 0 à 1 (0.3)
  hauteur      hauteur des logos en pixels (300)
  python3 chase.py --test   vérifie le calcul de la lumière
"""
import math, re, subprocess, sys, tempfile
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw, ImageFont

HERE = Path(__file__).parent
HYPR_SVG = HERE / "hypr-header.svg"          # github.com/hyprwm/Hyprland assets/logo/header.svg (logo ARR : usage perso)
CACHY_SVG = Path("/usr/share/icons/cachyos.svg")
def font_file(pattern):
    """Chemin du fichier de police (fontconfig) — paquets ttf-fira-sans et ttf-jetbrains-mono."""
    return subprocess.run(["fc-match", "-f", "%{file}", pattern], capture_output=True, text=True, check=True).stdout


FONT = font_file("Fira Sans:style=Light")
MONO = font_file("JetBrains Mono:style=Regular")
CYAN, GREY = (0, 229, 208), (138, 150, 156)


def glow(behind, trail):
    """Lumière d'un point situé `behind` degrés derrière la tête (0 = sous la tête) : 1 → 0 sur la traînée."""
    return max(0.0, 1 - behind / trail) if trail > 0 else float(behind < 1)


def render_svg(svg_text, height):
    with tempfile.NamedTemporaryFile("w", suffix=".svg", delete=False) as f:
        f.write(svg_text)
    out = f.name[:-4] + ".png"
    subprocess.run(["rsvg-convert", "-h", str(height), f.name, "-o", out], check=True)
    return Image.open(out).convert("RGBA")


def hypr_parts():
    """(goutte seule, mot « Hyprland » seul) en SVG : header.svg où l'on masque ce qui ne sert pas."""
    s = HYPR_SVG.read_text()
    shapes = list(re.finditer(r"<(path|polygon|rect)\b", s))
    def x0(m):   # abscisse du premier point de la forme
        tag = s[m.start():s.index(">", m.start())]
        v = re.search(r'(?:d="M|points="|x=")\s*(-?[\d.]+)', tag)
        return float(v.group(1)) if v else 1e9
    drop = min(shapes, key=x0)          # la goutte est à gauche du mot « Hyprland »

    def hide(keep):
        out, last = [], 0
        for m in shapes:
            out += [s[last:m.end()], "" if keep(m) else ' display="none"']
            last = m.end()
        return "".join(out) + s[last:]

    drop_svg = hide(lambda m: m is drop)
    word_svg = hide(lambda m: m is not drop)
    # cadrages dans header.svg : la goutte à gauche (x < ~330), le mot à droite
    drop_svg = re.sub(r'viewBox="[^"]+"', 'viewBox="60 330 290 347"', drop_svg, count=1)
    word_svg = re.sub(r'viewBox="[^"]+"', 'viewBox="340 455 580 135"', word_svg, count=1)
    for v in ("width", "height"):
        drop_svg = re.sub(rf'\s{v}="[^"]+"', "", drop_svg, count=1)
        word_svg = re.sub(rf'\s{v}="[^"]+"', "", word_svg, count=1)
    return drop_svg, word_svg


def trim(img):
    box = img.getbbox()
    return img.crop(box) if box else img


def chase_frames(logo, n, trail, dim):
    """n images du logo : faisceau horaire depuis le haut autour du centre de la forme."""
    w, h = logo.size
    cx, cy = w / 2, h / 2
    # angle de chaque pixel, en degrés, horaire depuis le haut (calculé une fois)
    ang = [int(math.degrees(math.atan2(x - cx, cy - y))) % 360 for y in range(h) for x in range(w)]
    alpha = logo.getchannel("A")
    frames = []
    for f in range(n):
        head = 360 * f / n
        lut = [int(255 * (dim + (1 - dim) * glow((head - a) % 360, trail))) for a in range(360)]
        m = Image.new("L", (w, h))
        m.putdata([lut[a] for a in ang])
        img = logo.copy()
        img.putalpha(ImageChops.multiply(alpha, m))
        frames.append(img)
    return frames


def text_img(text, height, color=(235, 235, 235)):
    font = ImageFont.truetype(FONT, height)
    l, t, r, b = font.getbbox(text)
    img = Image.new("RGBA", (r - l + 4, b - t + 4))
    ImageDraw.Draw(img).text((2 - l, 2 - t), text, font=font, fill=color + (255,))
    return img


def build(layout, out, n=36, trail=120.0, dim=0.3, height=300):
    out.mkdir(parents=True, exist_ok=True)
    drop_svg, word_svg = hypr_parts()
    if layout == "drop":
        logo = trim(render_svg(drop_svg, height))
        under = text_img("CachyOS", int(height * 0.22))
        anim = [chase_frames(logo, n, trail, dim)]
    elif layout == "cachy":
        logo = trim(render_svg(CACHY_SVG.read_text(), height))
        under = trim(render_svg(word_svg, int(height * 0.24)))
        anim = [chase_frames(logo, n, trail, dim)]
    else:  # duo
        a = trim(render_svg(drop_svg, height))
        b = trim(render_svg(CACHY_SVG.read_text(), int(height * 0.8)))
        under = None
        anim = [chase_frames(a, n, trail, dim), chase_frames(b, n, trail, dim)]
    for f in range(n):
        if layout == "duo":
            a, b = anim[0][f], anim[1][f]
            gap = height // 3
            W, H = a.width + gap + b.width, max(a.height, b.height)
            img = Image.new("RGBA", (W, H))
            img.alpha_composite(a, (0, (H - a.height) // 2))
            img.alpha_composite(b, (a.width + gap, (H - b.height) // 2))
        else:
            a = anim[0][f]
            gap = height // 8
            W, H = max(a.width, under.width), a.height + gap + under.height
            img = Image.new("RGBA", (W, H))
            img.alpha_composite(a, ((W - a.width) // 2, 0))
            img.alpha_composite(under, ((W - under.width) // 2, a.height + gap))
        img.save(out / f"frame-{f + 1}.png", optimize=True)


def text_line(chars, size, caret):
    """Ligne de terminal « ❯ cachyos » tapée jusqu'à `chars` caractères, curseur bloc cyan si `caret`.
    Toutes les images ont la taille de la ligne complète (le script les centre au même endroit)."""
    font = ImageFont.truetype(MONO, size)
    cw = font.getlength("m")
    full = "❯ cachyos"
    W, H = int(cw * (len(full) + 1.6)), int(size * 1.4)
    img = Image.new("RGBA", (W, H))
    d = ImageDraw.Draw(img)
    top = int(size * 0.15)
    d.text((0, top), "❯", font=font, fill=CYAN + (255,))
    typed = "cachyos"[:chars]
    d.text((cw * 2, top), typed, font=font, fill=GREY + (255,))
    if caret:
        x = cw * (2 + chars)
        d.rectangle((x, top + size * 0.08, x + cw * 0.55, top + size * 1.08), fill=CYAN + (255,))
    return img


def sweep_frames(word, size, n):
    """n images du mot avec un reflet blanc-cyan qui le traverse de gauche à droite (plan B)."""
    font = ImageFont.truetype(FONT, size)
    l, t, r, b = font.getbbox(word)
    W, H = r - l + 8, b - t + 8
    mask = Image.new("L", (W, H))
    ImageDraw.Draw(mask).text((4 - l, 4 - t), word, font=font, fill=255)
    base = (91, 98, 102)
    frames = []
    for f in range(n):
        c = -0.35 * W + 1.7 * W * f / n            # centre du reflet
        row = []
        for x in range(W):
            dd = abs(x - c) / W
            if dd < 0.03:
                col = CYAN
            elif dd < 0.07:
                k = (dd - 0.03) / 0.04
                col = tuple(int(cc + (255 - cc) * k) for cc in CYAN)   # cyan → blanc
            elif dd < 0.2:
                k = (dd - 0.07) / 0.13
                col = tuple(int(255 + (bb - 255) * k) for bb in base)
            else:
                col = base
            row.append(col)
        strip = Image.new("RGB", (W, 1))
        strip.putdata(row)
        img = strip.resize((W, H)).convert("RGBA")
        img.putalpha(mask)
        frames.append(img)
    return frames


def build_layers(out, n=56, trail=120.0, dim=0.3, height=380):
    """Thème à deux calques (plan T1+B) : goutte (n images par tour) + texte (frappe puis reflet)."""
    out.mkdir(parents=True, exist_ok=True)
    drop_svg, _ = hypr_parts()
    for i, img in enumerate(chase_frames(trim(render_svg(drop_svg, height)), n, trail, dim)):
        img.save(out / f"frame-{i + 1}.png", optimize=True)
    line = int(height * 0.1)
    for c in range(8):
        text_line(c, line, True).save(out / f"line-{c}-c.png", optimize=True)
        text_line(c, line, False).save(out / f"line-{c}.png", optimize=True)
    for i, img in enumerate(sweep_frames("CachyOS", int(height * 0.228), n)):
        img.save(out / f"word-{i + 1}.png", optimize=True)



def test():
    assert glow(0, 120) == 1 and glow(60, 120) == 0.5 and glow(120, 120) == 0 and glow(300, 120) == 0
    assert glow(0.5, 0) == 1 and glow(2, 0) == 0
    print("ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["--test"]:
        test()
    else:
        a = sys.argv[1:]
        args = [f(x) for f, x in zip((int, float, float, int), a[2:])]
        build_layers(Path(a[1]), *args) if a[0] == "layers" else build(a[0], Path(a[1]), *args)

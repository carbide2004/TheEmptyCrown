"""Procedurally paints the textures used by the campaign prologue sets (no AI imagery involved).

  python tools/generate_cinematic_textures.py

Outputs (assets/textures/cinematic/):
  banner_<faction>.png  heraldic swallow-tail war banners in faction colours (data/factions.json)
  flame.png / smoke.png / spark.png   particle sprites
  velvet.png / linen.png / floor.png  set dressing for the throne hall
"""
import json
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "textures", "cinematic")
RNG = np.random.default_rng(612)


def hex_rgb(h: str) -> tuple:
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def fbm(w: int, h: int, octaves: int = 5, base: int = 4, seed: int = 0) -> np.ndarray:
    """Cheap value-noise fBm in [0,1]."""
    rng = np.random.default_rng(seed)
    acc = np.zeros((h, w), np.float32)
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        n = base * (2 ** o)
        grid = rng.random((n + 1, n + 1)).astype(np.float32)
        img = Image.fromarray((grid * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC)
        acc += np.asarray(img, np.float32) / 255.0 * amp
        tot += amp
        amp *= 0.5
    return acc / tot


def weave(w: int, h: int) -> np.ndarray:
    """Fine fabric weave pattern around 1.0."""
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    return 1.0 + 0.035 * np.sin(x * 1.9) * np.sin(y * 1.7) + 0.02 * np.sin(y * 0.9 + x * 0.05)


# ---------------------------------------------------------------- heraldry

def charge_layer(fid: str, w: int, h: int, col: tuple) -> Image.Image:
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cx, cy = w / 2, h * 0.40
    c = col + (255,)
    if fid == "aurelia":  # chevron + three bezants, crowned
        t = w * 0.11
        d.polygon([(0, h * 0.58), (cx, h * 0.34), (w, h * 0.58), (w, h * 0.58 + t), (cx, h * 0.34 + t), (0, h * 0.58 + t)], fill=c)
        for (bx, by) in [(w * 0.27, h * 0.20), (w * 0.73, h * 0.20), (cx, h * 0.70)]:
            r = w * 0.085
            d.ellipse([bx - r, by - r, bx + r, by + r], fill=c)
    elif fid == "greystone":  # three peaks
        base = h * 0.56
        for px, ph, pw in [(w * 0.26, h * 0.20, w * 0.26), (cx, h * 0.30, w * 0.34), (w * 0.74, h * 0.20, w * 0.26)]:
            d.polygon([(px - pw, base), (px, base - ph), (px + pw, base)], fill=c)
            d.polygon([(px - pw * 0.28, base - ph * 0.72), (px, base - ph), (px + pw * 0.28, base - ph * 0.72)], fill=(236, 236, 230, 255))
        d.rectangle([0, base, w, base + h * 0.035], fill=c)
    elif fid == "valgard":  # three waves + longship prow
        for k in range(3):
            yy = h * (0.36 + k * 0.12)
            pts = [(x, yy + math.sin(x / w * math.tau * 2.0) * h * 0.022) for x in range(0, w + 1, 4)]
            d.line(pts, fill=c, width=int(h * 0.03))
        # longship: curved hull with dragon prow & stern, mast and square sail
        hull = []
        for k in range(41):
            t = k / 40.0
            x = w * (0.18 + 0.64 * t)
            y = h * 0.285 + math.sin(t * math.pi) * h * 0.035
            hull.append((x, y))
        hull += [(w * 0.80, h * 0.285), (w * 0.86, h * 0.215), (w * 0.82, h * 0.205), (w * 0.79, h * 0.262),
                 (w * 0.21, h * 0.262), (w * 0.18, h * 0.205), (w * 0.14, h * 0.215), (w * 0.20, h * 0.285)]
        d.polygon(hull, fill=c)
        d.rectangle([cx - w * 0.012, h * 0.10, cx + w * 0.012, h * 0.265], fill=c)
        d.polygon([(cx - w * 0.17, h * 0.12), (cx + w * 0.17, h * 0.12), (cx + w * 0.15, h * 0.235), (cx - w * 0.15, h * 0.235)], fill=c)
    elif fid == "frostmarch":  # eight-pointed frost star
        r1, r2 = w * 0.36, w * 0.11
        pts = []
        for k in range(16):
            a = k * math.pi / 8 - math.pi / 2
            r = r1 if k % 2 == 0 else r2
            pts.append((cx + math.cos(a) * r, cy + math.sin(a) * r))
        d.polygon(pts, fill=c)
    elif fid == "ashland":  # three-tongued flame over a burning wheel arc (the burnt Eastern Capital)
        base_y = h * 0.56
        for ox, th, tw, lean in [(-0.17, 0.20, 0.13, -0.05), (0.17, 0.22, 0.13, 0.05), (0.0, 0.34, 0.19, 0.0)]:
            pts = []
            for k in range(48):
                t = k / 47.0
                a = t * math.tau
                # teardrop: round bottom, sharp tip
                rx = math.sin(a) * (1.0 - 0.85 * (0.5 - 0.5 * math.cos(a)) ** 2.2)
                ry = -math.cos(a)
                tip = (0.5 - 0.5 * math.cos(a)) ** 1.6
                x = cx + w * ox + rx * w * tw + lean * w * tip
                y = base_y - h * 0.05 + ry * h * th * 0.55 - h * th * 0.45 * (1 if ry > 0 else 0) * 0
                y = base_y - h * th * tip - h * 0.04 * (1.0 - tip) * (-ry if ry < 0 else 0)
                pts.append((x, y))
            d.polygon(pts, fill=c)
        d.rectangle([w * 0.18, base_y, w * 0.82, base_y + h * 0.03], fill=c)
    elif fid == "solari":  # sun disc with rays
        for k in range(16):
            a = k * math.tau / 16
            l = w * (0.40 if k % 2 == 0 else 0.31)
            d.polygon([(cx + math.cos(a - 0.09) * w * 0.15, cy + math.sin(a - 0.09) * w * 0.15),
                       (cx + math.cos(a) * l, cy + math.sin(a) * l),
                       (cx + math.cos(a + 0.09) * w * 0.15, cy + math.sin(a + 0.09) * w * 0.15)], fill=c)
        r = w * 0.17
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=c)
    else:  # crownlands & others: a crown
        bw, bh = w * 0.56, h * 0.07
        top = cy - h * 0.02
        d.rectangle([cx - bw / 2, top, cx + bw / 2, top + bh], fill=c)
        for k in range(5):
            px = cx - bw / 2 + bw * k / 4
            hh = h * (0.17 if k % 2 == 0 else 0.11)
            d.polygon([(px - w * 0.065, top), (px, top - hh), (px + w * 0.065, top)], fill=c)
            r = w * 0.03
            d.ellipse([px - r, top - hh - r * 1.6, px + r, top - hh + r * 0.4], fill=c)
    return img


def make_banner(fid: str, field_hex: str, charge_hex: str, w: int = 256, h: int = 512) -> Image.Image:
    field = np.array(hex_rgb(field_hex), np.float32)
    charge = hex_rgb(charge_hex)
    if fid == "crownlands":
        field = np.array((58, 32, 48), np.float32)
        charge = hex_rgb("#C8A44D")
    rgb = np.ones((h, w, 3), np.float32) * field
    ch = charge_layer(fid, w, h, charge).filter(ImageFilter.GaussianBlur(0.6))
    ca = np.asarray(ch, np.float32) / 255.0
    rgb = rgb * (1 - ca[..., 3:4]) + ca[..., :3] * 255.0 * ca[..., 3:4]
    # Gold-thread border band
    border = int(w * 0.045)
    trim = np.array((196, 156, 74), np.float32)
    mask = np.zeros((h, w), np.float32)
    mask[:, :border] = 1
    mask[:, -border:] = 1
    mask[:border, :] = 1
    rgb = rgb * (1 - mask[..., None] * 0.85) + trim * mask[..., None] * 0.85
    # Painterly shading: vertical folds, mottled dye, weave, darker hem
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    folds = 1.0 + 0.10 * np.sin(x / w * math.tau * 2.3 + 0.6) + 0.05 * np.sin(x / w * math.tau * 5.1)
    mottle = 0.82 + 0.30 * fbm(w, h, 5, 3, seed=hash(fid) % 1000)
    hem = 1.0 - 0.35 * np.clip((y / h - 0.80) / 0.2, 0, 1) ** 1.5
    rgb *= (folds * mottle * weave(w, h) * hem)[..., None]
    # Swallow-tail alpha + frayed edges
    alpha = np.ones((h, w), np.float32)
    notch_depth = h * 0.16
    tail = (h - y) < notch_depth * (1.0 - np.abs(x - w / 2) / (w / 2))
    alpha[tail] = 0.0
    fray = fbm(w, h, 4, 16, seed=7)
    edge = np.minimum.reduce([x, w - 1 - x, y]) / 6.0
    alpha *= np.clip(edge + (fray - 0.5) * 1.2, 0, 1)
    # Ink outline darkening near the cut edge
    a_img = Image.fromarray((alpha * 255).astype(np.uint8)).filter(ImageFilter.MinFilter(5))
    inner = np.asarray(a_img, np.float32) / 255.0
    rgb *= (0.55 + 0.45 * inner)[..., None]
    out = np.dstack([np.clip(rgb, 0, 255), alpha * 255]).astype(np.uint8)
    return Image.fromarray(out, "RGBA")


# ---------------------------------------------------------------- particles

def radial(w: int, h: int, cx: float, cy: float, rx: float, ry: float) -> np.ndarray:
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    return np.sqrt(((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2)


def make_flame(s: int = 128) -> Image.Image:
    y, x = np.mgrid[0:s, 0:s].astype(np.float32) / s
    # teardrop: wide at the bottom, licking tip at the top
    width = 0.44 * np.clip(y, 0, 1) ** 0.85 * (1.0 - 0.2 * y)
    dx = np.abs(x - 0.5 - 0.04 * np.sin(y * 9.0)) / np.maximum(width, 1e-3)
    body = np.clip(1.0 - dx, 0, 1) * np.clip((y - 0.06) / 0.25, 0, 1) * np.clip((1.0 - y) / 0.18, 0, 1)
    n = fbm(s, s, 4, 4, seed=3)
    a = np.clip(body * (0.75 + 0.5 * n), 0, 1) ** 0.9
    core = np.clip(body * 1.6 - 0.6, 0, 1)
    r = 255 * np.ones_like(a)
    g = 120 + 120 * core
    b = 40 + 150 * core ** 2
    return Image.fromarray(np.dstack([r, g, b, a * 255]).astype(np.uint8), "RGBA")


def make_smoke(s: int = 128) -> Image.Image:
    d = radial(s, s, s / 2, s / 2, s * 0.46, s * 0.46)
    n = fbm(s, s, 5, 3, seed=11)
    a = np.clip(1.0 - d, 0, 1) ** 1.6 * np.clip(0.35 + n * 1.1, 0, 1)
    v = 200 + 40 * n
    return Image.fromarray(np.dstack([v, v, v, a * 255]).astype(np.uint8), "RGBA")


def make_spark(s: int = 32) -> Image.Image:
    d = radial(s, s, s / 2, s / 2, s * 0.5, s * 0.5)
    a = np.clip(1.0 - d, 0, 1) ** 3
    return Image.fromarray(np.dstack([np.full_like(a, 255), np.full_like(a, 230), np.full_like(a, 190), a * 255]).astype(np.uint8), "RGBA")


# ---------------------------------------------------------------- set dressing

def make_velvet(s: int = 256) -> Image.Image:
    n = fbm(s, s, 5, 4, seed=21)
    base = np.array((120, 18, 26), np.float32)
    rgb = base * (0.65 + 0.55 * n)[..., None] * weave(s, s)[..., None]
    return Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8), "RGB")


def make_linen(s: int = 256) -> Image.Image:
    n = fbm(s, s, 5, 6, seed=31)
    base = np.array((214, 202, 178), np.float32)
    rgb = base * (0.86 + 0.20 * n)[..., None] * weave(s, s)[..., None]
    return Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8), "RGB")


def make_floor(s: int = 512) -> Image.Image:
    """Worn flagstones: offset rows of slabs, dark grout, wear and grime."""
    rgb = np.zeros((s, s, 3), np.float32)
    n = fbm(s, s, 6, 4, seed=41)
    grime = fbm(s, s, 4, 2, seed=43)
    rows = 4
    rh = s // rows
    grout = np.zeros((s, s), np.float32)
    rng = np.random.default_rng(5)
    for r in range(rows):
        y0, y1 = r * rh, (r + 1) * rh
        off = rng.integers(0, s // 3)
        xs = [0]
        while xs[-1] < s + s // 3:
            xs.append(xs[-1] + int(rng.integers(s // 5, s // 3)))
        for i in range(len(xs) - 1):
            a, b = xs[i] - off, xs[i + 1] - off
            tone = 0.78 + rng.random() * 0.3
            xa, xb = max(0, a), min(s, b)
            if xb <= xa:
                continue
            rgb[y0:y1, xa:xb] = np.array((122, 114, 102)) * tone
            grout[y0:y1, max(0, xa - 2):min(s, xa + 2)] = 1
        grout[max(0, y0 - 2):y0 + 2, :] = 1
    rgb *= (0.75 + 0.45 * n)[..., None]
    rgb *= (1.0 - 0.35 * grime)[..., None]
    g = np.asarray(Image.fromarray((grout * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.4)), np.float32) / 255
    rgb *= (1.0 - 0.7 * g)[..., None]
    return Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8), "RGB")


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(ROOT, "data", "factions.json"), encoding="utf-8") as f:
        factions = json.load(f)
    factions = factions.get("factions", factions)
    for fid in ["aurelia", "greystone", "valgard", "frostmarch", "ashland", "solari", "crownlands"]:
        fd = factions[fid]
        make_banner(fid, fd["primary_color"], fd["secondary_color"]).save(os.path.join(OUT, "banner_%s.png" % fid))
    make_flame().save(os.path.join(OUT, "flame.png"))
    make_smoke().save(os.path.join(OUT, "smoke.png"))
    make_spark().save(os.path.join(OUT, "spark.png"))
    make_velvet().save(os.path.join(OUT, "velvet.png"))
    make_linen().save(os.path.join(OUT, "linen.png"))
    make_floor().save(os.path.join(OUT, "floor.png"))
    print("wrote", sorted(os.listdir(OUT)))


if __name__ == "__main__":
    main()

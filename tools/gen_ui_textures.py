"""Procedurally generate the painterly UI surface textures (no AI images involved).

Outputs (all seamless 512x512, see assets/ui/):
  ui_grain.png      greyscale multiplier (~0.7..1.0): mottled brush-painted wood/leather surface.
                    Tinted at draw time by the panel colour, so one texture serves every dark panel.
  ui_parchment.png  aged parchment colour texture for light "document" panels (tutorial / tooltips).

Ground marker brushes (white RGBA, tinted at draw time; used by GroundMarkerKit):
  marker_stroke.png   256x32, tileable along U: dry-brush band (selection rings, solid routes).
  marker_chevron.png  64x64, tileable along U: one brushed chevron pointing +U (route dashes).
  marker_blob.png     64x64 rough paint dab (formation slot preview).
  marker_arrow.png    128x128 brushed arrowhead pointing +U (facing arrow).

Usage: python tools/gen_ui_textures.py
"""
import os
import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "ui")
N = 512
rng = np.random.default_rng(1207)


def periodic_noise(fx, fy, power=2.0):
    """Seamless noise via spectral filtering; fx/fy = characteristic frequency per axis."""
    w = rng.standard_normal((N, N))
    F = np.fft.fft2(w)
    ky = np.fft.fftfreq(N)[:, None] * N
    kx = np.fft.fftfreq(N)[None, :] * N
    r = np.sqrt((kx / fx) ** 2 + (ky / fy) ** 2) + 1e-6
    F *= 1.0 / (1.0 + r ** power)
    n = np.real(np.fft.ifft2(F))
    n -= n.mean()
    return n / (n.std() + 1e-9)


def grain():
    mottle = periodic_noise(3, 3, 2.5)           # large painterly blotches
    strokes = periodic_noise(3, 40, 2.0)         # horizontal brush strokes
    mid = periodic_noise(14, 14, 2.0)
    fine = rng.standard_normal((N, N))
    v = 0.84 + 0.075 * mottle + 0.055 * strokes + 0.03 * mid + 0.02 * fine
    return np.clip(v, 0.55, 1.0)


def parchment():
    mottle = periodic_noise(4, 4, 2.5)
    stains = np.clip(periodic_noise(6, 6, 3.0) - 1.2, 0, None)
    fibres = periodic_noise(8, 60, 2.0)
    fine = rng.standard_normal((N, N))
    base = np.array([0.80, 0.72, 0.56])
    lum = 1.0 + 0.045 * mottle - 0.10 * stains + 0.015 * fibres + 0.012 * fine
    img = base[None, None, :] * lum[..., None]
    img[..., 1] -= 0.03 * stains
    img[..., 2] -= 0.06 * stains  # stains read slightly brown
    return np.clip(img, 0, 1)


def save_l(a, name):
    Image.fromarray((a * 255).round().astype(np.uint8), "L").save(os.path.join(OUT, name))


def save_rgb(a, name):
    Image.fromarray((a * 255).round().astype(np.uint8), "RGB").save(os.path.join(OUT, name))


def periodic_1d(n, freq, power=2.0):
    w = rng.standard_normal(n)
    F = np.fft.fft(w)
    k = np.abs(np.fft.fftfreq(n) * n) / freq + 1e-6
    F *= 1.0 / (1.0 + k ** power)
    v = np.real(np.fft.ifft(F))
    return (v - v.mean()) / (v.std() + 1e-9)


def bristles(h, w, freq_v=10):
    """Streaks running along U (x) that vary across V (y): the dry-brush texture."""
    across = np.stack([periodic_1d(w, 3) for _ in range(h)])  # slow change along u per row
    rows = periodic_1d(h * 4, freq_v)[::4][:, None]
    return 0.5 * across * 0.35 + rows


def stroke_band(w=256, h=32):
    y = (np.arange(h) + 0.5) / h * 2 - 1           # -1..1 across band
    edge_wobble = 0.10 * periodic_1d(w, 2.5)[None, :]  # rough, varying width along u
    half = 0.62 + edge_wobble
    d = np.abs(y)[:, None] / half
    a = np.clip((1.0 - d) * 3.0, 0, 1)
    b = bristles(h, w)
    a *= np.clip(0.80 + 0.22 * b, 0.35, 1.0)
    lum = np.clip(0.85 + 0.15 * b, 0.6, 1.0) * (1.0 - 0.25 * d.clip(0, 1) ** 2)
    return np.dstack([lum, lum, lum, a])


def sd_segment(px, py, ax, ay, bx, by):
    pax, pay, bax, bay = px - ax, py - ay, bx - ax, by - ay
    t = np.clip((pax * bax + pay * bay) / (bax * bax + bay * bay), 0, 1)
    return np.hypot(pax - bax * t, pay - bay * t), t


def chevron(n=64):
    yy, xx = np.mgrid[0:n, 0:n] / (n - 1.0)
    d1, t1 = sd_segment(xx, yy, 0.30, 0.18, 0.64, 0.50)
    d2, t2 = sd_segment(xx, yy, 0.30, 0.82, 0.64, 0.50)
    # Brush pressure: thick at the tip, tapering at the tails.
    w1 = 0.035 + 0.05 * t1
    w2 = 0.035 + 0.05 * t2
    a = np.maximum(np.clip((w1 - d1) / 0.02, 0, 1), np.clip((w2 - d2) / 0.02, 0, 1))
    b = rng.standard_normal((n, n)) * 0.08
    a = np.clip(a * (0.9 + b), 0, 1)
    lum = np.full_like(a, 0.95)
    return np.dstack([lum, lum, lum, a])


def blob(n=64):
    yy, xx = np.mgrid[0:n, 0:n] / (n - 1.0) * 2 - 1
    ang = np.arctan2(yy, xx)
    r = np.hypot(xx, yy)
    wob = 0.08 * np.sin(3 * ang + 0.7) + 0.05 * np.sin(5 * ang + 2.1) + 0.03 * np.sin(9 * ang)
    a = np.clip((0.72 + wob - r) / 0.10, 0, 1)
    a *= np.clip(0.85 + 0.15 * rng.standard_normal((n, n)) * 0.5, 0.5, 1)
    lum = np.clip(1.0 - 0.3 * r ** 2, 0.6, 1)
    return np.dstack([lum, lum, lum, a])


def arrow(n=128):
    yy, xx = np.mgrid[0:n, 0:n] / (n - 1.0)
    a = np.zeros((n, n))
    for (ax, ay, bx, by, w0, w1) in [(0.22, 0.12, 0.80, 0.50, 0.03, 0.075), (0.22, 0.88, 0.80, 0.50, 0.03, 0.075), (0.10, 0.50, 0.70, 0.50, 0.02, 0.05)]:
        d, t = sd_segment(xx, yy, ax, ay, bx, by)
        a = np.maximum(a, np.clip(((w0 + (w1 - w0) * t) - d) / 0.015, 0, 1))
    a = np.clip(a * (0.9 + rng.standard_normal((n, n)) * 0.07), 0, 1)
    lum = np.full_like(a, 0.95)
    return np.dstack([lum, lum, lum, a])


def save_rgba(a, name):
    Image.fromarray((np.clip(a, 0, 1) * 255).round().astype(np.uint8), "RGBA").save(os.path.join(OUT, name))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    save_l(grain(), "ui_grain.png")
    save_rgb(parchment(), "ui_parchment.png")
    save_rgba(stroke_band(), "marker_stroke.png")
    save_rgba(chevron(), "marker_chevron.png")
    save_rgba(blob(), "marker_blob.png")
    save_rgba(arrow(), "marker_arrow.png")
    print("wrote", OUT)

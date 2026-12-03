"""
Calardia Painterly UI Texture Processor (tools/process_ui_textures.py)

Processes raw hand-painted UI artwork from art_raw/ui/ into clean, halo-free,
9-slice-ready RGBA/RGB textures in assets/ui/ plus an art_review/ui_qa_sheet.png
contact sheet on checkerboard/dark backdrops for visual QA inspection.

Usage:
    python tools/process_ui_textures.py
"""
from __future__ import annotations

import collections
import pathlib
from typing import Tuple

import numpy as np
from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parent.parent
RAW_DIR = ROOT / "art_raw" / "ui"
OUT_DIR = ROOT / "assets" / "ui"
REVIEW_DIR = ROOT / "art_review"


def _is_white_bg(rgb: np.ndarray, lum_thresh: float = 236.0, sat_thresh: float = 18.0) -> np.ndarray:
    r = rgb[..., 0].astype(np.float32)
    g = rgb[..., 1].astype(np.float32)
    b = rgb[..., 2].astype(np.float32)
    lum = 0.299 * r + 0.587 * g + 0.114 * b
    sat = np.maximum(np.maximum(r, g), b) - np.minimum(np.minimum(r, g), b)
    return (lum >= lum_thresh) & (sat <= sat_thresh)


def _flood_mask(candidate: np.ndarray, seeds: list[Tuple[int, int]]) -> np.ndarray:
    h, w = candidate.shape
    visited = np.zeros((h, w), dtype=bool)
    q: collections.deque[Tuple[int, int]] = collections.deque()
    for y, x in seeds:
        if 0 <= y < h and 0 <= x < w and candidate[y, x] and not visited[y, x]:
            visited[y, x] = True
            q.append((y, x))
    while q:
        cy, cx = q.popleft()
        for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
            if 0 <= ny < h and 0 <= nx < w and candidate[ny, nx] and not visited[ny, nx]:
                visited[ny, nx] = True
                q.append((ny, nx))
    return visited


def _dehalo_rgba(rgb: np.ndarray, bg_mask: np.ndarray, soft_lum_low: float = 190.0) -> np.ndarray:
    """Builds clean RGBA with soft anti-aliased edge alpha and white-fringe decontamination."""
    h, w, _ = rgb.shape
    r = rgb[..., 0].astype(np.float32)
    g = rgb[..., 1].astype(np.float32)
    b = rgb[..., 2].astype(np.float32)
    lum = 0.299 * r + 0.587 * g + 0.114 * b
    sat = np.maximum(np.maximum(r, g), b) - np.minimum(np.minimum(r, g), b)

    alpha = np.where(bg_mask, 0.0, 1.0).astype(np.float32)

    # Identify 2px fringe ring directly adjacent to bg_mask
    pad = np.pad(bg_mask, 1, mode="constant", constant_values=True)
    near1 = (
        pad[:-2, 1:-1] | pad[2:, 1:-1] | pad[1:-1, :-2] | pad[1:-1, 2:]
        | pad[:-2, :-2] | pad[:-2, 2:] | pad[2:, :-2] | pad[2:, 2:]
    ) & (~bg_mask)
    pad2 = np.pad(bg_mask | near1, 1, mode="constant", constant_values=True)
    near2 = (
        pad2[:-2, 1:-1] | pad2[2:, 1:-1] | pad2[1:-1, :-2] | pad2[1:-1, 2:]
    ) & (~bg_mask) & (~near1)

    # Anti-halo on bright low-saturation fringe pixels
    fringe1 = near1 & (lum > soft_lum_low) & (sat < 30.0)
    a1 = np.clip((245.0 - lum) / max(1.0, 245.0 - soft_lum_low), 0.0, 1.0)
    alpha = np.where(fringe1, a1 * 0.85, alpha)

    fringe2 = near2 & (lum > 215.0) & (sat < 22.0)
    a2 = np.clip((248.0 - lum) / 33.0, 0.25, 1.0)
    alpha = np.where(fringe2, a2, alpha)

    # Unblend white matte color from partially transparent fringe pixels: C_fg = (C - (1-a)*255) / a
    out_rgb = rgb.astype(np.float32).copy()
    semi = (alpha > 0.02) & (alpha < 0.995)
    for ch in range(3):
        c = out_rgb[..., ch]
        unblended = np.clip((c - (1.0 - alpha) * 255.0) / np.maximum(alpha, 0.05), 0.0, 255.0)
        out_rgb[..., ch] = np.where(semi, unblended, c)
    # Zero RGB on fully transparent pixels to prevent mipmap/linear white bleed
    zero_a = alpha <= 0.02
    for ch in range(3):
        out_rgb[..., ch] = np.where(zero_a, 0.0, out_rgb[..., ch])
    alpha = np.where(zero_a, 0.0, alpha)

    rgba = np.zeros((h, w, 4), dtype=np.uint8)
    rgba[..., :3] = np.clip(out_rgb, 0, 255).astype(np.uint8)
    rgba[..., 3] = np.clip(alpha * 255.0, 0, 255).astype(np.uint8)
    return rgba


def _crop_to_alpha(img: Image.Image, alpha_thresh: int = 16, pad: int = 0) -> Image.Image:
    arr = np.array(img)
    mask = arr[..., 3] > alpha_thresh
    ys, xs = np.where(mask)
    if len(xs) == 0:
        return img
    y0 = max(0, int(ys.min()) - pad)
    y1 = min(arr.shape[0], int(ys.max()) + 1 + pad)
    x0 = max(0, int(xs.min()) - pad)
    x1 = min(arr.shape[1], int(xs.max()) + 1 + pad)
    return img.crop((x0, y0, x1, y1))


def _border_seeds(h: int, w: int) -> list[Tuple[int, int]]:
    seeds: list[Tuple[int, int]] = []
    for x in range(w):
        seeds.append((0, x))
        seeds.append((h - 1, x))
    for y in range(h):
        seeds.append((y, 0))
        seeds.append((y, w - 1))
    return seeds


def process_hollow_frame(src: pathlib.Path, dst: pathlib.Path, target_size: int) -> dict:
    """Cuts out both exterior white AND hollow center white for symmetric 9-slice frames."""
    im = Image.open(src).convert("RGB")
    rgb = np.array(im)
    h, w, _ = rgb.shape
    cand = _is_white_bg(rgb, lum_thresh=232.0, sat_thresh=20.0)
    seeds = _border_seeds(h, w)
    # Add center grid seeds to flood the hollow interior cleanly
    cy, cx = h // 2, w // 2
    for dy in (-20, 0, 20):
        for dx in (-20, 0, 20):
            seeds.append((cy + dy, cx + dx))
    bg = _flood_mask(cand, seeds)
    rgba = _dehalo_rgba(rgb, bg, soft_lum_low=185.0)
    cropped = _crop_to_alpha(Image.fromarray(rgba, "RGBA"), alpha_thresh=20, pad=0)
    resized = cropped.resize((target_size, target_size), Image.Resampling.LANCZOS)
    # Clean faint linear-filter halo on zero-alpha edges
    r_arr = np.array(resized)
    r_arr[r_arr[..., 3] < 8] = 0
    out_im = Image.fromarray(r_arr, "RGBA")
    out_im.save(dst)

    # Measure border bar thickness at mid-edge for 9-slice verification
    mid = target_size // 2
    alpha_mid_row = r_arr[mid, :, 3]
    left_bar = int(np.argmax(alpha_mid_row < 16))
    return {"file": dst.name, "size": out_im.size, "bar_px": left_bar}


def process_parchment_frame(src: pathlib.Path, dst: pathlib.Path, target_size: int) -> dict:
    """Cuts out ONLY exterior white margin while preserving the warm cream parchment interior."""
    im = Image.open(src).convert("RGB")
    rgb = np.array(im)
    h, w, _ = rgb.shape
    # Strict pure-white outer margin threshold so warm cream parchment is untouched
    cand = _is_white_bg(rgb, lum_thresh=244.0, sat_thresh=10.0)
    bg = _flood_mask(cand, _border_seeds(h, w))
    rgba = _dehalo_rgba(rgb, bg, soft_lum_low=225.0)
    cropped = _crop_to_alpha(Image.fromarray(rgba, "RGBA"), alpha_thresh=20, pad=0)
    resized = cropped.resize((target_size, target_size), Image.Resampling.LANCZOS)
    r_arr = np.array(resized)
    r_arr[r_arr[..., 3] < 8] = 0
    out_im = Image.fromarray(r_arr, "RGBA")
    out_im.save(dst)
    return {"file": dst.name, "size": out_im.size}


def process_button_plaque(src: pathlib.Path, dst: pathlib.Path, target_w: int, target_h: int) -> dict:
    """Cuts out exterior white around horizontal button plaque and resizes to crisp 9-slice dimensions."""
    im = Image.open(src).convert("RGB")
    rgb = np.array(im)
    h, w, _ = rgb.shape
    cand = _is_white_bg(rgb, lum_thresh=234.0, sat_thresh=18.0)
    bg = _flood_mask(cand, _border_seeds(h, w))
    rgba = _dehalo_rgba(rgb, bg, soft_lum_low=188.0)
    cropped = _crop_to_alpha(Image.fromarray(rgba, "RGBA"), alpha_thresh=20, pad=0)
    resized = cropped.resize((target_w, target_h), Image.Resampling.LANCZOS)
    r_arr = np.array(resized)
    r_arr[r_arr[..., 3] < 8] = 0
    out_im = Image.fromarray(r_arr, "RGBA")
    out_im.save(dst)
    return {"file": dst.name, "size": out_im.size, "raw_crop": cropped.size}


def process_wood_surface(src: pathlib.Path, dst: pathlib.Path, target_size: int = 512) -> dict:
    """Normalizes hand-painted wood surface to ~0.78 mean luminance so bg_color tinting stays accurate."""
    im = Image.open(src).convert("RGB").resize((target_size, target_size), Image.Resampling.LANCZOS)
    arr = np.array(im).astype(np.float32) / 255.0
    lum = 0.299 * arr[..., 0] + 0.587 * arr[..., 1] + 0.114 * arr[..., 2]
    mean_lum = float(lum.mean())
    # Lift into a gentle painterly light-neutral range (~0.78 mean) preserving brushstroke texture & warm hue
    lifted = np.clip((arr - mean_lum) * 0.95 + 0.78, 0.42, 0.98)
    # Desaturate slightly so faction/accent bg_color tints stay faithful
    lifted_lum = 0.299 * lifted[..., 0:1] + 0.587 * lifted[..., 1:2] + 0.114 * lifted[..., 2:3]
    lifted = lifted_lum * 0.55 + lifted * 0.45
    out_im = Image.fromarray(np.clip(lifted * 255.0, 0, 255).astype(np.uint8), "RGB")
    out_im.save(dst)
    return {"file": dst.name, "size": out_im.size, "raw_mean_lum": round(mean_lum, 3), "out_mean_lum": round(float(lifted.mean()), 3)}


def process_isolated_ornament(
    src: pathlib.Path,
    dst: pathlib.Path,
    max_w: int,
    max_h: int,
    remove_enclosed_white: bool = True,
) -> dict:
    """Cuts out exterior white (and optionally enclosed pure-white holes) for emblems and dividers."""
    im = Image.open(src).convert("RGB")
    rgb = np.array(im)
    h, w, _ = rgb.shape
    cand = _is_white_bg(rgb, lum_thresh=232.0, sat_thresh=18.0)
    bg = _flood_mask(cand, _border_seeds(h, w))
    if remove_enclosed_white:
        # Remove pure-white trapped holes inside crossed swords / filigree curls (strict threshold to keep gold highlights)
        holes = _is_white_bg(rgb, lum_thresh=240.0, sat_thresh=12.0)
        bg = bg | holes
    rgba = _dehalo_rgba(rgb, bg, soft_lum_low=185.0)
    cropped = _crop_to_alpha(Image.fromarray(rgba, "RGBA"), alpha_thresh=20, pad=2)
    cw, ch = cropped.size
    scale = min(max_w / max(1, cw), max_h / max(1, ch))
    nw = max(1, int(round(cw * scale)))
    nh = max(1, int(round(ch * scale)))
    resized = cropped.resize((nw, nh), Image.Resampling.LANCZOS)
    r_arr = np.array(resized)
    r_arr[r_arr[..., 3] < 8] = 0
    out_im = Image.fromarray(r_arr, "RGBA")
    out_im.save(dst)
    return {"file": dst.name, "size": out_im.size}


def build_qa_sheet() -> pathlib.Path:
    """Renders all processed UI assets onto dark slate + checkerboard tiles for visual QA."""
    REVIEW_DIR.mkdir(parents=True, exist_ok=True)
    sheet = Image.new("RGB", (1120, 680), (26, 22, 19))
    draw = ImageDraw.Draw(sheet)

    def paste_checkered(im_path: pathlib.Path, box: Tuple[int, int, int, int], label: str) -> None:
        x0, y0, w, h = box
        # Draw subtle dark checkerboard so transparent cutout edges are unmistakable
        tile = 16
        for ty in range(y0, y0 + h, tile):
            for tx in range(x0, x0 + w, tile):
                c = (44, 40, 36) if ((tx // tile + ty // tile) % 2 == 0) else (32, 29, 26)
                draw.rectangle([tx, ty, min(x0 + w, tx + tile), min(y0 + h, ty + tile)], fill=c)
        im = Image.open(im_path).convert("RGBA")
        scale = min((w - 16) / im.width, (h - 28) / im.height)
        nw, nh = max(1, int(im.width * scale)), max(1, int(im.height * scale))
        disp = im.resize((nw, nh), Image.Resampling.LANCZOS)
        px = x0 + (w - nw) // 2
        py = y0 + 22 + (h - 28 - nh) // 2
        sheet.paste(disp, (px, py), disp)
        draw.rectangle([x0, y0, x0 + w, y0 + h], outline=(110, 92, 62), width=1)
        draw.text((x0 + 8, y0 + 4), f"{label} ({im.width}x{im.height})", fill=(235, 220, 185))

    paste_checkered(OUT_DIR / "ui_frame_ornate.png", (20, 20, 250, 250), "ui_frame_ornate")
    paste_checkered(OUT_DIR / "ui_frame_wood.png", (290, 20, 250, 250), "ui_frame_wood")
    paste_checkered(OUT_DIR / "ui_frame_parchment.png", (560, 20, 250, 250), "ui_frame_parchment")
    paste_checkered(OUT_DIR / "ui_crown_emblem.png", (830, 20, 270, 250), "ui_crown_emblem")
    paste_checkered(OUT_DIR / "ui_wood_surface.png", (20, 290, 250, 250), "ui_wood_surface")
    paste_checkered(OUT_DIR / "ui_button_plaque.png", (290, 290, 520, 160), "ui_button_plaque")
    paste_checkered(OUT_DIR / "ui_divider_ornament.png", (290, 470, 520, 160), "ui_divider_ornament")

    out_path = REVIEW_DIR / "ui_qa_sheet.png"
    sheet.save(out_path)
    return out_path


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    results = []
    results.append(process_hollow_frame(RAW_DIR / "ui_frame_ornate.jpg", OUT_DIR / "ui_frame_ornate.png", 128))
    results.append(process_hollow_frame(RAW_DIR / "ui_frame_wood.jpg", OUT_DIR / "ui_frame_wood.png", 96))
    results.append(process_parchment_frame(RAW_DIR / "ui_frame_parchment.jpg", OUT_DIR / "ui_frame_parchment.png", 160))
    results.append(process_button_plaque(RAW_DIR / "ui_button_plaque.jpg", OUT_DIR / "ui_button_plaque.png", 256, 48))
    results.append(process_wood_surface(RAW_DIR / "ui_wood_surface.jpg", OUT_DIR / "ui_wood_surface.png", 512))
    results.append(process_isolated_ornament(RAW_DIR / "ui_crown_emblem.jpg", OUT_DIR / "ui_crown_emblem.png", 256, 256, True))
    results.append(process_isolated_ornament(RAW_DIR / "ui_divider_ornament.jpg", OUT_DIR / "ui_divider_ornament.png", 512, 64, True))
    qa_path = build_qa_sheet()
    for r in results:
        print(r)
    print(f"QA sheet written: {qa_path}")


if __name__ == "__main__":
    main()

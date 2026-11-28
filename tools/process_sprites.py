"""Calardia 2.5D Sprite Cleaning, Normalization & Lineup Inspection Tool.

Features:
1. Border-connected flood-fill background removal (preserves internal white armor/plume highlights).
2. Internal enclosed background hole detection (removes white background pockets between legs/arms/reins
   without eating bright highlights inside metal/cloth via brightness + low-saturation check).
3. Anti-halo white fringe decontamination on semi-transparent boundary pixels.
4. Tight crop + standardized canvas with exact Bottom-Center foot anchor.
5. Category-based height scaling so infantry, pikemen, archers, and cavalry keep consistent proportions.
6. Side-by-side Lineup Inspection Sheet generator on a medieval parchment/ground backdrop with ruler lines.
"""

from __future__ import annotations

import argparse
from collections import deque
from pathlib import Path
from typing import Dict, List, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFont

# Standardized canvas and visible-height ratios per category.
# Canvas bottom margin is fixed so every sprite's feet land on the exact same baseline.
CATEGORY_SPECS: Dict[str, Dict[str, float | int]] = {
    "infantry": {"canvas_w": 512, "canvas_h": 512, "target_h": 360, "bottom_margin": 28},
    "archer": {"canvas_w": 512, "canvas_h": 512, "target_h": 355, "bottom_margin": 28},
    "pikeman": {"canvas_w": 512, "canvas_h": 512, "target_h": 360, "bottom_margin": 28},
    "cavalry": {"canvas_w": 640, "canvas_h": 640, "target_h": 500, "bottom_margin": 28},
    "banner": {"canvas_w": 512, "canvas_h": 640, "target_h": 560, "bottom_margin": 24},
    "prop_tall": {"canvas_w": 512, "canvas_h": 512, "target_h": 465, "bottom_margin": 16},
    "prop_medium": {"canvas_w": 512, "canvas_h": 512, "target_h": 370, "bottom_margin": 18},
    "prop_low": {"canvas_w": 512, "canvas_h": 512, "target_h": 270, "bottom_margin": 16},
}


def _is_near_white(rgb: np.ndarray, luma_thresh: float = 240.0, chroma_thresh: float = 18.0) -> np.ndarray:
    """Return boolean mask of pixels that are nearly pure neutral white."""
    r = rgb[:, :, 0].astype(np.float32)
    g = rgb[:, :, 1].astype(np.float32)
    b = rgb[:, :, 2].astype(np.float32)
    min_c = np.minimum(np.minimum(r, g), b)
    max_c = np.maximum(np.maximum(r, g), b)
    luma = 0.299 * r + 0.587 * g + 0.114 * b
    return (luma >= luma_thresh) & ((max_c - min_c) <= chroma_thresh)


def _flood_fill_mask(candidate: np.ndarray, seeds: List[Tuple[int, int]]) -> np.ndarray:
    """4-connected BFS flood fill on a 2D boolean candidate array."""
    h, w = candidate.shape
    visited = np.zeros((h, w), dtype=bool)
    q: deque[Tuple[int, int]] = deque()
    for y, x in seeds:
        if 0 <= y < h and 0 <= x < w and candidate[y, x] and not visited[y, x]:
            visited[y, x] = True
            q.append((y, x))

    while q:
        cy, cx = q.popleft()
        if cy > 0 and candidate[cy - 1, cx] and not visited[cy - 1, cx]:
            visited[cy - 1, cx] = True
            q.append((cy - 1, cx))
        if cy + 1 < h and candidate[cy + 1, cx] and not visited[cy + 1, cx]:
            visited[cy + 1, cx] = True
            q.append((cy + 1, cx))
        if cx > 0 and candidate[cy, cx - 1] and not visited[cy, cx - 1]:
            visited[cy, cx - 1] = True
            q.append((cy, cx - 1))
        if cx + 1 < w and candidate[cy, cx + 1] and not visited[cy, cx + 1]:
            visited[cy, cx + 1] = True
            q.append((cy, cx + 1))
    return visited


def _remove_interior_white_pockets(
    rgb: np.ndarray, bg_mask: np.ndarray, min_pocket_pixels: int = 45
) -> np.ndarray:
    """Remove enclosed pure-white background pockets (between legs, under horse tail, bowstring).

    Uses a dark-ink boundary guard: real enclosed background pockets are framed by dark ink
    outlines (ring luma < 145), whereas painted metallic specular highlights on helmets, shield
    bosses, and spearheads are surrounded by bright grey steel (ring luma ~180-235) and are kept intact.
    """
    strict_white = _is_near_white(rgb, luma_thresh=240.0, chroma_thresh=14.0) & (~bg_mask)
    h, w = strict_white.shape
    luma_map = (
        0.299 * rgb[:, :, 0].astype(np.float32)
        + 0.587 * rgb[:, :, 1].astype(np.float32)
        + 0.114 * rgb[:, :, 2].astype(np.float32)
    )
    visited = np.zeros((h, w), dtype=bool)
    extra_bg = np.zeros((h, w), dtype=bool)

    ys, xs = np.nonzero(strict_white)
    for sy, sx in zip(ys.tolist(), xs.tolist()):
        if visited[sy, sx]:
            continue
        comp: List[Tuple[int, int]] = []
        q: deque[Tuple[int, int]] = deque([(sy, sx)])
        visited[sy, sx] = True
        while q:
            cy, cx = q.popleft()
            comp.append((cy, cx))
            for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
                if 0 <= ny < h and 0 <= nx < w and strict_white[ny, nx] and not visited[ny, nx]:
                    visited[ny, nx] = True
                    q.append((ny, nx))
        if len(comp) < min_pocket_pixels:
            continue

        # Inspect 2px bounding ring outside this white component to distinguish ink-framed pockets
        # from painted specular highlights inside steel armor.
        comp_set = set(comp)
        ring_lumas: List[float] = []
        for cy, cx in comp:
            for dy in (-2, -1, 0, 1, 2):
                for dx in (-2, -1, 0, 1, 2):
                    ny, nx = cy + dy, cx + dx
                    if 0 <= ny < h and 0 <= nx < w and (ny, nx) not in comp_set and not bg_mask[ny, nx]:
                        ring_lumas.append(float(luma_map[ny, nx]))
        if not ring_lumas:
            continue
        ring_arr = np.array(ring_lumas, dtype=np.float32)
        dark_fraction = float(np.mean(ring_arr < 150.0))
        if float(np.median(ring_arr)) < 145.0 or dark_fraction >= 0.50:
            for cy, cx in comp:
                extra_bg[cy, cx] = True

    return bg_mask | extra_bg


def _dilate_bool(mask: np.ndarray, iterations: int = 1) -> np.ndarray:
    out = mask.copy()
    for _ in range(iterations):
        p = np.pad(out, 1, mode="constant", constant_values=False)
        out = (
            p[1:-1, 1:-1]
            | p[:-2, 1:-1]
            | p[2:, 1:-1]
            | p[1:-1, :-2]
            | p[1:-1, 2:]
            | p[:-2, :-2]
            | p[:-2, 2:]
            | p[2:, :-2]
            | p[2:, 2:]
        )
    return out


def remove_white_background(img: Image.Image) -> Image.Image:
    """Clean white background with border flood-fill, pocket removal, and edge decontamination."""
    rgba = np.array(img.convert("RGBA"))
    rgb = rgba[:, :, :3]
    alpha = rgba[:, :, 3].astype(np.float32)
    h, w = alpha.shape

    # 1. Border flood-fill with tolerant near-white threshold.
    near_white = _is_near_white(rgb, luma_thresh=236.0, chroma_thresh=20.0)
    seeds: List[Tuple[int, int]] = []
    for x in range(w):
        seeds.append((0, x))
        seeds.append((h - 1, x))
    for y in range(h):
        seeds.append((y, 0))
        seeds.append((y, w - 1))

    bg_mask = _flood_fill_mask(near_white, seeds)

    # 2. Punch out enclosed pure-white background pockets (between legs, under horse tail, etc.).
    bg_mask = _remove_interior_white_pockets(rgb, bg_mask, min_pocket_pixels=45)

    # 3. Soft edge feather & white-fringe decontamination on the 2px rim adjacent to bg_mask.
    new_alpha = np.where(bg_mask, 0.0, alpha)
    rim_1 = _dilate_bool(bg_mask, 1) & (~bg_mask)
    rim_2 = _dilate_bool(bg_mask, 2) & (~bg_mask) & (~rim_1)

    rgb_f = rgb.astype(np.float32)
    luma = 0.299 * rgb_f[:, :, 0] + 0.587 * rgb_f[:, :, 1] + 0.114 * rgb_f[:, :, 2]

    # On 1px outer rim: pixels blended with white get reduced alpha and color un-premultiplied from white.
    fringe = rim_1 & (luma > 160.0)
    if np.any(fringe):
        # Estimate foreground coverage assuming white background blend.
        cov = np.clip((255.0 - luma[fringe]) / 120.0, 0.0, 1.0)
        new_alpha[fringe] = np.minimum(new_alpha[fringe], cov * 255.0)
        safe_cov = np.maximum(cov, 0.15)[:, None]
        # Un-blend against 255 white: fg = (observed - (1 - a)*255) / a
        unblended = (rgb_f[fringe] - (1.0 - cov[:, None]) * 255.0) / safe_cov
        rgb_f[fringe] = np.clip(unblended, 0.0, 255.0)

    # On 2px inner rim: gently suppress very bright neutral fringe pixels.
    soft_fringe = rim_2 & _is_near_white(rgb, luma_thresh=228.0, chroma_thresh=22.0)
    if np.any(soft_fringe):
        new_alpha[soft_fringe] *= 0.35

    # Clean tiny disconnected speckles (< 40 px) outside main foreground.
    fg = new_alpha > 20.0
    visited = np.zeros((h, w), dtype=bool)
    ys, xs = np.nonzero(fg)
    for sy, sx in zip(ys.tolist(), xs.tolist()):
        if visited[sy, sx]:
            continue
        comp: List[Tuple[int, int]] = []
        q: deque[Tuple[int, int]] = deque([(sy, sx)])
        visited[sy, sx] = True
        while q:
            cy, cx = q.popleft()
            comp.append((cy, cx))
            for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
                if 0 <= ny < h and 0 <= nx < w and fg[ny, nx] and not visited[ny, nx]:
                    visited[ny, nx] = True
                    q.append((ny, nx))
        if len(comp) < 40:
            for cy, cx in comp:
                new_alpha[cy, cx] = 0.0

    out = np.zeros_like(rgba)
    out[:, :, :3] = np.clip(rgb_f, 0, 255).astype(np.uint8)
    out[:, :, 3] = np.clip(new_alpha, 0, 255).astype(np.uint8)
    return Image.fromarray(out, mode="RGBA")


def normalize_sprite(img: Image.Image, category: str, target_h_override: int = 0) -> Image.Image:
    """Crop tightly and place on standardized canvas anchored at Bottom-Center."""
    if category not in CATEGORY_SPECS:
        raise ValueError(f"Unknown category '{category}'. Choose from: {list(CATEGORY_SPECS)}")

    spec = CATEGORY_SPECS[category]
    canvas_w = int(spec["canvas_w"])
    canvas_h = int(spec["canvas_h"])
    target_h = int(target_h_override) if target_h_override > 0 else int(spec["target_h"])
    bottom_margin = int(spec["bottom_margin"])

    alpha = np.array(img)[:, :, 3]
    ys, xs = np.nonzero(alpha > 16)
    if len(ys) == 0:
        raise RuntimeError("Processed image has no visible foreground pixels!")

    y0, y1 = int(ys.min()), int(ys.max()) + 1
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    cropped = img.crop((x0, y0, x1, y1))

    cw, ch = cropped.size
    max_w = canvas_w - 32
    scale = min(target_h / float(ch), max_w / float(cw))
    new_w = max(1, int(round(cw * scale)))
    new_h = max(1, int(round(ch * scale)))

    resized = cropped.resize((new_w, new_h), Image.Resampling.LANCZOS)

    # Compute horizontal center of mass near the bottom 20% (feet/hooves) for rock-solid grounding.
    res_alpha = np.array(resized)[:, :, 3]
    foot_band = res_alpha[max(0, int(new_h * 0.80)) :, :]
    _, foot_xs = np.nonzero(foot_band > 24)
    if len(foot_xs) > 0:
        foot_cx = float(foot_xs.mean())
    else:
        foot_cx = new_w / 2.0

    paste_x = int(round(canvas_w / 2.0 - foot_cx))
    paste_x = max(8, min(canvas_w - new_w - 8, paste_x))
    paste_y = canvas_h - bottom_margin - new_h

    canvas = Image.new("RGBA", (canvas_w, canvas_h), (0, 0, 0, 0))
    canvas.alpha_composite(resized, (paste_x, paste_y))
    return canvas


def build_lineup_sheet(sprite_paths: List[Path], output_path: Path) -> None:
    """Composite processed sprites side-by-side on a medieval ground backdrop with ruler lines."""
    if not sprite_paths:
        raise RuntimeError("No sprites found for lineup sheet.")

    sprites = [(p.stem, Image.open(p).convert("RGBA")) for p in sorted(sprite_paths)]
    padding = 36
    header_h = 64
    footer_h = 56
    max_h = max(im.height for _, im in sprites)
    total_w = padding + sum(im.width + padding for _, im in sprites)
    total_h = header_h + max_h + footer_h

    # Warm muted earthy parchment-slate backdrop (makes both dark outlines and white halos obvious!).
    sheet = Image.new("RGBA", (total_w, total_h), (78, 86, 74, 255))
    draw = ImageDraw.Draw(sheet)

    # Subtle battlefield horizon gradient band.
    ground_y = header_h + max_h - 28
    draw.rectangle([0, 0, total_w, ground_y - 120], fill=(116, 126, 130, 255))
    draw.rectangle([0, ground_y - 120, total_w, ground_y], fill=(92, 102, 86, 255))
    draw.rectangle([0, ground_y, total_w, total_h], fill=(64, 58, 48, 255))

    # Baseline and height reference grid lines every 100px above feet.
    draw.line([(0, ground_y), (total_w, ground_y)], fill=(220, 195, 130, 220), width=2)
    for h_px in (100, 200, 300, 360, 500):
        ry = ground_y - h_px
        if ry > header_h:
            draw.line([(0, ry), (total_w, ry)], fill=(255, 255, 255, 45), width=1)
            draw.text((8, ry - 14), f"{h_px}px", fill=(230, 230, 220, 180))

    draw.text((padding, 18), "CALARDIA ART QA LINEUP - Baseline & Scale Check", fill=(245, 235, 205, 255))

    cursor_x = padding
    for name, im in sprites:
        # Align every sprite's bottom baseline to ground_y.
        paste_y = (header_h + max_h) - im.height
        # Draw soft elliptical ground shadow under feet to preview in-game grounding.
        shadow_w = int(im.width * 0.42)
        shadow_h = 20
        cx = cursor_x + im.width // 2
        draw.ellipse(
            [cx - shadow_w // 2, ground_y - shadow_h // 2, cx + shadow_w // 2, ground_y + shadow_h // 2],
            fill=(25, 22, 18, 110),
        )
        sheet.alpha_composite(im, (cursor_x, paste_y))
        draw.text((cursor_x + 12, ground_y + 18), f"{name} ({im.width}x{im.height})", fill=(240, 230, 200, 255))
        cursor_x += im.width + padding

    output_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.convert("RGB").save(output_path)


def make_seamless_texture(img: Image.Image, size: int = 512, blend_frac: float = 0.14) -> Image.Image:
    """Resize and apply a subtle periodic edge cross-fade so a painterly texture tiles seamlessly."""
    base = img.convert("RGB").resize((size, size), Image.Resampling.LANCZOS)
    arr = np.array(base, dtype=np.float32)

    # Shift by half-tile, then smoothly blend borders back into center to eliminate edge seams.
    shifted = np.roll(np.roll(arr, size // 2, axis=0), size // 2, axis=1)
    b = max(8, int(round(size * blend_frac)))

    # 1D cosine mask: 1.0 in interior, smoothly tapering to 0.0 at edges
    w1d = np.ones(size, dtype=np.float32)
    ramp = 0.5 - 0.5 * np.cos(np.linspace(0.0, np.pi, b, dtype=np.float32))
    w1d[:b] = ramp
    w1d[-b:] = ramp[::-1]
    mask = np.minimum(w1d[:, None], w1d[None, :])[:, :, None]

    # Blend original (interior) with half-shifted (at edges) -> guaranteed periodic wrap
    out = arr * mask + shifted * (1.0 - mask)
    return Image.fromarray(np.clip(out, 0, 255).astype(np.uint8), mode="RGB")


def main() -> None:
    parser = argparse.ArgumentParser(description="Clean & normalize Calardia 2.5D sprites and textures.")
    parser.add_argument("--input", type=Path, help="Input raw PNG/JPG path")
    parser.add_argument("--output", type=Path, help="Output cleaned PNG path")
    parser.add_argument("--category", type=str, default="infantry", choices=list(CATEGORY_SPECS.keys()))
    parser.add_argument("--target-h", type=int, default=0, help="Optional visible height override in px (e.g. for tall-bow archers)")
    parser.add_argument("--make-seamless", action="store_true", help="Process input as a 512x512 seamless tileable texture")
    parser.add_argument("--lineup", type=Path, help="Directory of processed PNGs to assemble into a lineup")
    parser.add_argument("--lineup-out", type=Path, help="Output path for lineup PNG")
    args = parser.parse_args()

    if args.input and args.output:
        raw = Image.open(args.input)
        args.output.parent.mkdir(parents=True, exist_ok=True)
        if args.make_seamless:
            seamless = make_seamless_texture(raw, size=512)
            seamless.save(args.output)
            print(f"Processed seamless texture {args.input} -> {args.output} ({seamless.size})")
        else:
            cleaned = remove_white_background(raw)
            normalized = normalize_sprite(cleaned, args.category, args.target_h)
            normalized.save(args.output)
            print(f"Processed {args.input} -> {args.output} ({normalized.size}, category={args.category})")

    if args.lineup and args.lineup_out:
        pngs = list(args.lineup.glob("*.png"))
        build_lineup_sheet(pngs, args.lineup_out)
        print(f"Built lineup sheet with {len(pngs)} sprites -> {args.lineup_out}")


if __name__ == "__main__":
    main()

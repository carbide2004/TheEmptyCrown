#!/usr/bin/env python3
"""
Shared Godot Movie Maker -> MP4 export pipeline used by:
    tools/export_intro_2d_mp4.py   (2D prologue)
    tools/export_showcase_mp4.py   (automated gameplay showcase)

Godot records a frame-locked MJPEG/PCM AVI (--write-movie + --fixed-fps, so slow machines never drop
frames) using a temporary project-root override.cfg for the viewport size, then FFmpeg (PATH or
imageio-ffmpeg) transcodes it to broadcast-standard H.264 (tv range, bt709, yuv420p) + AAC.
"""
from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
import time
from pathlib import Path
from typing import Optional, Sequence

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_GODOT = Path(r"E:\InfraSoftware\Godot\Godot_v4.7.2-stable_win64_console.exe")


def resolve_ffmpeg() -> str:
    which_ff = shutil.which("ffmpeg")
    if which_ff:
        return which_ff
    try:
        import imageio_ffmpeg  # type: ignore

        return imageio_ffmpeg.get_ffmpeg_exe()
    except ImportError as exc:
        raise RuntimeError(
            "ffmpeg not found in PATH and imageio-ffmpeg is not installed. "
            "Install with: python -m pip install imageio-ffmpeg"
        ) from exc


def write_override_cfg(
    path: Path,
    width: int,
    height: int,
    mjpeg_quality: float,
    extra_sections: Optional[dict[str, dict[str, str]]] = None,
) -> None:
    content = (
        "[display]\n"
        f"window/size/viewport_width={width}\n"
        f"window/size/viewport_height={height}\n"
        "window/size/borderless=true\n"
        "\n"
        "[editor]\n"
        f"movie_writer/mjpeg_quality={mjpeg_quality:.2f}\n"
    )
    for section, values in (extra_sections or {}).items():
        content += f"\n[{section}]\n"
        for key, value in values.items():
            content += f"{key}={value}\n"
    path.write_text(content, encoding="utf-8")


def add_common_args(parser: argparse.ArgumentParser, default_out: Optional[Path]) -> None:
    parser.add_argument("--godot", type=Path, default=DEFAULT_GODOT, help="Path to Godot console binary")
    parser.add_argument("--out", type=Path, default=default_out, help="Output MP4 file path")
    parser.add_argument("--width", type=int, default=1920, help="Output width (default: 1920)")
    parser.add_argument("--height", type=int, default=1080, help="Output height (default: 1080)")
    parser.add_argument("--fps", type=int, default=60, help="Output framerate (default: 60)")
    parser.add_argument("--crf", type=int, default=17, help="x264 CRF quality (lower=better, default: %(default)s)")
    parser.add_argument("--preset", type=str, default="slow", help="x264 preset (default: slow)")
    parser.add_argument("--audio-bitrate", type=str, default="256k", help="AAC audio bitrate (default: 256k)")
    parser.add_argument("--mjpeg-quality", type=float, default=0.95, help="Godot intermediate MJPEG quality")
    parser.add_argument("--max-seconds", type=float, default=-1.0, help="Optional trim duration for smoke tests")
    parser.add_argument("--keep-avi", action="store_true", help="Keep intermediate Godot MJPEG AVI")


def run_export(
    args: argparse.Namespace,
    script_res_path: str,
    user_args: Sequence[str] = (),
    extra_override_sections: Optional[dict[str, dict[str, str]]] = None,
) -> int:
    """Record `script_res_path` with Movie Maker and encode to args.out. Returns a process exit code."""
    godot_bin: Path = args.godot
    if not godot_bin.exists():
        print(f"[ERROR] Godot binary not found: {godot_bin}", file=sys.stderr)
        return 1

    ffmpeg_bin = resolve_ffmpeg()
    out_mp4: Path = args.out if args.out.is_absolute() else (ROOT / args.out)
    out_mp4.parent.mkdir(parents=True, exist_ok=True)
    tmp_avi = out_mp4.with_name(f"_tmp_{out_mp4.stem}.avi")
    override_cfg = ROOT / "override.cfg"

    if override_cfg.exists():
        print(f"[ERROR] {override_cfg} already exists; refusing to overwrite.", file=sys.stderr)
        return 1
    if tmp_avi.exists():
        tmp_avi.unlink()

    all_user_args = list(user_args)
    if args.max_seconds > 0.0:
        all_user_args.append(f"--max-seconds={args.max_seconds:.2f}")

    t0 = time.monotonic()
    try:
        write_override_cfg(override_cfg, args.width, args.height, args.mjpeg_quality, extra_override_sections)
        godot_cmd = [
            str(godot_bin),
            "--path",
            str(ROOT),
            "--windowed",
            "--resolution",
            f"{args.width}x{args.height}",
            "--disable-vsync",
            "--write-movie",
            str(tmp_avi),
            "--fixed-fps",
            str(args.fps),
            "-s",
            script_res_path,
        ]
        if all_user_args:
            godot_cmd += ["--", *all_user_args]

        print(f"[1/2] Recording Godot Movie Maker ({args.width}x{args.height} @ {args.fps}fps)...")
        proc = subprocess.run(godot_cmd, cwd=str(ROOT))
        if proc.returncode != 0:
            print(f"[ERROR] Godot exited with code {proc.returncode}", file=sys.stderr)
            return proc.returncode
        if not tmp_avi.exists() or tmp_avi.stat().st_size == 0:
            print(f"[ERROR] Intermediate AVI missing or empty: {tmp_avi}", file=sys.stderr)
            return 1
    finally:
        if override_cfg.exists():
            override_cfg.unlink()

    t1 = time.monotonic()
    avi_mb = tmp_avi.stat().st_size / (1024 * 1024)
    print(f"[1/2] Recorded {tmp_avi.name} ({avi_mb:.1f} MB) in {t1 - t0:.1f}s")

    # Transcode MJPEG (full-range yuvj420p) + PCM AVI -> broadcast-standard H.264 (tv/bt709 yuv420p) + AAC MP4
    vf_chain = (
        f"scale={args.width}:{args.height}:flags=lanczos"
        ":in_range=full:out_range=limited:out_color_matrix=bt709,"
        "format=yuv420p"
    )
    ff_cmd = [
        ffmpeg_bin,
        "-y",
        "-i",
        str(tmp_avi),
        "-vf",
        vf_chain,
        "-c:v",
        "libx264",
        "-profile:v",
        "high",
        "-level",
        "4.2",
        "-preset",
        args.preset,
        "-crf",
        str(args.crf),
        "-color_range",
        "tv",
        "-color_primaries",
        "bt709",
        "-color_trc",
        "bt709",
        "-colorspace",
        "bt709",
        "-c:a",
        "aac",
        "-b:a",
        args.audio_bitrate,
        "-ar",
        "48000",
        "-ac",
        "2",
        "-movflags",
        "+faststart",
        str(out_mp4),
    ]
    print(f"[2/2] Encoding MP4 via FFmpeg (libx264 CRF {args.crf}, AAC {args.audio_bitrate})...")
    ff_proc = subprocess.run(ff_cmd, cwd=str(ROOT))
    if ff_proc.returncode != 0:
        print(f"[ERROR] FFmpeg exited with code {ff_proc.returncode}", file=sys.stderr)
        return ff_proc.returncode

    if not args.keep_avi and tmp_avi.exists():
        tmp_avi.unlink()

    t2 = time.monotonic()
    mp4_mb = out_mp4.stat().st_size / (1024 * 1024)
    print(f"[DONE] Exported {out_mp4} ({mp4_mb:.2f} MB) | encode={t2 - t1:.1f}s | total={t2 - t0:.1f}s")
    return 0

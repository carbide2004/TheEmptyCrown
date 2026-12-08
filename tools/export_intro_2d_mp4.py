#!/usr/bin/env python3
"""
Export the 2D animated prologue ("冬至颁历 / The Empty Crown") to a standalone
1080p H.264/AAC MP4 video using Godot 4's built-in Movie Maker + FFmpeg.

Usage:
    python tools/export_intro_2d_mp4.py
    python tools/export_intro_2d_mp4.py --fps 60 --crf 16 --out build/TheEmptyCrown_Prologue_2D.mp4
    python tools/export_intro_2d_mp4.py --max-seconds 3.0 --out build/_smoke.mp4
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from movie_export_common import ROOT, add_common_args, run_export  # noqa: E402

DEFAULT_OUT = ROOT / "build" / "TheEmptyCrown_Prologue_2D.mp4"


def main() -> int:
    parser = argparse.ArgumentParser(description="Render 2D prologue cutscene to MP4.")
    add_common_args(parser, DEFAULT_OUT)
    args = parser.parse_args()
    return run_export(args, "res://tools/render_intro_2d_movie.gd")


if __name__ == "__main__":
    raise SystemExit(main())

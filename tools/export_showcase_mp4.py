#!/usr/bin/env python3
"""
Export the automated gameplay showcase (data/showcase.json, driven by ShowcaseDirector) to a
1080p60 H.264/AAC MP4 using Godot 4 Movie Maker + FFmpeg. Every frame comes from the real game
(real BattleWorld simulation in BattleView cinematic mode); renders are frame-locked and deterministic.

Usage:
    python tools/export_showcase_mp4.py                      # playlist "full" -> build/TheEmptyCrown_Showcase.mp4
    python tools/export_showcase_mp4.py --playlist battle    # battle reel -> build/TheEmptyCrown_Showcase_Battle.mp4
    python tools/export_showcase_mp4.py --shot S11 --out build/_showcase_S11.mp4
    python tools/export_showcase_mp4.py --shot S11 --max-seconds 3 --out build/_showcase_smoke.mp4
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from movie_export_common import ROOT, add_common_args, run_export  # noqa: E402

DEFAULT_OUTS = {
    "full": ROOT / "build" / "TheEmptyCrown_Showcase.mp4",
    "battle": ROOT / "build" / "TheEmptyCrown_Showcase_Battle.mp4",
}

# Showcase renders must not touch the author's user:// data dir: disable godot.log rotation too.
SHOWCASE_OVERRIDES = {
    "debug": {
        "file_logging/enable_file_logging": "false",
        "file_logging/enable_file_logging.pc": "false",
    },
}


def main() -> int:
    parser = argparse.ArgumentParser(description="Render the automated gameplay showcase to MP4.")
    add_common_args(parser, None)
    # Showcase reels are long and grainy: CRF 20 keeps them a sane size (intro exporter keeps 17).
    parser.set_defaults(crf=20)
    parser.add_argument("--shot", type=str, default="", help="Render only this shot id (e.g. S11); overrides --playlist")
    parser.add_argument("--playlist", type=str, default="full", help="Named playlist in data/showcase.json (default: full)")
    args = parser.parse_args()
    if args.out is None:
        args.out = DEFAULT_OUTS.get(args.playlist, ROOT / "build" / f"TheEmptyCrown_Showcase_{args.playlist}.mp4")
    user_args = [f"--playlist={args.playlist}"]
    if args.shot:
        user_args.append(f"--shot={args.shot}")
    return run_export(args, "res://tools/render_showcase_movie.gd", user_args, SHOWCASE_OVERRIDES)


if __name__ == "__main__":
    raise SystemExit(main())

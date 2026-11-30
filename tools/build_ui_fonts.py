"""Build the bundled UI fonts from Noto Serif SC (SIL Open Font License 1.1).

Instances the variable font at fixed weights and subsets it to GB2312 + ASCII +
every character used in the project's scripts/data/scenes, so the shipped files stay small.

Usage: python tools/build_ui_fonts.py [path/to/NotoSerifSC-VF.ttf]
Re-run after adding text with rare characters (the check at the end lists anything missing).
"""
import os
import sys
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer
from fontTools import subset

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = sys.argv[1] if len(sys.argv) > 1 else r"C:/Windows/Fonts/NotoSerifSC-VF.ttf"
OUT_DIR = os.path.join(ROOT, "assets", "fonts")
WEIGHTS = {"NotoSerifSC-SemiBold.ttf": 600, "NotoSerifSC-Bold.ttf": 700}


def gb2312_chars():
    out = set()
    for hi in range(0xA1, 0xF8):
        for lo in range(0xA1, 0xFF):
            try:
                out.add(bytes([hi, lo]).decode("gb2312"))
            except UnicodeDecodeError:
                pass
    return out


def project_chars():
    out = set()
    for sub in ("scripts", "data", "scenes", "tests"):
        for dp, _dn, fns in os.walk(os.path.join(ROOT, sub)):
            for fn in fns:
                if fn.endswith((".gd", ".json", ".tscn", ".tres")):
                    with open(os.path.join(dp, fn), encoding="utf-8", errors="ignore") as f:
                        out.update(f.read())
    return out


def main():
    chars = gb2312_chars() | project_chars() | {chr(c) for c in range(0x20, 0x7F)}
    chars |= set("·—–…‘’“”「」『』【】《》〈〉、。，：；！？（）％＋－×÷→←↑↓▲▼◆◇●○■□★☆✓✔✗✕◀▶▸◂")
    os.makedirs(OUT_DIR, exist_ok=True)
    for name, wght in WEIGHTS.items():
        font = TTFont(SRC)
        static = instancer.instantiateVariableFont(font, {"wght": wght})
        opts = subset.Options()
        opts.layout_features = ["*"]
        opts.name_IDs = ["*"]
        opts.notdef_outline = True
        sub = subset.Subsetter(opts)
        sub.populate(text="".join(chars))
        sub.subset(static)
        path = os.path.join(OUT_DIR, name)
        static.save(path)
        cmap = static.getBestCmap()
        missing = sorted(c for c in project_chars() if ord(c) > 0x2E7F and ord(c) not in cmap)
        print("%s  %.1f MB  glyphs=%d  missing project chars (emoji are expected; they get stripped from UI text): %s" % (
            name, os.path.getsize(path) / 1e6, len(cmap), "".join(missing[:60]) or "none"))


if __name__ == "__main__":
    main()

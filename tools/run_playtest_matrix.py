#!/usr/bin/env python3
"""Playtest matrix: runs the headless playtest bot for personas x seeds (x difficulties) in parallel and
aggregates the per-run metrics into build/playtest/<batch>/report.md plus PNG charts.

Examples:
    python tools/run_playtest_matrix.py                                  # 3 personas x 4 seeds x 60 days
    python tools/run_playtest_matrix.py --seed-count 6 --days 90 --jobs 8
    python tools/run_playtest_matrix.py --personas mercenary --seeds 1,2 --days 20 --batch quick
    python tools/run_playtest_matrix.py --difficulties auto,1,5 --battle tactical   # slow, real battles
    python tools/run_playtest_matrix.py --batch <existing> --skip-run    # re-aggregate only

Each run gets its own isolated Godot user:// root (APPDATA/HOME redirected under the batch folder), exactly like
tools/run_tests.ps1; the report lists anything Godot wrote there so "the bot never saves" stays verifiable.
"""
from __future__ import annotations

import argparse
import concurrent.futures as cf
import datetime as dt
import json
import os
import statistics
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_GODOT = r"E:\InfraSoftware\Godot\Godot_v4.7.2-stable_win64_console.exe"
DEFAULT_PERSONAS = ["mercenary", "cautious", "warlord"]
SNAPSHOT_DAYS = [5, 10, 20, 30, 45, 60, 90, 120]
TIME_CATS = ["travel", "hunting", "evading", "resting", "idle", "searching"]
INCOME_CATS = ["battle_loot", "ransom", "trade", "quests", "contract", "fiefs", "other"]
EXPENSE_CATS = ["wages", "recruiting", "upgrades", "food", "rest", "companions", "gifts", "other"]
TIERS = ["t1", "t2", "t3", "t4", "t5"]
# Fixed categorical order (Okabe-Ito, colour-blind safe); colour follows the persona, never its rank.
PERSONA_COLORS = ["#0072B2", "#E69F00", "#009E73", "#CC79A7", "#56B4E9", "#D55E00"]
# One-hue sequential ramp (light -> dark) for troop tiers.
TIER_COLORS = ["#c6dbef", "#9ecae1", "#6baed6", "#3182bd", "#08519c"]
INK = "#222222"
INK_MUTED = "#666666"
GRID = "#e6e6e6"


# --------------------------------------------------------------------------------------------------
# Running
# --------------------------------------------------------------------------------------------------

def run_one(godot: str, job: dict, timeout: float) -> dict:
    out_dir: Path = job["out_dir"]
    out_dir.mkdir(parents=True, exist_ok=True)
    user_root: Path = job["user_root"]
    user_root.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    for k in ("APPDATA", "LOCALAPPDATA", "USERPROFILE", "HOME", "XDG_DATA_HOME", "XDG_CONFIG_HOME"):
        env[k] = str(user_root)
    cmd = [godot, "--headless", "--path", str(ROOT), "-s", "res://tools/playtest_bot.gd", "--",
           f"--persona={job['persona']}", f"--seed={job['seed']}", f"--days={job['days']}",
           f"--difficulty={job['difficulty']}", f"--battle={job['battle']}", f"--out={out_dir}"]
    if job.get("faction"):
        cmd.append(f"--faction={job['faction']}")
    t0 = time.time()
    try:
        proc = subprocess.run(cmd, cwd=str(ROOT), env=env, capture_output=True, timeout=timeout)
        code = proc.returncode
        log = proc.stdout.decode("utf-8", "replace") + proc.stderr.decode("utf-8", "replace")
    except subprocess.TimeoutExpired as e:
        code = -9
        log = "TIMEOUT after %.0fs\n" % timeout + ((e.stdout or b"").decode("utf-8", "replace"))
    wall = time.time() - t0
    (out_dir / "run.log").write_text(log, encoding="utf-8")
    summary_line = next((ln for ln in log.splitlines() if ln.startswith("[playtest] persona=")), "")
    return {"name": job["name"], "code": code, "wall": wall, "summary": summary_line}


def git_info() -> dict:
    """HEAD plus uncommitted gameplay changes, so a report says exactly which game it measured."""
    def git(*a):
        try:
            return subprocess.run(["git", *a], cwd=str(ROOT), capture_output=True, timeout=30).stdout.decode("utf-8", "replace").strip()
        except Exception:
            return ""
    dirty = [ln[3:] for ln in git("status", "--porcelain", "--", "scripts", "data").splitlines()
             if ln[3:] and "playtest" not in ln[3:]]
    return {"head": git("log", "-1", "--format=%h %s"), "dirty": dirty}


def user_files(user_root: Path) -> list[str]:
    if not user_root.exists():
        return []
    return sorted(str(p.relative_to(user_root)).replace("\\", "/") for p in user_root.rglob("*") if p.is_file())


# --------------------------------------------------------------------------------------------------
# Aggregation helpers
# --------------------------------------------------------------------------------------------------

def med(xs):
    xs = [x for x in xs if x is not None]
    return statistics.median(xs) if xs else None


def fmt(v, nd=0):
    if v is None:
        return "-"
    if isinstance(v, float):
        return f"{v:.{nd}f}"
    return str(v)


def mmm(xs, nd=0):
    """'median (min-max)' over the non-missing values."""
    xs = [x for x in xs if x is not None]
    if not xs:
        return "-"
    m = statistics.median(xs)
    if min(xs) == max(xs):
        return fmt(float(m), nd)
    return f"{fmt(float(m), nd)} ({fmt(float(min(xs)), nd)}-{fmt(float(max(xs)), nd)})"


def row_at(daily: list[dict], day: int):
    for r in daily:
        if int(r.get("day", 0)) == day and not r.get("partial_day"):
            return r
    return None


def longest_streak(flags: list[bool]) -> tuple[int, int]:
    """(length, start index) of the longest run of True."""
    best, best_start, cur, cur_start = 0, -1, 0, 0
    for i, f in enumerate(flags):
        if f:
            if cur == 0:
                cur_start = i
            cur += 1
            if cur > best:
                best, best_start = cur, cur_start
        else:
            cur = 0
    return best, best_start


def stall_analysis(daily: list[dict]) -> dict:
    """Stalls the player would feel: days without growth or action, and troop-collapse periods."""
    rows = [r for r in daily if not r.get("partial_day")]
    flags, low_troops, broke = [], [], []
    prev = None
    for r in rows:
        if prev is None:
            prev = r
            flags.append(False)
        else:
            grew = int(r["troops"]) > int(prev["troops"]) or int(r["renown"]) > int(prev["renown"]) \
                or int(r["battles"]) > int(prev["battles"]) or int(r["quests_done"]) > int(prev["quests_done"]) \
                or int(r["t3"]) + int(r["t4"]) + int(r["t5"]) > int(prev["t3"]) + int(prev["t4"]) + int(prev["t5"])
            flags.append(not grew)
            prev = r
        low_troops.append(int(r["day"]) > 3 and int(r["troops"]) < 10)
        broke.append(int(r["gold"]) < 100)
    n, s = longest_streak(flags)
    ln, ls = longest_streak(low_troops)
    bn, bs = longest_streak(broke)
    day_of = lambda i: int(rows[i]["day"]) if 0 <= i < len(rows) else None  # noqa: E731
    return {
        "no_progress_streak": n, "no_progress_from": day_of(s),
        "low_troop_days": sum(low_troops), "low_troop_streak": ln, "low_troop_from": day_of(ls),
        "zero_troop_days": sum(1 for r in rows if int(r["troops"]) == 0),
        "broke_days": sum(broke), "broke_streak": bn, "broke_from": day_of(bs),
    }


# --------------------------------------------------------------------------------------------------
# Charts
# --------------------------------------------------------------------------------------------------

def _style_axes(ax, title: str, ylabel: str):
    ax.set_title(title, loc="left", fontsize=11, color=INK, pad=8)
    ax.set_xlabel("in-game day", fontsize=9, color=INK_MUTED)
    ax.set_ylabel(ylabel, fontsize=9, color=INK_MUTED)
    ax.grid(True, color=GRID, linewidth=0.8)
    ax.set_axisbelow(True)
    for side in ("top", "right"):
        ax.spines[side].set_visible(False)
    for side in ("left", "bottom"):
        ax.spines[side].set_color("#bbbbbb")
    ax.tick_params(colors=INK_MUTED, labelsize=8)


def series_by_day(runs: list[dict], key: str, max_day: int):
    days = list(range(1, max_day + 1))
    meds, lows, highs = [], [], []
    for d in days:
        vals = []
        for r in runs:
            rr = row_at(r["daily"], d)
            if rr is not None and key in rr:
                vals.append(float(rr[key]))
        if vals:
            meds.append(statistics.median(vals))
            lows.append(min(vals))
            highs.append(max(vals))
        else:
            meds.append(float("nan"))
            lows.append(float("nan"))
            highs.append(float("nan"))
    return days, meds, lows, highs


def line_chart(plt, groups: dict, order: list[str], key: str, title: str, ylabel: str, path: Path, max_day: int,
               scale: float = 1.0, percent: bool = False):
    fig, ax = plt.subplots(figsize=(8.0, 4.4), dpi=130)
    _style_axes(ax, title, ylabel)
    for i, g in enumerate(order):
        color = PERSONA_COLORS[i % len(PERSONA_COLORS)]
        days, meds, lows, highs = series_by_day(groups[g], key, max_day)
        meds = [m * scale for m in meds]
        lows = [m * scale for m in lows]
        highs = [m * scale for m in highs]
        ax.fill_between(days, lows, highs, color=color, alpha=0.12, linewidth=0)
        ax.plot(days, meds, color=color, linewidth=2.0, label=f"{g} (median, band = min-max)")
        valid = [(d, m) for d, m in zip(days, meds) if m == m]
        if valid and len(order) <= 4:
            d_last, m_last = valid[-1]
            ax.annotate(g, (d_last, m_last), xytext=(4, 0), textcoords="offset points", fontsize=8,
                        color=INK, va="center")
    if percent:
        ax.yaxis.set_major_formatter(plt.FuncFormatter(lambda v, _p: f"{v:.0f}%"))
    ax.set_xlim(1, max_day + max(2, max_day // 8))
    ax.set_ylim(bottom=0)
    if len(order) >= 2:
        ax.legend(frameon=False, fontsize=8, loc="upper left")
    fig.tight_layout()
    fig.savefig(path)
    plt.close(fig)


def tier_chart(plt, groups: dict, order: list[str], path: Path, max_day: int):
    n = len(order)
    fig, axes = plt.subplots(1, n, figsize=(4.2 * n, 4.0), dpi=130, sharey=True, squeeze=False)
    for i, g in enumerate(order):
        ax = axes[0][i]
        _style_axes(ax, f"{g}: troops by tier (mean of seeds)", "troops" if i == 0 else "")
        days = list(range(1, max_day + 1))
        stacks = []
        for t in TIERS:
            vals = []
            for d in days:
                xs = [float(row_at(r["daily"], d)[t]) for r in groups[g] if row_at(r["daily"], d) is not None]
                vals.append(sum(xs) / len(xs) if xs else float("nan"))
            stacks.append(vals)
        ax.stackplot(days, stacks, colors=TIER_COLORS, labels=[t.upper() for t in TIERS],
                     edgecolor="white", linewidth=0.6)
        ax.set_xlim(1, max_day)
        ax.set_ylim(bottom=0)
        if i == 0:
            ax.legend(frameon=False, fontsize=8, loc="upper left", reverse=True)
    fig.tight_layout()
    fig.savefig(path)
    plt.close(fig)


def money_chart(plt, groups: dict, order: list[str], path: Path):
    """Mean income and expense per persona by category (two panels, shared category colours per panel)."""
    import numpy as np
    fig, axes = plt.subplots(1, 2, figsize=(10.5, 4.2), dpi=130, squeeze=False)
    for pi, (cats, key, title) in enumerate([(INCOME_CATS, "income_total", "Income by source (mean per run)"),
                                             (EXPENSE_CATS, "expense_total", "Spending by sink (mean per run)")]):
        ax = axes[0][pi]
        _style_axes(ax, title, "gold")
        ax.set_xlabel("")
        x = np.arange(len(cats))
        w = 0.8 / max(1, len(order))
        for i, g in enumerate(order):
            vals = [statistics.fmean([float(r["summary"][key].get(c, 0)) for r in groups[g]]) for c in cats]
            ax.bar(x + (i - (len(order) - 1) / 2) * w, vals, width=w * 0.92, color=PERSONA_COLORS[i % len(PERSONA_COLORS)],
                   label=g, edgecolor="white", linewidth=0.6)
        ax.set_xticks(x)
        ax.set_xticklabels(cats, rotation=30, ha="right", fontsize=8)
        ax.grid(axis="x", visible=False)
        if len(order) >= 2 and pi == 0:
            ax.legend(frameon=False, fontsize=8)
    fig.tight_layout()
    fig.savefig(path)
    plt.close(fig)


def time_chart(plt, groups: dict, order: list[str], path: Path):
    """Share of game time by activity per persona (100% horizontal bars)."""
    colors = {"travel": "#999999", "hunting": "#0072B2", "evading": "#CC79A7", "resting": "#56B4E9", "idle": "#D55E00",
              "searching": "#E69F00"}
    fig, ax = plt.subplots(figsize=(8.0, 0.7 * len(order) + 1.6), dpi=130)
    _style_axes(ax, "Where the game time goes (mean share of hours)", "")
    ax.set_xlabel("share of in-game hours", fontsize=9, color=INK_MUTED)
    for i, g in enumerate(order):
        left = 0.0
        for c in TIME_CATS:
            v = statistics.fmean([float(r["summary"]["time_share"].get(c, 0.0)) for r in groups[g]]) * 100.0
            ax.barh(i, v, left=left, color=colors[c], edgecolor="white", linewidth=1.5, label=c if i == 0 else None)
            if v >= 6.0:
                ax.text(left + v / 2, i, f"{v:.0f}%", ha="center", va="center", fontsize=8, color="white" if c != "travel" else INK)
            left += v
    ax.set_yticks(range(len(order)))
    ax.set_yticklabels(order, fontsize=9)
    ax.invert_yaxis()
    ax.set_xlim(0, 100)
    ax.grid(axis="y", visible=False)
    ax.legend(frameon=False, fontsize=8, ncol=5, loc="upper center", bbox_to_anchor=(0.5, -0.25))
    fig.tight_layout()
    fig.savefig(path)
    plt.close(fig)


def make_charts(groups: dict, order: list[str], out: Path, max_day: int) -> list[str]:
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except Exception as e:  # pragma: no cover - optional dependency
        print(f"[matrix] matplotlib unavailable, skipping charts: {e}", flush=True)
        return []
    out.mkdir(parents=True, exist_ok=True)
    files = []
    specs = [
        ("gold.png", "gold", "Gold in hand", "gold", 1.0, False),
        ("troops.png", "troops", "Party size (troops)", "troops", 1.0, False),
        ("renown.png", "renown", "Renown", "renown", 1.0, False),
        ("idle_share.png", "idle_share_cum", "Idle share (idle + aimless patrol, cumulative)", "share of hours", 100.0, True),
    ]
    for fname, key, title, ylabel, scale, pct in specs:
        line_chart(plt, groups, order, key, title, ylabel, out / fname, max_day, scale, pct)
        files.append(fname)
    tier_chart(plt, groups, order, out / "troops_by_tier.png", max_day)
    files.append("troops_by_tier.png")
    money_chart(plt, groups, order, out / "money.png")
    files.append("money.png")
    time_chart(plt, groups, order, out / "time_split.png")
    files.append("time_split.png")
    return files


# --------------------------------------------------------------------------------------------------
# Report
# --------------------------------------------------------------------------------------------------

def load_runs(runs_dir: Path) -> list[dict]:
    runs = []
    for d in sorted(runs_dir.iterdir()) if runs_dir.exists() else []:
        f = d / "run.json"
        if not f.is_file():
            continue
        try:
            data = json.loads(f.read_text(encoding="utf-8"))
        except Exception as e:
            print(f"[matrix] cannot parse {f}: {e}", flush=True)
            continue
        data["_dir"] = d
        runs.append(data)
    return runs


def group_key(r: dict, multi_diff: bool, multi_faction: bool) -> str:
    k = str(r["persona"])
    if multi_diff:
        k += f"@d{r['difficulty'] if int(r['difficulty']) > 0 else 'auto'}"
    if multi_faction:
        k += f"/{r['faction']}"
    return k


def write_report(batch_dir: Path, runs: list[dict], meta: dict, persona_order: list[str]) -> Path:
    multi_diff = len({r["difficulty"] for r in runs}) > 1
    multi_faction = len({r["faction"] for r in runs}) > 1
    groups: dict[str, list[dict]] = {}
    for r in runs:
        groups.setdefault(group_key(r, multi_diff, multi_faction), []).append(r)
    order = sorted(groups.keys(), key=lambda k: (persona_order.index(k.split("@")[0].split("/")[0])
                                                  if k.split("@")[0].split("/")[0] in persona_order else 99, k))
    max_day = max(int(r["days"]) for r in runs)
    charts = make_charts(groups, order, batch_dir / "charts", max_day)

    L: list[str] = []
    L.append(f"# Playtest matrix report: {batch_dir.name}")
    L.append("")
    L.append(f"Generated {dt.datetime.now().strftime('%Y-%m-%d %H:%M')} by `tools/run_playtest_matrix.py`. "
             f"{len(runs)} runs; groups: {', '.join(f'{g} x{len(groups[g])}' for g in order)}. "
             f"Days per run: {sorted({int(r['days']) for r in runs})}; battle mode: {sorted({r['battle_mode'] for r in runs})}; "
             f"difficulty: {sorted({r['difficulty'] for r in runs})} (0 = auto); faction: {sorted({r['faction'] for r in runs})}.")
    L.append("")
    gi = meta.get("git") or {}
    if gi:
        L.append(f"Game build: `{gi.get('head', '?')}`"
                 + (f"; uncommitted gameplay changes present in: {', '.join(gi['dirty'][:12])}"
                    if gi.get("dirty") else "; clean working tree for scripts/ and data/."))
        L.append("")
    L.append("Numbers are **median (min-max) across seeds** unless stated. Battles and settlement menus take no game time, "
             "so time shares cover moving/camping/resting only. 'Evading' = running from, or hiding at an inn from, a party too "
             "strong to fight. 'Idle' = camping with nothing useful to do; "
             "'searching' = aimless patrol hoping to spot a beatable target; idle share = idle + searching.")
    L.append("")

    # Runtime
    L.append("## Runtime")
    L.append("")
    rt = [float(r.get("runtime_sec", 0.0)) for r in runs]
    per_day = [float(r.get("runtime_sec", 0.0)) / max(1, int(r["days"])) for r in runs]
    L.append(f"- Bot runtime per run: {mmm(rt, 1)} s; per in-game day {mmm(per_day, 2)} s "
             f"(=> {statistics.median(per_day) * 60:.0f} s per 60-day run).")
    if meta.get("wall_sec"):
        L.append(f"- Batch wall clock: {meta['wall_sec']:.0f} s with {meta.get('jobs')} parallel jobs.")
    failed = [m for m in meta.get("results", []) if m.get("code") != 0]
    if failed:
        L.append(f"- **{len(failed)} run(s) exited non-zero:** " + ", ".join(f"{m['name']} (code {m['code']})" for m in failed))
    L.append("")

    # Milestones
    L.append("## Milestones (day first reached)")
    L.append("")
    keys: list[str] = []
    for r in runs:
        for m in r["summary"]["milestones"]:
            if m["key"] not in keys:
                keys.append(m["key"])
    ref_order = ["first_battle", "first_win", "first_loss", "first_retreat", "first_upgrade", "first_upgrade_t3",
                 "first_upgrade_t4", "first_upgrade_t5", "has_t2", "has_t3", "has_t4", "has_t5", "troops_20",
                 "troops_50", "troops_100", "renown_50", "renown_100", "renown_150", "hero_level_5", "hero_level_10",
                 "first_quest_taken", "first_quest_done", "first_bounty_done", "first_lord_talk", "mercenary_contract",
                 "vassal", "first_fief", "first_payroll_shortfall", "first_desertion", "first_hero_knockout",
                 "first_rout", "gold_1000", "gold_3000"]
    keys = ref_order + [k for k in keys if k not in ref_order]
    L.append("| milestone | " + " | ".join(order) + " |")
    L.append("|---|" + "---|" * len(order))
    for k in keys:
        cells = []
        for g in order:
            days = []
            for r in groups[g]:
                hit = next((m for m in r["summary"]["milestones"] if m["key"] == k), None)
                if hit is not None:
                    days.append(int(hit["day"]))
            n = len(groups[g])
            cells.append(f"{mmm(days)} [{len(days)}/{n}]" if days else f"never [0/{n}]")
        L.append(f"| {k} | " + " | ".join(cells) + " |")
    L.append("")
    L.append("`[k/n]` = runs that reached it. has_t2/has_t3 are day 1 because the starting retinue already holds T2/T3 troops.")
    L.append("")

    # Snapshots
    L.append("## Curves at fixed days")
    L.append("")
    snap_days = [d for d in SNAPSHOT_DAYS if d <= max_day]
    if max_day not in snap_days:
        snap_days.append(max_day)
    metrics = [("gold", "gold", 0), ("troops", "troops", 0), ("T1/T2/T3/T4/T5 (median)", None, 0), ("wounded", "wounded", 0),
               ("renown", "renown", 0), ("hero level", "hero_level", 0), ("morale", "morale", 0),
               ("weekly wage", "weekly_wage", 0), ("party limit", "party_limit", 0), ("idle share cum %", "idle_share_cum", 1),
               ("battles (cum)", "battles", 0), ("wins (cum)", "wins", 0), ("quests done (cum)", "quests_done", 0)]
    for g in order:
        L.append(f"### {g}")
        L.append("")
        L.append("| metric | " + " | ".join(f"day {d}" for d in snap_days) + " |")
        L.append("|---|" + "---|" * len(snap_days))
        for label, key, nd in metrics:
            cells = []
            for d in snap_days:
                rows = [row_at(r["daily"], d) for r in groups[g]]
                rows = [x for x in rows if x is not None]
                if not rows:
                    cells.append("-")
                elif key is None:
                    cells.append("/".join(fmt(float(med([int(x[t]) for x in rows]))) for t in TIERS))
                elif key == "idle_share_cum":
                    cells.append(mmm([float(x[key]) * 100.0 for x in rows], 1))
                else:
                    cells.append(mmm([float(x[key]) for x in rows], nd))
            L.append(f"| {label} | " + " | ".join(cells) + " |")
        statuses = []
        for d in snap_days:
            rows = [row_at(r["daily"], d) for r in groups[g]]
            cnt: dict[str, int] = {}
            for x in rows:
                if x is not None:
                    cnt[str(x["status"])] = cnt.get(str(x["status"]), 0) + 1
            statuses.append(", ".join(f"{k} {v}" for k, v in sorted(cnt.items())) or "-")
        L.append("| status | " + " | ".join(statuses) + " |")
        L.append("")

    # Time
    L.append("## Time split (share of in-game hours)")
    L.append("")
    L.append("| group | " + " | ".join(TIME_CATS) + " | idle share |")
    L.append("|---|" + "---|" * (len(TIME_CATS) + 1))
    for g in order:
        cells = [mmm([float(r["summary"]["time_share"].get(c, 0.0)) * 100.0 for r in groups[g]], 1) for c in TIME_CATS]
        cells.append(mmm([float(r["summary"]["idle_share"]) * 100.0 for r in groups[g]], 1))
        L.append(f"| {g} | " + " | ".join(cells) + " |")
    L.append("")

    # Money
    L.append("## Money: where it comes from and where it goes (total over the run)")
    L.append("")
    for title, cats, key in [("Income", INCOME_CATS, "income_total"), ("Spending", EXPENSE_CATS, "expense_total")]:
        L.append(f"**{title}** (median per run, share of the persona's {title.lower()} total in brackets)")
        L.append("")
        L.append("| group | " + " | ".join(cats) + " | total |")
        L.append("|---|" + "---|" * (len(cats) + 1))
        for g in order:
            tot = statistics.fmean([sum(float(v) for v in r["summary"][key].values()) for r in groups[g]]) or 1.0
            cells = []
            for c in cats:
                vals = [float(r["summary"][key].get(c, 0)) for r in groups[g]]
                share = statistics.fmean(vals) / tot * 100.0
                cells.append(f"{fmt(float(statistics.median(vals)))} ({share:.0f}%)")
            cells.append(mmm([sum(float(v) for v in r["summary"][key].values()) for r in groups[g]]))
            L.append(f"| {g} | " + " | ".join(cells) + " |")
        L.append("")
    recon = []
    for r in runs:
        s = r["summary"]
        expect = int(s["start_gold"]) + int(s["income_sum"]) - int(s["expense_sum"])
        if expect != int(r["final"]["gold"]):
            recon.append(f"{r['_dir'].name}: ledger {expect} vs final {r['final']['gold']}")
    L.append("Ledger check (start + income - spending = final gold): " + ("OK for every run." if not recon else "**MISMATCH** " + "; ".join(recon)))
    L.append("'other' = gold changes the bot could not attribute (retreat tolls when fleeing empty-handed, "
             "rearguard/ambush losses, events).")
    L.append("")

    # Where fights and loot come from
    L.append("## Where battles and loot come from")
    L.append("")
    L.append("Hunts = intercept orders on a spotted party the persona thinks it can beat (the map right-click). "
             "'caught' = the order ended in an encounter we initiated; 'join' = tipping an AI battle already in progress.")
    L.append("")
    L.append("| group | hunts started | hunts caught | catch rate | chases abandoned | battles bandit/lord/join | loot bandit/lord/join | ambushed | shelter stays |")
    L.append("|---|---|---|---|---|---|---|---|---|")
    for g in order:
        rs = groups[g]
        hs = [int(r["summary"]["counters"].get("hunts_started", 0)) for r in rs]
        hc = [int(r["summary"]["counters"].get("hunts_caught", 0)) for r in rs]
        rate = sum(hc) / sum(hs) * 100.0 if sum(hs) else 0.0
        def kinds(field):
            return "/".join(mmm([float(r["summary"].get(field, {}).get(k, 0)) for r in rs]) for k in ("bandit", "lord", "join"))
        L.append(f"| {g} | {mmm(hs)} | {mmm(hc)} | {rate:.0f}% | {mmm([float(r['summary']['counters'].get('chases_abandoned', 0)) for r in rs])} | "
                 f"{kinds('battles_by_kind')} | {kinds('loot_by_kind')} | {mmm([float(r['summary']['counters'].get('ambushed', 0)) for r in rs])} | "
                 f"{mmm([float(r['summary']['counters'].get('shelter_stays', 0)) for r in rs])} |")
    L.append("")
    L.append("### Quests by type (sum over runs: done / failed / other)")
    L.append("")
    qtypes = sorted({t for r in runs for t in r["summary"].get("quest_outcomes", {}).keys()})
    if qtypes:
        L.append("| group | " + " | ".join(qtypes) + " |")
        L.append("|---|" + "---|" * len(qtypes))
        for g in order:
            cells = []
            for t in qtypes:
                done = sum(int(r["summary"].get("quest_outcomes", {}).get(t, {}).get("done", 0)) for r in groups[g])
                failed = sum(int(r["summary"].get("quest_outcomes", {}).get(t, {}).get("failed", 0)) for r in groups[g])
                other = sum(sum(int(v) for k, v in r["summary"].get("quest_outcomes", {}).get(t, {}).items() if k not in ("done", "failed"))
                            for r in groups[g])
                cells.append(f"{done} / {failed} / {other}")
            L.append(f"| {g} | " + " | ".join(cells) + " |")
    else:
        L.append("- no quest finished in any run")
    L.append("")

    # Counters
    L.append("## Activity counters (end of run)")
    L.append("")
    ckeys = ["battles", "wins", "losses", "retreats", "joined_battles", "ambushed", "escapes", "rearguards", "killed",
             "captured_by_enemy", "prisoners_taken", "desertions", "dismissed", "recruited", "recruited_prisoners", "hired_mercs",
             "upgraded", "quests_taken", "quests_done", "quests_failed", "bounties_done", "routed", "hero_knockouts",
             "payroll_shortfalls", "settlement_visits", "lords_talked", "stuck_events"]
    L.append("| counter | " + " | ".join(order) + " |")
    L.append("|---|" + "---|" * len(order))
    for k in ckeys:
        L.append(f"| {k} | " + " | ".join(mmm([float(r['summary']['counters'].get(k, 0)) for r in groups[g]]) for g in order) + " |")
    L.append("")

    # Stalls
    L.append("## Stalls and troubled stretches")
    L.append("")
    L.append("No-progress streak = consecutive days with no troop growth, no renown gain, no battle, no quest done and no "
             "new T3+ troop. Low-troop days = after day 3 with fewer than 10 troops. Broke days = gold under 100.")
    L.append("")
    L.append("| run | final gold/troops/renown/status | longest no-progress streak | low-troop days (longest from) | zero-troop days | broke days (longest from) |")
    L.append("|---|---|---|---|---|---|")
    for g in order:
        for r in sorted(groups[g], key=lambda x: int(x["seed"])):
            st = stall_analysis(r["daily"])
            f = r["final"]
            L.append(f"| {g} s{r['seed']} | {f['gold']}/{f['troops']}/{f['renown']}/{f['status']} | "
                     f"{st['no_progress_streak']} d (from d{st['no_progress_from']}) | "
                     f"{st['low_troop_days']} ({st['low_troop_streak']} from d{st['low_troop_from']}) | {st['zero_troop_days']} | "
                     f"{st['broke_days']} ({st['broke_streak']} from d{st['broke_from']}) |")
    L.append("")

    # Anomalies
    L.append("## Anomalies recorded by the bot")
    L.append("")
    any_anom = False
    for r in runs:
        for a in r["summary"].get("anomalies", []):
            any_anom = True
            L.append(f"- {r['_dir'].name} day {a['day']} ({a['hour']:.1f} h): **{a['kind']}** {a['text']}")
    if not any_anom:
        L.append("- none (no stuck movement, frozen time, decision/prompt loops or unresolved battles)")
    L.append("")

    # user://
    L.append("## user:// writes")
    L.append("")
    writes = meta.get("user_writes", {})
    offending = {k: [f for f in v if "/logs/" not in "/" + f] for k, v in writes.items()}
    offending = {k: v for k, v in offending.items() if v}
    if not writes:
        L.append("- not checked (aggregation-only run)")
    elif offending:
        for k, v in offending.items():
            L.append(f"- **{k}** wrote: {', '.join(v[:8])}")
    else:
        sample = next((v for v in writes.values() if v), [])
        L.append("- No save/prefs files in any run's isolated user:// root"
                 + (f" (only Godot's own engine log, e.g. `{sample[0]}`)." if sample else "."))
    L.append("")

    if charts:
        L.append("## Charts")
        L.append("")
        for c in charts:
            L.append(f"![{c}](charts/{c})")
            L.append("")

    path = batch_dir / "report.md"
    path.write_text("\n".join(L) + "\n", encoding="utf-8")

    # Machine-readable roll-up (one row per run)
    lines = ["group,persona,seed,difficulty,faction,days,runtime_sec,final_gold,final_troops,final_renown,status,battles,wins,"
             "idle_share,milestone_first_win,milestone_troops_50,milestone_mercenary_contract,milestone_vassal,milestone_first_fief"]
    for g in order:
        for r in groups[g]:
            ms = {m["key"]: m["day"] for m in r["summary"]["milestones"]}
            c = r["summary"]["counters"]
            lines.append(",".join(str(x) for x in [g, r["persona"], r["seed"], r["difficulty"], r["faction"], r["days"],
                                                    r["runtime_sec"], r["final"]["gold"], r["final"]["troops"], r["final"]["renown"],
                                                    r["final"]["status"], c.get("battles", 0), c.get("wins", 0), r["summary"]["idle_share"],
                                                    ms.get("first_win", ""), ms.get("troops_50", ""), ms.get("mercenary_contract", ""),
                                                    ms.get("vassal", ""), ms.get("first_fief", "")]))
    (batch_dir / "matrix.csv").write_text("\n".join(lines) + "\n", encoding="utf-8")
    return path


# --------------------------------------------------------------------------------------------------

def parse_list(s: str) -> list[str]:
    return [x.strip() for x in s.split(",") if x.strip()]


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--personas", default=",".join(DEFAULT_PERSONAS))
    ap.add_argument("--seeds", default="", help="comma list of seeds (overrides --seed-count)")
    ap.add_argument("--seed-count", type=int, default=4)
    ap.add_argument("--days", type=int, default=60)
    ap.add_argument("--difficulties", default="auto", help="comma list: auto,0..5")
    ap.add_argument("--faction", default="", help="starting faction (default: persona file default)")
    ap.add_argument("--battle", default="auto", choices=["auto", "tactical"])
    ap.add_argument("--jobs", type=int, default=0, help="parallel Godot processes (default: cores/2, max 12)")
    ap.add_argument("--batch", default="", help="batch folder name under --out-root (default: timestamp)")
    ap.add_argument("--out-root", default="build/playtest")
    ap.add_argument("--godot", default=os.environ.get("GODOT", DEFAULT_GODOT))
    ap.add_argument("--timeout", type=float, default=3600.0, help="per-run timeout in seconds")
    ap.add_argument("--skip-run", action="store_true", help="only re-aggregate an existing batch")
    args = ap.parse_args()

    personas = parse_list(args.personas)
    seeds = [int(x) for x in parse_list(args.seeds)] if args.seeds else list(range(1, args.seed_count + 1))
    diffs = parse_list(args.difficulties) or ["auto"]
    batch = args.batch or dt.datetime.now().strftime("matrix_%Y%m%d_%H%M%S")
    batch_dir = (ROOT / args.out_root / batch).resolve()
    runs_dir = batch_dir / "runs"
    meta: dict = {"results": [], "user_writes": {}}

    if not args.skip_run:
        godot = args.godot
        if not Path(godot).exists():
            print(f"[matrix] Godot not found: {godot}", file=sys.stderr, flush=True)
            return 2
        jobs_n = args.jobs if args.jobs > 0 else max(2, min(12, (os.cpu_count() or 4) // 2))
        jobs = []
        for p in personas:
            for dfc in diffs:
                for sd in seeds:
                    name = f"{p}_d{dfc}_s{sd}"
                    jobs.append({"name": name, "persona": p, "seed": sd, "days": args.days, "difficulty": dfc,
                                 "battle": args.battle, "faction": args.faction, "out_dir": runs_dir / name,
                                 "user_root": batch_dir / "_userdata" / name})
        print(f"[matrix] batch {batch}: {len(jobs)} runs x {args.days} days, {jobs_n} parallel -> {batch_dir}", flush=True)
        t0 = time.time()
        with cf.ThreadPoolExecutor(max_workers=jobs_n) as ex:
            futs = {ex.submit(run_one, godot, j, args.timeout): j for j in jobs}
            for fut in cf.as_completed(futs):
                j = futs[fut]
                res = fut.result()
                meta["results"].append(res)
                meta["user_writes"][j["name"]] = user_files(j["user_root"])
                status = "ok" if res["code"] == 0 else f"FAILED code {res['code']}"
                print(f"[matrix] {res['name']}: {status} in {res['wall']:.0f}s  {res['summary'][11:] if res['summary'] else ''}", flush=True)
        meta["wall_sec"] = time.time() - t0
        meta["git"] = git_info()
        meta["jobs"] = jobs_n
        (batch_dir / "batch_meta.json").write_text(json.dumps(meta, indent=1, default=str), encoding="utf-8")
    elif (batch_dir / "batch_meta.json").is_file():
        meta = json.loads((batch_dir / "batch_meta.json").read_text(encoding="utf-8"))

    runs = load_runs(runs_dir)
    if not runs:
        print(f"[matrix] no run.json found under {runs_dir}", file=sys.stderr, flush=True)
        return 1
    report = write_report(batch_dir, runs, meta, personas)
    print(f"[matrix] report: {report}", flush=True)
    failed = [m for m in meta.get("results", []) if m.get("code") != 0]
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())

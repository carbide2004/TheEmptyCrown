"""Assign village lieges deterministically and print a table for review."""

import argparse
import json
import math
import re
from pathlib import Path


FORT_LIMITS = {"town": 3, "castle": 2}
WORLD_FILE = Path(__file__).resolve().parents[1] / "data" / "campaign_world.json"


def distance(a: dict, b: dict) -> float:
    return math.hypot(a["x"] - b["x"], a["z"] - b["z"])


def assign(settlements: list[dict]) -> dict[str, tuple[str, float]]:
    forts = [s for s in settlements if s["kind"] in FORT_LIMITS]
    candidates = {}
    for village in (s for s in settlements if s["kind"] == "village"):
        choices = sorted(
            (distance(village, fort), fort["id"])
            for fort in forts
            if fort["faction_id"] == village["faction_id"]
        )
        if not choices:
            raise ValueError(f"{village['id']} has no fort in its faction")
        candidates[village["id"]] = choices

    free = {fort["id"]: FORT_LIMITS[fort["kind"]] for fort in forts}
    bindings = {}
    for village_id in sorted(candidates, key=lambda vid: (candidates[vid][0][0], vid)):
        for separation, fort_id in candidates[village_id]:
            if free[fort_id]:
                bindings[village_id] = (fort_id, separation)
                free[fort_id] -= 1
                break
        else:
            raise ValueError(f"No fort has room for {village_id}")
    return bindings


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true", help="update the world JSON in place")
    args = parser.parse_args()

    source = WORLD_FILE.read_bytes().decode("utf-8")
    settlements = json.loads(source)["settlements"]
    bindings = assign(settlements)
    if args.write:
        # Preserve the hand-formatted JSON and its line endings.
        seen = set()

        def insert(match: re.Match) -> str:
            line, village_id, newline = match.group(1, 2, 3)
            if village_id not in bindings:
                return match[0]
            seen.add(village_id)
            return f'{line}      "bound_to": "{bindings[village_id][0]}",{newline}'

        updated = re.sub(r'^(      "id": "([^"]+)",(\r?\n))(?:      "bound_to": "[^"]+",\r?\n)?',
                         insert, source, flags=re.MULTILINE)
        if seen != bindings.keys():
            raise ValueError("A village entry does not match the world file's indentation")
        WORLD_FILE.write_bytes(updated.encode("utf-8"))

    print("| Village | Fort | Distance |\n|---|---|---:|")
    for village_id, (fort_id, separation) in sorted(bindings.items()):
        print(f"| {village_id} | {fort_id} | {separation:.2f} |")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Compare a Sideon JSON export with a TrackMan CSV.

Prints per-metric bias and RMS (Sideon minus TrackMan) and the same
per-club multipliers the app's Apply calibration button would suggest.

  python3 tools/compare_trackman/compare_trackman.py sideon.json trackman.csv [--offset N]

Speeds in km/h or m/s and distances in metres are converted when the header says so.
Club, Club Speed, Ball Speed, Launch Angle, Launch Direction, Spin Rate,
Spin Axis, Carry, Total and Side are recognised, with or without units.
"""

from __future__ import annotations

import argparse
import csv
import json
import math
import sys
from collections import defaultdict

WEIGHT = 0.35
LO, HI = 0.85, 1.15
KMH_TO_MPH = 0.62137119223733
MS_TO_MPH = 2.2369362920544
M_TO_YD = 1.0936132983377

CLUBS = {
    "driver": "driver", "dr": "driver", "1w": "driver",
    "3wood": "wood3", "3w": "wood3",
    "5wood": "wood5", "5w": "wood5",
    "3hybrid": "hybrid3", "3h": "hybrid3",
    "4hybrid": "hybrid4", "4h": "hybrid4",
    "3iron": "iron3", "3i": "iron3",
    "4iron": "iron4", "4i": "iron4",
    "5iron": "iron5", "5i": "iron5",
    "6iron": "iron6", "6i": "iron6",
    "7iron": "iron7", "7i": "iron7",
    "8iron": "iron8", "8i": "iron8",
    "9iron": "iron9", "9i": "iron9",
    "pitchingwedge": "pitchingWedge", "pw": "pitchingWedge",
    "gapwedge": "gapWedge", "gw": "gapWedge", "approachwedge": "gapWedge", "aw": "gapWedge",
    "sandwedge": "sandWedge", "sw": "sandWedge",
    "lobwedge": "lobWedge", "lw": "lobWedge",
}


def letters(text: str) -> str:
    return "".join(ch for ch in text.lower() if ch.isalnum())


def club_of(text: str) -> str | None:
    return CLUBS.get(letters(text or ""))


def clamp(value: float) -> float:
    return min(HI, max(LO, value))


def blend(current: float, observation: float) -> float:
    return clamp(current * (1 - WEIGHT) + observation * WEIGHT)


def parse_trackman(path: str) -> list[dict]:
    with open(path, newline="", encoding="utf-8-sig") as handle:
        rows = list(csv.reader(handle))
    if not rows:
        return []
    header = rows[0]
    keys = [letters(cell) for cell in header]
    raw = [cell.lower() for cell in header]
    speed_kph = any("km/h" in cell or "kmh" in letters(cell) for cell in raw)
    speed_ms = any("m/s" in cell for cell in raw)
    distance_m = any("(m)" in cell or "metre" in cell or "meter" in cell for cell in raw)

    def find(*needles: str) -> int | None:
        for index, key in enumerate(keys):
            if any(needle == key or needle in key for needle in needles):
                return index
        return None

    axis = find("spinaxis")
    columns = {
        "club": find("clubname", "clubtype") if find("clubname", "clubtype") is not None else next((i for i, key in enumerate(keys) if key == "club"), None),
        "ball": find("ballspeed"),
        "launch": find("launchangle", "verticallaunch", "vla") if any(k.startswith("launchangle") or k in {"launch", "vla"} or "verticallaunch" in k for k in keys) else find("launch"),
        "direction": find("launchdirection", "horizontallaunch", "sideangle", "hla"),
        "spin": find("spinrate", "backspin"),
        "carry": find("carrydistance") if find("carrydistance") is not None else next((i for i, key in enumerate(keys) if key == "carry" or key.startswith("carry")), None),
        "total": find("totaldistance") if find("totaldistance") is not None else next((i for i, key in enumerate(keys) if key == "total"), None),
        "side": find("offline", "sidetotal") if find("offline", "sidetotal") is not None else next((i for i, key in enumerate(keys) if key == "side"), None),
    }
    if columns["spin"] is None:
        for index, key in enumerate(keys):
            if index != axis and (key == "spin" or "backspin" in key or key == "spinrate"):
                columns["spin"] = index
                break

    def num(row: list[str], index: int | None) -> float | None:
        if index is None or index >= len(row):
            return None
        text = row[index].strip().replace(",", "")
        if not text:
            return None
        try:
            return float(text)
        except ValueError:
            return None

    def speed(value: float | None) -> float | None:
        if value is None:
            return None
        if speed_ms:
            return value * MS_TO_MPH
        if speed_kph:
            return value * KMH_TO_MPH
        return value

    def distance(value: float | None) -> float | None:
        if value is None:
            return None
        return value * M_TO_YD if distance_m else value

    shots = []
    for row in rows[1:]:
        if not any(cell.strip() for cell in row):
            continue
        club_text = row[columns["club"]].strip() if columns["club"] is not None and columns["club"] < len(row) else ""
        shots.append({
            "club": club_of(club_text),
            "clubName": club_text or "Shot",
            "ball": speed(num(row, columns["ball"])),
            "launch": num(row, columns["launch"]),
            "direction": num(row, columns["direction"]),
            "spin": num(row, columns["spin"]),
            "carry": distance(num(row, columns["carry"])),
            "total": distance(num(row, columns["total"])),
            "offline": distance(num(row, columns["side"])),
        })
    return shots


def load_sideon(path: str) -> list[dict]:
    with open(path, encoding="utf-8") as handle:
        payload = json.load(handle)
    rows = payload["shots"] if isinstance(payload, dict) else payload
    rows = sorted(rows, key=lambda row: row.get("createdAt", ""))
    shots = []
    for row in rows:
        shots.append({
            "club": row.get("club"),
            "ball": row.get("ballSpeedMph"),
            "launch": row.get("verticalLaunchDeg"),
            "direction": row.get("horizontalLaunchDeg"),
            "spin": row.get("spinRpm"),
            "carry": row.get("carryYards"),
            "total": row.get("totalYards"),
            "offline": row.get("offlineYards"),
        })
    return shots


def pair(sideon: list[dict], trackman: list[dict], offset: int) -> list[tuple[dict, dict]]:
    side, reference = sideon, trackman
    if offset > 0:
        reference = reference[offset:]
    elif offset < 0:
        side = side[-offset:]
    return list(zip(side, reference))


def metric(name: str, diffs: list[float]) -> None:
    if not diffs:
        return
    bias = sum(diffs) / len(diffs)
    rms = math.sqrt(sum(value * value for value in diffs) / len(diffs))
    print(f"{name:12}  n={len(diffs):2}  bias={bias:+8.2f}  rms={rms:8.2f}")


def corrections(pairs: list[tuple[dict, dict]]) -> dict[str, dict]:
    factors: dict[str, dict] = defaultdict(lambda: {"speed": 1.0, "launch": 1.0, "carry": 1.0, "n": 0})
    for side, reference in pairs:
        club = reference.get("club") or side.get("club")
        if not club:
            continue
        current = factors[club]
        if reference.get("ball") and side.get("ball") and side["ball"] > 1:
            current["speed"] = blend(current["speed"], reference["ball"] / side["ball"])
        if reference.get("launch") is not None and side.get("launch") and abs(side["launch"]) > 0.5:
            current["launch"] = blend(current["launch"], reference["launch"] / side["launch"])
        if reference.get("carry") and side.get("carry") and side["carry"] > 1:
            current["carry"] = blend(current["carry"], reference["carry"] / side["carry"])
        current["n"] += 1
    return factors


def report(sideon: list[dict], trackman: list[dict], offset: int) -> None:
    pairs = pair(sideon, trackman, offset)
    print(f"Matched {len(pairs)} shots (offset {offset}). Bias is Sideon minus TrackMan.")
    if not pairs:
        return

    def diffs(side_key: str, ref_key: str) -> list[float]:
        values = []
        for side, reference in pairs:
            if side.get(side_key) is None or reference.get(ref_key) is None:
                continue
            values.append(side[side_key] - reference[ref_key])
        return values

    metric("Ball speed", diffs("ball", "ball"))
    metric("Launch", diffs("launch", "launch"))
    metric("Direction", diffs("direction", "direction"))
    metric("Spin", diffs("spin", "spin"))
    metric("Carry", diffs("carry", "carry"))
    metric("Total", diffs("total", "total"))
    metric("Offline", diffs("offline", "offline"))
    print("Suggested coefficients (speed, launch and carry multipliers):")
    for club, factor in corrections(pairs).items():
        print(
            f"  {club:16} n={factor['n']:2}  "
            f"speed ×{factor['speed']:.3f}  launch ×{factor['launch']:.3f}  carry ×{factor['carry']:.3f}"
        )


def main() -> int:
    parser = argparse.ArgumentParser(description="Compare a Sideon export with a TrackMan CSV.")
    parser.add_argument("sideon")
    parser.add_argument("trackman")
    parser.add_argument("--offset", type=int, default=0, help="Skip TrackMan rows if positive, Sideon rows if negative.")
    args = parser.parse_args()
    report(load_sideon(args.sideon), parse_trackman(args.trackman), args.offset)
    return 0


if __name__ == "__main__":
    sys.exit(main())

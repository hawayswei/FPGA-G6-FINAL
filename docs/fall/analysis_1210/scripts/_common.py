"""Shared helpers for the 2026-12-10 analysis scripts.

model("current") = tools/fall_model.py (multi-reference posture check, 12/10)
model("old")     = scripts/old_model/fall_model.py (single reference, 12/9,
                   commit bf8c5b8) - needed to reproduce the comparison.
"""
import glob
import importlib.util
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, "..", "..", "..", ".."))
TRIALS = os.path.join(REPO, "data", "trials")
sys.path.insert(0, os.path.join(REPO, "tools"))
from analyze_trials import load_trial  # noqa: E402,F401

# not used in the statistics: no fall performed / ILA stopped early
EXCLUDE = {"fall_front_P_01.csv", "adl_sit_P_01.csv", "adl_sit_P_02.csv"}


def model(which="current"):
    path = (os.path.join(REPO, "tools", "fall_model.py") if which == "current"
            else os.path.join(HERE, "old_model", "fall_model.py"))
    spec = importlib.util.spec_from_file_location("fall_model_" + which, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def heights():
    h = {}
    for line in open(os.path.join(TRIALS, "heights.txt"), encoding="utf-8"):
        p = line.strip().split(",")
        if len(p) >= 2 and p[1].strip().isdigit():
            h[p[0].strip()] = int(p[1])
    return h


def trials():
    """Valid trials: list of (file name, is_fall, height_cm, samples)."""
    H = heights()
    out = []
    for f in sorted(glob.glob(os.path.join(TRIALS, "*.csv"))):
        b = os.path.basename(f)
        if b.startswith("static") or b in EXCLUDE or b not in H:
            continue
        out.append((b, b.startswith("fall"), H[b], load_trial(f)))
    return out


def cos_q(deg):
    """cos(deg) * 65536, the hardware's posture limit for that angle."""
    return int(round(math.cos(math.radians(deg)) * 65536))


def deg(dot, scale=65536.0):
    return math.degrees(math.acos(max(-1.0, min(1.0, dot / scale))))


RESULTS = os.path.normpath(os.path.join(HERE, "..", "results"))


def write_csv(name, header, rows):
    """Write results/<name> (opens directly in Excel)."""
    import csv
    os.makedirs(RESULTS, exist_ok=True)
    path = os.path.join(RESULTS, name)
    with open(path, "w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(header)
        w.writerows(rows)
    print("wrote " + os.path.relpath(path, REPO))

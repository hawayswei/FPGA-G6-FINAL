"""Quick per-trial check of ILA recordings against the fall-detection table.

For every CSV (Vivado ILA export, see scripts/capture.tcl or the arm_fall /
save_trial procs used on 2026-12-06) it prints:
  * impact peak |a| and the lowest |a| in the second before the impact
  * the longest run below 0.6 / 0.7 / 0.8 / 0.9 g in that second (ms)
  * what the FPGA would decide (bit-exact replay with tools/fall_model.py)
    with the current table for the given mode and height, with the SW1
    easy-test thresholds, and with an optional candidate (--cand)

Usage:
    python tools/check_trials.py data/trials/*.csv --mode A --height 185
    python tools/check_trials.py data/trials/*.csv --mode A --height 185 \
        --cand 0.85,4,2.2,100       # lft g, ff_min samples, uft g, window samples

Mode letters: A adult, E elderly, S sport. Sample rate 100 Hz, 1 g = 256 LSB.
"""
import argparse
import glob
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fall_model as fm                      # noqa: E402
from analyze_trials import load_trial       # noqa: E402

MODES = {"A": fm.MODE_ADULT, "E": fm.MODE_ELDERLY, "S": fm.MODE_SPORT}
EASY = (fm.g_to_sq(0.80), 3, fm.g_to_sq(1.80), 100)   # guardian_top EASY_* values


def runs_below(mag, lo, hi, th):
    best = cur = 0
    for v in mag[lo:hi]:
        cur = cur + 1 if v < th else 0
        best = max(best, cur)
    return best * 10


def replay(samples, params, posture=False):
    """posture=True: posture check as in guardian_top (30 deg, multi-reference)."""
    lft_sq, ff_min, uft_sq, window = params
    hits = fm.run(samples, lft_sq=lft_sq, uft_sq=uft_sq, window=window,
                  ff_min_samples=ff_min, posture_en=posture,
                  posture_dot_max=fm.TOP_POSTURE_DOT_MAX)
    return "FALL" if hits else "-"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("files", nargs="+")
    ap.add_argument("--mode", default="A", choices=MODES.keys())
    ap.add_argument("--height", type=int, default=170)
    ap.add_argument("--cand", help="lft_g,ff_min,uft_g,window")
    a = ap.parse_args()

    lft, uft, ffm, win = fm.param_lut(MODES[a.mode], a.height)
    table = (lft, ffm, uft, win)
    post = fm.top_posture_en(MODES[a.mode])
    print("table %s %d cm: free fall < %.2f g for >= %d ms, impact > %.2f g within %d ms, posture check %s"
          % (a.mode, a.height, math.sqrt(lft) / 256, ffm * 10, math.sqrt(uft) / 256, win * 10,
             "30 deg multi-ref" if post else "off"))
    cand = None
    if a.cand:
        lg, fmn, ug, w = a.cand.split(",")
        cand = (fm.g_to_sq(float(lg)), int(fmn), fm.g_to_sq(float(ug)), int(w))
        print("cand : free fall < %s g for >= %d ms, impact > %s g within %d ms"
              % (lg, int(fmn) * 10, ug, int(w) * 10))

    files = []
    for f in a.files:
        files.extend(sorted(glob.glob(f)) or [f])
    print("%-28s %5s %5s | %4s %4s %4s %4s | %5s %5s %5s"
          % ("trial", "peak", "min", "<.6", "<.7", "<.8", "<.9", "table", "easy", "cand"))
    for f in files:
        s = load_trial(f)
        mag = [math.sqrt(x * x + y * y + z * z) / 256 for x, y, z in s]
        ip = max(range(len(mag)), key=mag.__getitem__)
        lo = max(0, ip - 100)
        mn = min(mag[lo:ip + 1])
        r = [runs_below(mag, lo, ip + 1, t) for t in (0.6, 0.7, 0.8, 0.9)]
        print("%-28s %5.2f %5.2f | %4d %4d %4d %4d | %5s %5s %5s"
              % (os.path.basename(f)[:28], mag[ip], mn, r[0], r[1], r[2], r[3],
                 replay(s, table, post), replay(s, EASY), replay(s, cand, post) if cand else ""))
    print("runs = longest time below the threshold in the second before the peak (ms)")


if __name__ == "__main__":
    main()

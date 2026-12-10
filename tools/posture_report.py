"""Per-trial report of the fall decision, including the posture check, for the
written report (2026-12-10).

For every recorded trial it replays tools/fall_model.py (bit-exact copy of
rtl/fall/fall_detect.v) with the adult table at the subject's own height
(data/trials/heights.txt) and reports

  * signal features: peak |a|, lowest |a| in the second before the peak,
    longest run below 0.6 / 0.7 / 0.8 / 0.9 g in that second
  * board flag: did fall_flag_r go high in the ILA recording
  * the decision of the CURRENT design (multi-reference posture check, 30 deg)
    and of the 2026-12-09 design (single reference, 25 deg), as the fraction of
    reference-snapshot phases that report a fall. The snapshot timing on the
    board depends on when the detector last left EVAL / was reset, which the
    recording does not show, so every phase is tried.
  * the posture angle at EVAL: "hw" = acos(dot / 65536) as the hardware sees
    it (assumes |g| = 1 g), "geo" = true angle acos(dot / (|r||a|)), and |a|.

Usage (from the repo root):
    python tools/posture_report.py                 # all trials, summary
    python tools/posture_report.py --csv out.csv   # also write a CSV
Trials excluded from the statistics: static_*, and the ones marked INVALID or
truncated in heights.txt (listed in EXCLUDE below).
"""
import argparse
import csv
import glob
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fall_model as fm                      # noqa: E402
from analyze_trials import load_trial       # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
TRIALS = os.path.join(ROOT, "data", "trials")
EXCLUDE = {"fall_front_P_01.csv",            # no fall performed
           "adl_sit_P_01.csv", "adl_sit_P_02.csv"}   # ILA stopped early
OLD_DOT_MAX = 59396                          # cos 25 deg * 65536 (2026-12-09)
OLD_REF_PERIOD = 100


def heights():
    h = {}
    for line in open(os.path.join(TRIALS, "heights.txt"), encoding="utf-8"):
        p = line.strip().split(",")
        if len(p) >= 2 and p[1].strip().isdigit():
            h[p[0].strip()] = int(p[1])
    return h


def board_flag(path):
    """fall_flag_r is the last column of the ILA export."""
    rows = list(csv.reader(open(path, newline="")))[2:]
    return any(r and r[-1].strip() not in ("0", "") for r in rows)


def features(s):
    mag = [math.sqrt(x * x + y * y + z * z) / fm.G_LSB for x, y, z in s]
    ip = max(range(len(mag)), key=mag.__getitem__)
    lo = max(0, ip - fm.SAMPLE_HZ)
    runs = []
    for th in (0.6, 0.7, 0.8, 0.9):
        best = cur = 0
        for v in mag[lo:ip + 1]:
            cur = cur + 1 if v < th else 0
            best = max(best, cur)
        runs.append(best * 10)
    return mag[ip], ip / fm.SAMPLE_HZ, min(mag[lo:ip + 1]), runs


def angle(dot, scale):
    return math.degrees(math.acos(max(-1.0, min(1.0, dot / scale))))


def replay(s, h, phase):
    """One run. Returns (new_fall, old_fall, list of (hw, geo, |a|) at EVAL)."""
    lft, uft, ff, win = fm.param_lut(fm.MODE_ADULT, h)
    d = fm.FallDetector(lft, uft, win, ff_min_samples=ff, posture_en=False)
    d.snap_cnt = phase % d.snap_period
    # emulation of the 2026-12-09 single reference (ref_old, period 100)
    o_cnt, o_new, o_old, o_ref = phase % OLD_REF_PERIOD, [0, 0, 0], [0, 0, 0], [0, 0, 0]
    new_fall = old_fall = False
    evals = []
    for x, y, z in s:
        st, avg = d.state, d._avg()
        if st == fm.IDLE:
            before = list(o_old)
            if o_cnt == OLD_REF_PERIOD - 1:
                o_cnt, o_old, o_new = 0, list(o_new), list(avg)
            else:
                o_cnt += 1
        d.step(x, y, z)
        if st == fm.IDLE and d.state == fm.ARMED:
            o_ref = before
        if st == fm.EVAL:
            o_cnt = 0
            still = d.last_bad_cnt <= d.still_max_bad
            dots = [(sum(p * q for p, q in zip(r, avg)), r) for r in d.snaps[d.ref_skip:]]
            dmax, rmax = max(dots, key=lambda t: t[0])
            if still and dmax < fm.TOP_POSTURE_DOT_MAX:
                new_fall = True
            if still and sum(p * q for p, q in zip(o_ref, avg)) < OLD_DOT_MAX:
                old_fall = True
            if still:
                na = math.sqrt(sum(v * v for v in avg))
                nr = math.sqrt(sum(v * v for v in rmax)) or 1.0
                evals.append((angle(dmax, 65536.0), angle(dmax, na * nr), na / fm.G_LSB))
    return new_fall, old_fall, evals


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--csv", help="write the per-trial table to this CSV file")
    a = ap.parse_args()
    H = heights()
    rows = []
    for f in sorted(glob.glob(os.path.join(TRIALS, "*.csv"))):
        b = os.path.basename(f)
        if b.startswith("static") or b not in H:
            continue
        s = load_trial(f)
        h = H[b]
        peak, t_peak, mn, runs = features(s)
        newp = oldp = 0
        ev = []
        for k in range(OLD_REF_PERIOD):          # 100 phases cover both designs
            nf, of, e = replay(s, h, k)
            newp += nf
            oldp += of
            ev += e
        rows.append(dict(
            trial=b, height=h, kind="fall" if b.startswith("fall") else "adl",
            used="no" if b in EXCLUDE else "yes", samples=len(s),
            peak_g=round(peak, 2), peak_s=round(t_peak, 2), min_g=round(mn, 2),
            ms_below_06=runs[0], ms_below_07=runs[1], ms_below_08=runs[2], ms_below_09=runs[3],
            board_flag=int(board_flag(f)),
            p_fall_new=round(newp / OLD_REF_PERIOD, 2), p_fall_old=round(oldp / OLD_REF_PERIOD, 2),
            hw_deg="%.1f-%.1f" % (min(e[0] for e in ev), max(e[0] for e in ev)) if ev else "",
            geo_deg="%.1f-%.1f" % (min(e[1] for e in ev), max(e[1] for e in ev)) if ev else "",
            g_at_eval="%.3f" % ev[0][2] if ev else ""))

    cols = list(rows[0].keys())
    print(" ".join("%-*s" % (22 if c == "trial" else 6, c[:12]) for c in cols))
    for r in rows:
        print(" ".join("%-*s" % (22 if c == "trial" else 6, r[c]) for c in cols))
    used = [r for r in rows if r["used"] == "yes"]
    for name, key in (("current (multi-ref 30 deg)", "p_fall_new"), ("2026-12-09 (single ref 25 deg)", "p_fall_old")):
        falls = [r for r in used if r["kind"] == "fall"]
        adls = [r for r in used if r["kind"] == "adl"]
        print("%-32s falls caught %.2f / %d   ADL false alarms %.2f / %d (expected over phases)" % (
            name, sum(r[key] for r in falls), len(falls), sum(r[key] for r in adls), len(adls)))
    if a.csv:
        with open(a.csv, "w", newline="") as fh:
            w = csv.DictWriter(fh, fieldnames=cols)
            w.writeheader()
            w.writerows(rows)
        print("wrote", a.csv)


if __name__ == "__main__":
    main()

"""12/9 design (single reference snapshot): how much does the result depend on
WHEN the 1 s reference snapshot was taken?

Every trial is replayed with the 12/9 model for every start phase of the
reference counter (100 phases = 1 s, step from argv[1], default 1) and the
posture angle limits 20/22/24/25/28/30 deg. Prints per trial the range of the
hardware posture angle at EVAL and P(FALL) per limit, then the expected
misses / false alarms. Output used in REPORT_NOTES section 7/8.

    python docs/fall/analysis_1210/scripts/single_ref_phase.py > results/single_ref_phase.txt
"""
import sys
from _common import model, trials, deg, write_csv

fm = model("old")
STEP = int(sys.argv[1]) if len(sys.argv) > 1 else 1
POSTS = (20, 22, 24, 25, 28, 30)


def angles(s, h, phase):
    lft, uft, ff, win = fm.param_lut(fm.MODE_ADULT, h)
    d = fm.FallDetector(lft_sq=lft, uft_sq=uft, window=win, ff_min_samples=ff, posture_en=False)
    d.ref_cnt = phase
    out = []
    for x, y, z in s:
        st = d.state
        d.step(x, y, z)
        if st == fm.EVAL and d.last_bad_cnt <= d.still_max_bad:
            out.append(deg(d.last_dot))
    return out


print("%-22s %4s | %-13s | P(FALL) at posture limit %s" % ("trial", "cm", "angle min-max", "/".join(map(str, POSTS))))
summ = {p: [0.0, 0.0] for p in POSTS}
nf = na = 0
csv_rows = []
for b, isf, h, s in trials():
    per = [angles(s, h, k) for k in range(0, 100, STEP)]
    allang = [a for v in per for a in v]
    probs = []
    for p in POSTS:
        pf = sum(1 for v in per if any(a > p for a in v)) / len(per)
        probs.append(pf)
        if isf:
            summ[p][0] += 1 - pf
        else:
            summ[p][1] += pf
    nf += isf
    na += not isf
    csv_rows.append([b, h, "fall" if isf else "adl",
                     round(min(allang), 1) if allang else "", round(max(allang), 1) if allang else ""]
                    + [round(x, 2) for x in probs])
    rng = "%5.1f-%5.1f" % (min(allang), max(allang)) if allang else "      -"
    print("%-22s %4d | %-13s | %s %s" % (b, h, rng, " ".join("%4.2f" % x for x in probs), "FALL" if isf else "adl"))
print("\nexpected misses / false alarms (falls %d, ADL %d)" % (nf, na))
for p, (m, f) in summ.items():
    print("  posture %d deg: miss %.2f  FA %.2f" % (p, m, f))
write_csv("single_ref_phase_trials.csv",
          ["trial", "height_cm", "kind", "angle_min_deg", "angle_max_deg"] + ["p_fall_%ddeg" % p for p in POSTS],
          csv_rows)
write_csv("single_ref_phase_summary.csv", ["posture_deg", "falls", "expected_miss", "adl", "expected_false_alarm"],
          [[p, nf, round(m, 2), na, round(f, 2)] for p, (m, f) in summ.items()])

"""Current design (multi-reference, 30 deg): hardware angle vs true geometric
angle (known limitation: the hardware assumes |g| = 1 g).

For every trial that reaches EVAL, with the CURRENT model and every snapshot
phase: "hw" = acos(max dot / 65536) as the hardware sees it; "geo" = the
smallest true angle acos(dot / (|r||a|)) over the 6 references; |a| at EVAL.
Then the decision of a normalized check (dot vs cos(limit) * |r||a|) for a few
limits, which is the possible improvement listed in REPORT_NOTES section 9.

    python docs/fall/analysis_1210/scripts/geometric_angle.py > results/geometric_angle.txt
"""
import math
from _common import model, trials, deg, write_csv

fm = model("current")
T = trials()
rows = []
for b, isf, h, s in T:
    lft, uft, ff, win = fm.param_lut(fm.MODE_ADULT, h)
    hw, geo, mags = [], [], []
    for k in range(0, 25, 3):
        d = fm.FallDetector(lft, uft, win, ff_min_samples=ff, posture_en=False)
        d.snap_cnt = k
        for x, y, z in s:
            st, avg = d.state, d._avg()
            d.step(x, y, z)
            if st == fm.EVAL and d.last_bad_cnt <= d.still_max_bad:
                na = math.sqrt(sum(v * v for v in avg))
                refs = [r for r in d.snaps[d.ref_skip:] if any(r)]
                if not refs:
                    continue
                dots = [sum(p * q for p, q in zip(r, avg)) for r in refs]
                hw.append(deg(max(dots)))
                geo.append(min(deg(dt, na * math.sqrt(sum(v * v for v in r))) for dt, r in zip(dots, refs)))
                mags.append(na / 256)
    if hw:
        rows.append((b, isf, min(hw), max(hw), min(geo), max(geo), min(mags), max(mags)))

print("%-22s %-4s  %-11s  %-11s  %s" % ("trial", "kind", "hw deg", "geo deg", "|a| at EVAL (g)"))
for b, isf, h1, h2, g1, g2, m1, m2 in rows:
    print("%-22s %-4s  %5.1f-%5.1f  %5.1f-%5.1f  %.3f-%.3f" % (b, "FALL" if isf else "adl", h1, h2, g1, g2, m1, m2))
adl = [r for r in rows if not r[1]]
fal = [r for r in rows if r[1]]
print("\nADL max: hw %.1f, geo %.1f" % (max(r[3] for r in adl), max(r[5] for r in adl)))
print("falls (sorted lowest angle): hw %s" % sorted(round(r[2], 1) for r in fal))
print("                             geo %s" % sorted(round(r[4], 1) for r in fal))
write_csv("geometric_angle.csv",
          ["trial", "kind", "hw_deg_min", "hw_deg_max", "geo_deg_min", "geo_deg_max", "g_at_eval_min", "g_at_eval_max"],
          [[b, "fall" if isf else "adl"] + [round(v, 1) for v in (h1, h2, g1, g2)] + [round(m1, 3), round(m2, 3)]
           for b, isf, h1, h2, g1, g2, m1, m2 in rows])
print("\neffective geometric limit of the hardware's 30 deg: cos = 0.866 / (|r||a|)")
for g in (0.95, 0.965, 1.0, 1.035, 1.05):
    print("  |r| = |a| = %.3f g -> %.1f deg" % (g, math.degrees(math.acos(min(1, 0.8660254 / (g * g))))))

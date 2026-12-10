"""12/9 design (single reference): grid sweep of the thresholds, as done on
12/9 and repeated on 12/10 with all three subjects. One reference phase only
(phase 0, like the 12/9 analysis), so it shows the single-phase view; see
single_ref_phase.py for the phase dependence.

Sections:
 1. per trial: plan C decision, hardware posture angle at EVAL (and with UFT 1.8 g)
 2. headline: old Excel table vs plan C
 3. grid: LFT 0.6/0.7/0.8 g x ff_min (table/5/8) x UFT offset (-1.0..+1.0 g)
    x posture (off/15/18/20/22/23/24/25/30 deg), sorted by misses + false alarms
 4. plan C with the posture angle varied
 5. plan C with the UFT offset varied
 6. one UFT for every height (flat), posture 25/22/20 deg

    python docs/fall/analysis_1210/scripts/single_ref_grid.py > results/single_ref_grid.txt
Takes a few minutes.
"""
import itertools
import math
from _common import model, trials, cos_q, deg, write_csv

fm = model("old")
T = trials()
NF = sum(t[1] for t in T)
NA = len(T) - NF


def decide(s, h, lft_g=None, ffm=None, uft_off=0.0, post=25, uft_abs=None):
    lft, uft, ff, win = fm.param_lut(fm.MODE_ADULT, h)
    if lft_g is not None:
        lft = fm.g_to_sq(lft_g)
    if ffm is not None:
        ff = ffm
    ug = math.sqrt(uft) / 256 + uft_off if uft_abs is None else uft_abs
    hits = fm.run(s, lft_sq=lft, uft_sq=fm.g_to_sq(ug), window=win, ff_min_samples=ff,
                  posture_en=post is not None, posture_dot_max=cos_q(post) if post else 0)
    return bool(hits)


def hw_angle(s, h, uft_g=None):
    lft, uft, ff, win = fm.param_lut(fm.MODE_ADULT, h)
    if uft_g:
        uft = fm.g_to_sq(uft_g)
    d = fm.FallDetector(lft_sq=lft, uft_sq=uft, window=win, ff_min_samples=ff, posture_en=False)
    out = []
    for x, y, z in s:
        st = d.state
        d.step(x, y, z)
        if st == fm.EVAL:
            out.append("%.1f/%d" % (deg(d.last_dot), d.last_bad_cnt))
    return ",".join(out) or "-"


def score(**kw):
    miss = [b for b, isf, h, s in T if isf and not decide(s, h, **kw)]
    fa = [b for b, isf, h, s in T if not isf and decide(s, h, **kw)]
    return miss, fa


def line(m, f):
    return "falls %d/%d FA %d/%d miss=%s FA=%s" % (NF - len(m), NF, len(f), NA, m, f)


print("valid trials: %d (falls %d, ADL %d)" % (len(T), NF, NA))
print("\n1. plan C per trial (adult table, own height, posture 25 deg, phase 0)")
print("%-22s %4s %6s | %5s | %-24s | %-24s" % ("trial", "cm", "peak", "planC", "angle/bad at EVAL", "same with UFT 1.8 g"))
trial_rows = []
for b, isf, h, s in T:
    peak = max(math.sqrt(x * x + y * y + z * z) for x, y, z in s) / 256
    r = decide(s, h)
    tag = ("ok" if r else "MISS") if isf else ("FA" if r else "ok")
    a1, a2 = hw_angle(s, h), hw_angle(s, h, 1.8)
    trial_rows.append([b, h, "fall" if isf else "adl", round(peak, 2), tag, a1, a2])
    print("%-22s %4d %6.2f | %5s | %-24s | %-24s" % (b, h, peak, tag, a1, a2))
write_csv("single_ref_grid_trials.csv", ["trial", "height_cm", "kind", "peak_g", "planC_phase0_result",
          "angle_deg/bad_at_eval", "angle_deg/bad_at_eval_uft_1.8g"], trial_rows)

print("\n2. headline")
print("  old Excel table (0.6 g, table ff, no posture): " + line(*score(lft_g=0.6, post=None)))
print("  plan C (0.7 g, 5, 25 deg):                     " + line(*score()))

print("\n3. grid sweep (best 30, sorted by misses + false alarms)")
res = []
for lft_g, ffm, uoff, post in itertools.product((0.6, 0.7, 0.8), (None, 5, 8),
                                                (-1.0, -0.75, -0.5, -0.25, 0.0, 0.5, 1.0),
                                                (None, 15, 18, 20, 22, 23, 24, 25, 30)):
    m, f = score(lft_g=lft_g, ffm=ffm, uft_off=uoff, post=post)
    res.append((len(m) + len(f), len(f), lft_g, ffm, uoff, post, m, f))
res.sort(key=lambda r: (r[0], r[1]))
write_csv("single_ref_grid.csv", ["lft_g", "ff_min_samples", "uft_offset_g", "posture_deg", "falls", "falls_caught",
          "adl", "false_alarms", "missed_trials", "false_alarm_trials"],
          [[r[2], r[3] or "table", r[4], r[5] or "off", NF, NF - (r[0] - r[1]), NA, r[1],
            " ".join(x[:-4] for x in r[6]), " ".join(x[:-4] for x in r[7])] for r in res])
for r in res[:30]:
    print("  err %2d (miss %d FA %d) lft %.1f ff %-4s uft %+5.2f post %-4s miss=%s FA=%s" % (
        r[0], r[0] - r[1], r[1], r[2], r[3] or "tab", r[4], r[5] or "off", r[6], r[7]))

print("\n4. plan C with the posture angle varied")
for post in (15, 18, 20, 21, 22, 23, 24, 25, 30):
    print("  post %2d: %s" % (post, line(*score(post=post))))

print("\n5. plan C with the UFT offset varied (posture 25)")
for u in (-1.0, -0.75, -0.6, -0.5, -0.25, 0, 0.5, 1.0):
    print("  uft %+5.2f: %s" % (u, line(*score(uft_off=u))))

print("\n6. one UFT for every height (flat)")
for post in (25, 24, 22, 20):
    for ug in (1.6, 1.8, 2.0, 2.2, 2.5, 2.75, 2.9, 3.15):
        print("  post %d flat %.2f g: %s" % (post, ug, line(*score(uft_abs=ug, post=post))))

"""Prototypes of other ways to pick the posture reference (Python only), on
top of the 12/9 FSM. Used on 12/10 to choose the new design.

  fixed  : one reference = gravity estimate D samples before arming,
           snapshots every P samples (P = 1: exact)
  multi  : MIN angle over all snapshots taken every P samples between Dlo and
           Dhi samples before arming (chosen: P 25, 100..250 = 1.0..2.5 s).
           The final hardware takes snapshots only while IDLE; this prototype
           takes them in every state, which gives the same result on these
           trials (see the current model check in geometric_angle.py).

Each line: posture limit: expected misses / expected false alarms over the
snapshot phases, then the largest ADL angle and the lowest fall angles.

    python docs/fall/analysis_1210/scripts/ref_strategy.py > results/ref_strategy.txt
"""
import math
from _common import model, trials, deg, write_csv

fm = model("old")
T = trials()
POSTS = (20, 22, 24, 25, 28, 30)
CSV = []


def run(s, h, P, k, pick):
    """pick(snaps, t) -> list of reference vectors at arming time t."""
    lft, uft, ff, win = fm.param_lut(fm.MODE_ADULT, h)
    d = fm.FallDetector(lft_sq=lft, uft_sq=uft, window=win, ff_min_samples=ff, posture_en=False)
    d.ref_cnt = k % 100
    snaps, refs, out = [], [], []
    for t, (x, y, z) in enumerate(s):
        if (t + k) % P == 0:
            snaps.append((t, d._avg()))
            snaps = snaps[-(300 // P + 3):]
        st, avg = d.state, d._avg()
        d.step(x, y, z)
        if st == fm.IDLE and d.state == fm.ARMED:
            refs = pick(snaps, t)
        if st == fm.EVAL and d.last_bad_cnt <= d.still_max_bad and refs:
            out.append(min(deg(sum(p * q for p, q in zip(r, avg))) for r in refs))
    return out


def fixed(D):
    def pick(snaps, t):
        c = [a for ts, a in snaps if ts <= t - D]
        return [c[-1]] if c else []
    return pick


def multi(lo, hi):
    return lambda snaps, t: [a for ts, a in snaps if t - hi <= ts <= t - lo]


def evaluate(name, P, pick):
    phases = range(0, P, max(1, P // 8))
    miss = {p: 0.0 for p in POSTS}
    fa = {p: 0.0 for p in POSTS}
    rows = []
    for b, isf, h, s in T:
        per = [run(s, h, P, k, pick) for k in phases]
        al = [a for v in per for a in v]
        for p in POSTS:
            pf = sum(1 for v in per if any(a > p for a in v)) / len(per)
            if isf:
                miss[p] += 1 - pf
            else:
                fa[p] += pf
        if al:
            rows.append((b, min(al), max(al)))
    amax = max((r[2], r[0]) for r in rows if not r[0].startswith("fall"))
    low = sorted((r[1], r[0]) for r in rows if r[0].startswith("fall"))[:3]
    for p in POSTS:
        CSV.append([name, P, p, round(miss[p], 2), round(fa[p], 2), round(amax[0], 1), amax[1][:-4],
                    " ".join("%s:%.1f" % (n[:-4], a) for a, n in low)])
    print("%-24s " % name + "  ".join("%d:%.1f/%.1f" % (p, miss[p], fa[p]) for p in POSTS)
          + "   adl-max %.1f (%s)  falls-low %s" % (amax[0], amax[1][:-4],
                                                  ", ".join("%s %.1f" % (n[:-4], a) for a, n in low)))


print("posture limit: expected misses / false alarms (falls %d, ADL %d)" % (
    sum(t[1] for t in T), sum(not t[1] for t in T)))
for P in (1, 25, 50):
    for D in (50, 100, 150, 200, 250):
        evaluate("fixed P=%d D=%d" % (P, D), P, fixed(D))
for lo, hi in ((50, 200), (50, 250), (100, 200), (100, 250), (100, 300), (150, 300)):
    evaluate("multi P=25 %d..%d" % (lo, hi), 25, multi(lo, hi))
write_csv("ref_strategy.csv", ["strategy", "snapshot_period_samples", "posture_deg", "expected_miss",
          "expected_false_alarm", "adl_max_deg", "adl_max_trial", "lowest_fall_angles"], CSV)
print("(fall_back_P_01 has only 0.65 s before the impact: no snapshots, so the"
      " multi prototype cannot judge it; the hardware treats empty snapshots as 0 and passes it)")

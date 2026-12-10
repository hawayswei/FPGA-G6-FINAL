"""Per-trial statistics for ILA captures (2026-12-10 rewrite).

Quick per-capture check used right after every recording on 12/10
(current model). Usage from the repo root:
    python docs/fall/analysis_1210/scripts/trial_stats.py . data/trials/fall_left_C_01.csv --height 167 --timeline
"""
import argparse, csv, math, os, sys

ap = argparse.ArgumentParser()
ap.add_argument("repo")
ap.add_argument("files", nargs="+")
ap.add_argument("--height", type=int, default=None)
ap.add_argument("--timeline", action="store_true")
a = ap.parse_args()
sys.path.insert(0, os.path.join(a.repo, "tools"))
import fall_model as fm  # noqa: E402


def heights():
    h = {}
    p = os.path.join(a.repo, "data", "trials", "heights.txt")
    for line in open(p, encoding="utf-8"):
        parts = line.strip().split(",")
        if len(parts) >= 2 and parts[1].strip().isdigit():
            h[parts[0].strip()] = int(parts[1])
    return h


def s16(t):
    v = int(t, 16)
    return v - 0x10000 if v >= 0x8000 else v


def load(path):
    rows = list(csv.reader(open(path, newline="")))[2:]
    valid, xyz, flag = [], [], []
    for r in rows:
        if len(r) < 11:
            continue
        valid.append(int(r[3], 16))
        xyz.append((s16(r[4]), s16(r[5]), s16(r[6])))
        flag.append(int(r[10], 16))
    return valid, xyz, flag


def mean(v):
    n = len(v)
    return [sum(p[i] for p in v) / n for i in range(3)] if n else None


def angle(u, w):
    if not u or not w:
        return float("nan")
    d = sum(p * q for p, q in zip(u, w))
    nu = math.sqrt(sum(p * p for p in u)); nw = math.sqrt(sum(q * q for q in w))
    return math.degrees(math.acos(max(-1, min(1, d / (nu * nw)))))


def run_ms(mag, lo, hi, th):
    best = cur = 0
    for v in mag[lo:hi]:
        cur = cur + 1 if v < th else 0
        best = max(best, cur)
    return best * 10


H = heights()
print("%-22s %5s %5s %6s %5s %5s | %4s %4s %4s %4s | %5s | %4s %5s" % (
    "trial", "n", "valid", "peak", "@s", "min", "<.6", "<.7", "<.8", "<.9", "ang", "brd", "table"))
for f in a.files:
    valid, xyz, flag = load(f)
    n = len(xyz)
    mag = [math.sqrt(x * x + y * y + z * z) / 256 for x, y, z in xyz]
    ip = max(range(n), key=mag.__getitem__)
    lo = max(0, ip - 100)
    mn = min(mag[lo:ip + 1])
    runs = [run_ms(mag, lo, ip + 1, t) for t in (0.6, 0.7, 0.8, 0.9)]
    pre = mean(xyz[max(0, ip - 250):max(0, ip - 150)])
    post = mean(xyz[ip + 100:ip + 300])
    ang = angle(pre, post)
    h = a.height or H.get(os.path.basename(f), 170)
    lft, uft, ffm, win = fm.param_lut(fm.MODE_ADULT, h)
    hits = fm.run(xyz, lft_sq=lft, uft_sq=uft, window=win, ff_min_samples=ffm,
                  posture_en=True, posture_dot_max=fm.TOP_POSTURE_DOT_MAX)
    det = fm.FallDetector(lft_sq=lft, uft_sq=uft, window=win, ff_min_samples=ffm,
                          posture_en=False, posture_dot_max=fm.TOP_POSTURE_DOT_MAX)
    hw = []
    for (x, y, z) in xyz:
        st = det.state
        det.step(x, y, z)
        if st == fm.EVAL:
            hw.append("%.1f/bad%d" % (math.degrees(math.acos(max(-1, min(1, det.last_dot / 65536)))), det.last_bad_cnt))
    trunc = (" HWeval " + ",".join(hw)) if hw else " HWeval none"
    trunc += "" if pre and len(xyz[ip + 100:ip + 300]) == 200 else " (pre/post window short)"
    print("%-22s %5d %5d %6.2f %5.2f %5.2f | %4d %4d %4d %4d | %5.1f | %4s %5s%s" % (
        os.path.basename(f)[:22], n, sum(valid), mag[ip], ip / 100, mn, *runs, ang,
        "FALL" if any(flag) else "-", "FALL" if hits else "-", trunc))
    if a.timeline:
        line = []
        for s in range(0, n, 100):
            seg = mag[s:s + 100]
            line.append("%d:%.2f-%.2f" % (s // 100, min(seg), max(seg)))
        print("   timeline " + "  ".join(line))
        if any(flag):
            print("   board flag first at %.2f s" % (flag.index(1) / 100))

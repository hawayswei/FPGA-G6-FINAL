"""Bit-exact Python copy of rtl/fall/fall_detect.v and rtl/fall/fall_thresh_lut.v.

Used by:
  * gen_fall_vectors.py  - makes the test vectors for sim/fall/tb_fall_detect.v
  * analyze_trials.py    - replays recorded trials to see what the FPGA would decide

If you change the Verilog, change this file the same way (and the other way
round), then re-run gen_fall_vectors.py and the testbench.

Units: 1 g = 256 LSB (GY-521 through acl_gy521). Sample rate 100 Hz.
"""

G_LSB = 256          # LSB per g
SAMPLE_HZ = 100

IDLE, ARMED, SETTLE, STILL, EVAL = range(5)
STATE_NAMES = ["IDLE", "ARMED", "SETTLE", "STILL", "EVAL"]

MODE_ADULT, MODE_ELDERLY, MODE_SPORT = 0, 1, 2
MODE_NAMES = {MODE_ADULT: "adult", MODE_ELDERLY: "elderly", MODE_SPORT: "sport"}


def cg_to_sq(cg):
    """Threshold in 0.01 g -> squared LSB value, integer only (half rounds up).
    Floats are avoided on purpose: 2.65 * 256 is 678.3999..., and boundary
    values such as x.5 would round the wrong way."""
    lsb = (cg * G_LSB + 50) // 100
    return lsb * lsb


def g_to_sq(g):
    """Threshold in g -> squared LSB value used by the hardware."""
    return cg_to_sq(int(round(g * 100)))


# Same table as rtl/fall/fall_thresh_lut.v (docs/fall/ArmGuardian_Fall_Detection_LUT.xlsx).
# Height bands: <150, 150-159, 160-169, 170-179, >=180 cm.
LFT_CG = {MODE_ELDERLY: 75, MODE_ADULT: 70, MODE_SPORT: 50}   # elderly 70 -> 75 on 2026-12-13
# 2026-12-13: adult and elderly from the 2 x 5 height-interpolated spreadsheet
# (docs/fall/ArmGuardian_Fall_Detection_LUT_2x5_interp.xlsx); sport = old estimates.
UFT_CG = {  # per band: (elderly, adult, sport), 0.01 g
    0: (145, 160, 320), 1: (150, 165, 335), 2: (155, 170, 350),
    3: (160, 175, 365), 4: (165, 180, 380)}
FF_MIN = {  # per band: (elderly, adult, sport), samples
    0: (3, 4, 9), 1: (3, 4, 10), 2: (4, 5, 10), 3: (4, 5, 11), 4: (5, 6, 12)}
# guardian_top overrides fall_detect POSTURE_DOT_MAX with this value
# and enables the posture check in every mode unless SW1 (easy thresholds)
# is on. 2026-12-09: cos 25 deg (59396), one reference snapshot.
# 2026-12-10: cos 30 deg (56756), compared with every reference snapshot
# 1.0..2.5 s before the free fall (see FallDetector).
TOP_POSTURE_DOT_MAX = 56756


def top_posture_en(mode, easy=False):
    """Same rule as guardian_top: posture check on unless SW1 (easy) is on."""
    return not easy


WINDOW = {  # per band: (elderly, adult, sport), samples; per mode since 2026-12-13
    0: (51, 45, 45), 1: (54, 48, 48), 2: (56, 50, 50), 3: (59, 53, 53), 4: (62, 56, 56)}
_COL = {MODE_ELDERLY: 0, MODE_ADULT: 1, MODE_SPORT: 2}


def height_band(height_cm):
    for band, top in enumerate((150, 160, 170, 180)):
        if height_cm < top:
            return band
    return 4


def param_lut(mode, height_cm):
    """Same table as rtl/fall/fall_thresh_lut.v.
    Returns (lft_sq, uft_sq, ff_min, window). Mode 3 behaves as adult."""
    if mode not in _COL:
        mode = MODE_ADULT
    band, col = height_band(height_cm), _COL[mode]
    return (cg_to_sq(LFT_CG[mode]), cg_to_sq(UFT_CG[band][col]),
            FF_MIN[band][col], WINDOW[band][col])


def mag_sq(x, y, z):
    """Squared magnitude, saturated to 24 bits like the hardware."""
    return min(x * x + y * y + z * z, 0xFFFFFF)


class FallDetector:
    """One call to step() per sample. Returns True on the sample where the
    hardware would pulse fall_o."""

    def __init__(self, lft_sq=154 * 154, uft_sq=768 * 768, window=53, posture_en=False,
                 ff_min_samples=9, settle_samples=100, still_samples=200,
                 still_max_bad=30, still_lo_sq=42025, still_hi_sq=94249,
                 posture_dot_max=46341, snap_period=25, ref_skip=4, nref=6,
                 avg_shift=5):
        self.lft_sq, self.uft_sq, self.window = lft_sq, uft_sq, window
        self.posture_en = posture_en
        self.ff_min_samples = ff_min_samples
        self.settle_samples = settle_samples
        self.still_samples = still_samples
        self.still_max_bad = still_max_bad
        self.still_lo_sq, self.still_hi_sq = still_lo_sq, still_hi_sq
        self.posture_dot_max = posture_dot_max
        self.snap_period, self.ref_skip, self.nref = snap_period, ref_skip, nref
        self.avg_shift = avg_shift
        self.reset()

    def reset(self):
        self.state = IDLE
        self.ff_cnt = self.win_cnt = self.cnt = self.bad_cnt = self.snap_cnt = 0
        self.acc = [0, 0, 0]
        # gravity snapshots, newest first; only taken while IDLE
        self.snaps = [[0, 0, 0] for _ in range(self.ref_skip + self.nref)]
        self.last_mag_sq = 0
        self.last_bad_cnt = 0
        self.last_dot = 0

    def _avg(self):
        # Python >> on negative integers is an arithmetic shift, like Verilog >>>
        return [a >> self.avg_shift for a in self.acc]

    def step(self, x, y, z):
        m = mag_sq(x, y, z)
        self.last_mag_sq = m
        low, high = m < self.lft_sq, m > self.uft_sq
        moving = m < self.still_lo_sq or m > self.still_hi_sq
        avg = self._avg()                      # value before this sample's update
        fall = False

        if self.state == IDLE:
            if self.snap_cnt == self.snap_period - 1:
                self.snap_cnt = 0
                self.snaps = [list(avg)] + self.snaps[:-1]
            else:
                self.snap_cnt += 1
            if low:
                if self.ff_cnt + 1 >= self.ff_min_samples:
                    self.state = ARMED
                    self.win_cnt = self.window
                    self.ff_cnt = 0
                else:
                    self.ff_cnt += 1
            else:
                self.ff_cnt = 0
        elif self.state == ARMED:
            if high:
                self.state, self.cnt = SETTLE, self.settle_samples
            elif low:
                self.win_cnt = self.window
            elif self.win_cnt == 0:
                self.state = IDLE
            else:
                self.win_cnt -= 1
        elif self.state == SETTLE:
            if self.cnt <= 1:
                self.state, self.cnt, self.bad_cnt = STILL, self.still_samples, 0
            else:
                self.cnt -= 1
        elif self.state == STILL:
            if moving and self.bad_cnt != 0xFFFF:
                self.bad_cnt += 1
            if self.cnt <= 1:
                self.state = EVAL
            else:
                self.cnt -= 1
        elif self.state == EVAL:
            # largest dot = smallest angle to any posture 1.0..2.5 s before the fall
            dot = max(sum(r * a for r, a in zip(ref, avg))
                      for ref in self.snaps[self.ref_skip:])
            self.last_dot, self.last_bad_cnt = dot, self.bad_cnt
            if self.bad_cnt <= self.still_max_bad and (not self.posture_en or dot < self.posture_dot_max):
                fall = True
            self.state = IDLE
            self.snap_cnt = 0

        # gravity low-pass update (same clock edge as the FSM step in hardware)
        for i, v in enumerate((x, y, z)):
            self.acc[i] = self.acc[i] + v - avg[i]
        return fall


def run(samples, **kwargs):
    """Run a whole recording. samples = iterable of (x, y, z).
    Returns the list of sample indices where a fall was reported."""
    det = FallDetector(**kwargs)
    return [i for i, (x, y, z) in enumerate(samples) if det.step(x, y, z)]

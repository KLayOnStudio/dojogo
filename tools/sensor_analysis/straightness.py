# Swing straightness from a session motion export (dojogo_motion_*.csv, DEBUG button on the report).
# Usage: /usr/local/bin/python3 tools/sensor_analysis/straightness.py <file.csv>
#
# Per swing (a burst of rotation), gyro rotated into the world frame with the phone's
# attitude (CoreMotion: z = up), then the swing's main rotation axis by PCA:
#   tilt     axis angle from horizontal (°)        → diagonal swing
#   heading  axis direction vs the session median (°) → swinging across the centre
#   twist    % of rotation NOT about the main axis   → twist / wobble
import sys, numpy as np, csv
from scipy.spatial.transform import Rotation as Rot

rows = [r for r in csv.reader(l for l in open(sys.argv[1]) if not l.startswith('#'))]
h = rows[0]; d = np.array([[float(x) for x in r] for r in rows[1:]])
col = {k: i for i, k in enumerate(h)}
t = (d[:, col['ts_ns']] - d[0, col['ts_ns']]) / 1e9
g = d[:, [col['gx'], col['gy'], col['gz']]]
q = d[:, [col['qx'], col['qy'], col['qz'], col['qw']]]
gw = Rot.from_quat(q).apply(g)                       # rad/s, world frame
w = np.linalg.norm(gw, axis=1)
dt = np.median(np.diff(t))
print(f"{len(t)} samples, {t[-1]:.1f} s, {1/dt:.0f} Hz, max |w| {np.degrees(w.max()):.0f} °/s")

k = max(1, int(0.05 / dt)); ws = np.convolve(w, np.ones(k) / k, 'same')
on = ws > 1.5
idx = np.where(on)[0]
bursts = []
if len(idx):
    s = idx[0]; p = idx[0]
    for i in idx[1:]:
        if t[i] - t[p] > 0.25:
            bursts.append((s, p)); s = i
        p = i
    bursts.append((s, p))
bursts = [(a, b) for a, b in bursts if t[b] - t[a] > 0.3]

res = []
for a, b in bursts:
    W = gw[a:b + 1]
    C = (W.T @ W) / len(W)
    lam, vec = np.linalg.eigh(C)
    axis = vec[:, -1]
    if axis[1] < 0 if abs(axis[1]) > abs(axis[0]) else axis[0] < 0:
        axis = -axis
    tilt = np.degrees(np.arcsin(min(1, abs(axis[2]))))
    head = np.degrees(np.arctan2(axis[1], axis[0]))
    twist = 100 * (1 - lam[-1] / lam.sum())
    peak = np.degrees(w[a:b + 1].max())
    res.append((t[a], t[b] - t[a], peak, tilt, head, twist))
res = np.array(res)
# heading relative to the session median (axis is sign-free: wrap to ±90°)
med = np.median(res[:, 4])
rel = (res[:, 4] - med + 90) % 180 - 90
print(f"{len(res)} swings\n  #   time   dur  peak°/s  tilt°  heading°  twist%")
for i, (r, hr) in enumerate(zip(res, rel)):
    gap = "" if i == 0 else ("  ── pause %.1fs" % (r[0] - res[i - 1][0] - res[i - 1][1]) if r[0] - res[i - 1][0] - res[i - 1][1] > 2 else "")
    print(f"{i + 1:3d} {r[0]:6.1f} {r[1]:5.2f} {r[2]:7.0f} {r[3]:6.1f} {hr:8.1f} {r[5]:7.1f}{gap}")

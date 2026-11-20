# Trajectory reconstruction from a raw two-sensor recording (firmware/test_data).
#
# Usage: /usr/local/bin/python3 tools/sensor_analysis/trajectory.py <recording.csv> [--tip 0.30] [--cal <calibration.csv>]
#   --cal: take the accelerometer calibration from another recording (e.g. an earlier
#          6-face recording with the sensors still powered on), instead of this one.
#
# Steps
#   1. Align the tsuka clock onto the tsuba clock (|w| cross-correlation, as windows.py).
#   2. Calibrate each accelerometer (per-axis bias + scale) from still periods in
#      different orientations (e.g. the 6-face step). Gyro bias from still periods.
#   3. Cut the recording into MOVES between still periods.
#   4. Orientation: integrate the gyro; at every still period, correct the tilt
#      with gravity (heading is kept).
#   5. Position, per move, with a zero-velocity update: velocity is zero at both
#      ends, so the leftover velocity at the end is drift and is removed linearly.
#      Done three ways:
#        tsuba-only  : the tsuba sensor alone (one-sensor baseline)
#        tsuka-only  : the tsuka sensor alone, moved to the tsuba point by geometry
#        fused       : both sensors averaged at the tsuba point
#      tsuba-only vs tsuka-only disagreement = an error estimate with no ground truth.
#   6. Fixed-pivot fit per move: the board point that stays still in the world
#      (e.g. the end you pressed against a fixed point). If a fixed pivot explains
#      the motion well, the path from rotation alone is drawn too (no drift).
#   7. Plots per move: top view and side view of the tsuba point, the tsuka point
#      and a virtual tip (--tip metres beyond the tsuba, away from the tsuka).
#
# Output: prints a table per move and saves PNGs next to the CSV in plots/<name>/.

import sys, os, argparse
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from scipy.signal import savgol_filter
from scipy.optimize import least_squares
from scipy.spatial.transform import Rotation as Rot
from load import load

G = 9.80665
DT = 0.005  # 200 Hz grid


def skew(v):
    return np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])


def kabsch(P, Q):
    U, S, Vt = np.linalg.svd(P.T @ Q)
    d = np.sign(np.linalg.det(Vt.T @ U.T))
    return Vt.T @ np.diag([1, 1, d]) @ U.T


# ---------------------------------------------------------------- loading + alignment

def aligned_streams(path):
    D = load(path)
    A, K = D['tsuba'], D.get('tsuka')
    lat = lambda s: np.percentile(s['arr'] / 1e3 - s['t'], 0.5)
    pa = A['t'] + lat(A)
    tu = np.arange(pa[0], pa[-1], DT * 1e6)
    interp = lambda tq, ts, X: np.c_[[np.interp(tq, ts, X[:, i]) for i in range(3)]].T
    out = dict(t=(tu - tu[0]) / 1e6,
               gA=interp(tu, pa, A['g']) * np.pi / 180, aA=interp(tu, pa, A['acc']))
    if K is None:
        return out
    pk = K['t'] + lat(K)
    # global lag by |w|, then drift by 10 s blocks
    wA = np.linalg.norm(out['gA'], axis=1)
    def best_lag(m, center=0.0, span=60e3, step=100.0):
        lags = center + np.arange(-span, span + step, step)
        y = wA[m] - wA[m].mean()
        sc = []
        for L in lags:
            yy = np.linalg.norm(interp(tu[m] + L, pk, K['g']), axis=1)
            yy = yy - yy.mean()
            sc.append((y * yy).sum() / (np.sqrt((y * y).sum() * (yy * yy).sum()) + 1e-12))
        sc = np.array(sc); i = sc.argmax()
        if 0 < i < len(sc) - 1:
            a, b, c = sc[i - 1], sc[i], sc[i + 1]
            den = a - 2 * b + c
            return lags[i] + (0.5 * (a - c) / den * step if den else 0), sc[i]
        return lags[i], sc[i]
    L0, _ = best_lag(np.ones(len(tu), bool))
    pts = []
    for s0 in np.arange(tu[0], tu[-1] - 5e6, 5e6):
        m = (tu >= s0) & (tu < s0 + 10e6)
        if wA[m].std() < 0.5:  # needs motion (rad/s)
            continue
        L, s = best_lag(m, L0, 5e3, 50.0)
        if s > 0.97:
            pts.append((tu[m].mean(), L))
    if len(pts) >= 2:
        p = np.polyfit([x for x, _ in pts], [y for _, y in pts], 1)
        lag = np.polyval(p, tu)
    else:
        lag = np.full(len(tu), L0)
    gK = interp(tu + lag, pk, K['g']) * np.pi / 180
    aK = interp(tu + lag, pk, K['acc'])
    R = kabsch(out['gA'], gK)            # gK ≈ R gA  → tsuka frame = R · tsuba frame
    out.update(gK=gK @ R, aK=aK @ R, R_KA=R, lag_ms=lag.mean() / 1e3)
    return out


# ---------------------------------------------------------------- still periods + calibration

def still_mask(g, a, w_thr=np.radians(8), a_thr=0.05, a_std_max=0.015, min_s=0.4, ref=1.0):
    """Still = little rotation, |a| near `ref` g, little local variation, for min_s seconds.
    Hand-held stillness (touching the board) has a_std ~0.01 g, so 0.015 is allowed."""
    w = np.linalg.norm(g, axis=1)
    an = np.linalg.norm(a, axis=1)
    k = 41  # 0.2 s local variability
    pad = lambda x: np.convolve(x, np.ones(k) / k, mode='same')
    # Local variation of the acceleration VECTOR, not just its size: a sideways
    # slide barely changes |a| (1 g down + 0.1 g sideways ≈ 1.005 g) but does move the vector.
    a_std = np.sqrt(sum(np.maximum(pad(a[:, i] ** 2) - pad(a[:, i]) ** 2, 0) for i in range(3)))
    m = (pad(w) < w_thr) & (np.abs(an - ref) < a_thr) & (a_std < a_std_max)
    # keep runs >= min_s
    out = np.zeros_like(m)
    idx = np.where(m)[0]
    if len(idx):
        runs = np.split(idx, np.where(np.diff(idx) > 1)[0] + 1)
        for r in runs:
            if len(r) * DT >= min_s:
                out[r] = True
    return out


def runs_of(mask):
    idx = np.where(mask)[0]
    if not len(idx):
        return []
    return [(r[0], r[-1]) for r in np.split(idx, np.where(np.diff(idx) > 1)[0] + 1)]


def calibrate_accel(a, still):
    """Per-axis bias + scale so still readings have |a| = 1 g. Needs several orientations."""
    means = np.array([a[s:e + 1].mean(0) for s, e in runs_of(still)])
    if len(means) == 0:
        return np.zeros(3), np.ones(3), 0
    dirs = means / np.linalg.norm(means, axis=1, keepdims=True)
    # how many clearly different orientations (> 30° apart)
    distinct = []
    for d in dirs:
        if all(np.degrees(np.arccos(np.clip(d @ e, -1, 1))) > 30 for e in distinct):
            distinct.append(d)
    if len(distinct) >= 4:
        f = lambda p: np.linalg.norm((means - p[:3]) * p[3:], axis=1) - 1
        sol = least_squares(f, np.r_[np.zeros(3), np.ones(3)])
        return sol.x[:3], sol.x[3:], len(distinct)
    # too few orientations: only a common scale
    s = 1 / np.median(np.linalg.norm(means, axis=1))
    return np.zeros(3), np.full(3, s), len(distinct)


def gyro_bias(g, still):
    """Gyro bias per sample: linear interpolation between still-period means."""
    rs = runs_of(still)
    if not rs:
        return np.zeros_like(g)
    centers = np.array([(s + e) / 2 for s, e in rs])
    vals = np.array([g[s:e + 1].mean(0) for s, e in rs])
    idx = np.arange(len(g))
    return np.c_[[np.interp(idx, centers, vals[:, i]) for i in range(3)]].T


# ---------------------------------------------------------------- orientation

def orientation(g, a, still):
    """World←body rotations. z = up. Gyro integration, tilt reset at still periods."""
    n = len(g)
    Rs = [None] * n
    def tilt_from(f):
        # rotation that maps measured specific force (up at rest) to +z
        f = f / np.linalg.norm(f)
        v = np.cross(f, [0, 0, 1]); s = np.linalg.norm(v); c = f[2]
        if s < 1e-9:
            return Rot.identity() if c > 0 else Rot.from_rotvec([np.pi, 0, 0])
        return Rot.from_rotvec(v / s * np.arctan2(s, c))
    first = np.argmax(still) if still.any() else 0
    R = tilt_from(a[max(first, 0):max(first, 0) + 40].mean(0))
    for k in range(n):
        if k > 0:
            R = R * Rot.from_rotvec(g[k - 1] * DT)
        if still[k]:
            # tilt correction only (keeps heading): rotate so R·f points up
            up = R.apply(a[k] / np.linalg.norm(a[k]))
            v = np.cross(up, [0, 0, 1]); s = np.linalg.norm(v)
            if s > 1e-9:
                R = Rot.from_rotvec(v / s * np.arctan2(s, up[2]) * 0.05) * R  # gentle
        Rs[k] = R
    return Rot.concatenate(Rs)


# ---------------------------------------------------------------- position per move

def integrate_moves(t, acc_world, moves):
    """acc_world: linear acceleration (m/s²), world frame. ZUPT at both ends of each move."""
    p = np.zeros((len(t), 3))
    pos = np.zeros(3)
    last = 0
    for s, e in moves:
        p[last:s] = pos
        a = acc_world[s:e + 1]
        v = np.cumsum(a, axis=0) * DT
        ramp = np.linspace(0, 1, len(v))[:, None]
        v = v - ramp * v[-1]                     # velocity zero at both ends
        seg = pos + np.cumsum(v, axis=0) * DT
        p[s:e + 1] = seg
        pos = seg[-1]
        last = e + 1
    p[last:] = pos
    return p


def fixed_pivot(a_lin_body, w, alpha):
    """Body point c whose world acceleration is ~0 over the move: a + α×c + ω×(ω×c) = 0."""
    M = np.array([skew(al) + skew(ww) @ skew(ww) for al, ww in zip(alpha, w)])
    X = M.reshape(-1, 3)
    y = -a_lin_body.reshape(-1)
    c, *_ = np.linalg.lstsq(X, y, rcond=None)
    resid = y - X @ c
    explained = 1 - np.var(resid) / (np.var(y) + 1e-12)
    return c, explained


# ---------------------------------------------------------------- main

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('csv')
    ap.add_argument('--tip', type=float, default=0.30, help='virtual tip distance beyond the tsuba (m)')
    ap.add_argument('--cal', help='recording to take the accelerometer calibration from')
    args = ap.parse_args()

    S = aligned_streams(args.csv)
    t = S['t']
    two = 'gK' in S
    print(f"{os.path.basename(args.csv)}: {t[-1]:.1f} s, two sensors: {two}"
          + (f", tsuka lag {S['lag_ms']:+.2f} ms" if two else ""))

    # Pass 1 (loose, uncalibrated): the calibration faces. Before calibration a face
    # can read 0.95–1.05 g, so allow ±0.1 g and require ≥0.8 s.
    C = aligned_streams(args.cal) if args.cal else S
    if args.cal:
        print(f"calibration from {os.path.basename(args.cal)}")
    still_cal = still_mask(C['gA'], C['aA'], a_thr=0.1, a_std_max=0.03, min_s=0.8)
    bA, sA, nA = calibrate_accel(C['aA'], still_cal)
    aA = (S['aA'] - bA) * sA * G
    print(f"calibration tsuba: {nA} orientations, bias {np.round(bA * G, 3)} m/s², scale {np.round(sA, 4)}")
    if two:
        bK, sK, nK = calibrate_accel(C['aK'], still_cal)
        aK = (S['aK'] - bK) * sK * G
        print(f"calibration tsuka: {nK} orientations, bias {np.round(bK * G, 3)} m/s², scale {np.round(sK, 4)}")
        if min(nA, nK) < 4:
            print("  (fewer than 4 still orientations: only a common scale was fitted; do the 6-face step)")

    # Pass 2 (calibrated): still moments between moves, |a| within 0.03 g of 1 g
    still = still_mask(S['gA'], aA / G, a_thr=0.03, min_s=0.3)
    if two:
        still &= still_mask(S['gK'], aK / G, a_thr=0.03, min_s=0.3)

    gA = S['gA'] - gyro_bias(S['gA'], still)
    if two:
        gK = S['gK'] - gyro_bias(S['gK'], still)
        g = (gA + gK) / 2
    else:
        g = gA

    stills = runs_of(still)
    moves = [(stills[i][1] + 1, stills[i + 1][0] - 1) for i in range(len(stills) - 1)
             if (stills[i + 1][0] - stills[i][1]) * DT > 0.25]
    print(f"still periods: {len(stills)}, moves: {len(moves)}")
    if not moves:
        print("No moves between still periods. Record with 2–3 s of stillness before and after each move.")
        return

    Rwb = orientation(g, aA / G, still)
    gw = np.array([0, 0, G])
    alpha = savgol_filter(g, 15, 3, deriv=1, delta=DT, axis=0)

    # lever arm tsuba→tsuka (body), from the acceleration difference (as in the 5 cm check)
    if two:
        moving = np.linalg.norm(g, axis=1) > 1.0
        M = np.array([skew(al) + skew(ww) @ skew(ww) for al, ww in zip(alpha[moving], g[moving])])
        X = np.concatenate([M.reshape(-1, 3), np.tile(np.eye(3), (moving.sum(), 1))], axis=1)
        sol = np.linalg.lstsq(X, (aK - aA)[moving].reshape(-1), rcond=None)[0]
        r = sol[:3]
        print(f"tsuba→tsuka lever from data: {np.round(r * 100, 2)} cm (|r| = {np.linalg.norm(r) * 100:.2f} cm)")
        axis = -r / np.linalg.norm(r)            # virtual tip: beyond the tsuba, away from the tsuka
    else:
        r = np.zeros(3)
        axis = np.array([-1.0, 0, 0])
    tip_b = axis * args.tip

    lin = lambda a_body: Rwb.apply(a_body) - gw   # world linear acceleration
    # acceleration of the tsuba point measured by the tsuka sensor
    MA = np.einsum('nij,j->ni', np.array([skew(al) + skew(ww) @ skew(ww) for al, ww in zip(alpha, g)]), r)
    pA = integrate_moves(t, lin(aA), moves)
    if two:
        pK2A = integrate_moves(t, lin(aK - MA), moves)
        pF = integrate_moves(t, lin((aA + aK - MA) / 2), moves)

    # ------------------------------------------------ per move report + plots
    import matplotlib
    matplotlib.use('Agg')
    import matplotlib.pyplot as plt
    outdir = os.path.join(os.path.dirname(os.path.abspath(args.csv)), 'plots',
                          os.path.splitext(os.path.basename(args.csv))[0])
    os.makedirs(outdir, exist_ok=True)

    print(f"\n{'move':>4} {'time s':>11} {'dur':>5} {'tsuba-only':>22} {'fused':>22} {'1 vs 2 diff':>11} {'pivot (cm, board)':>24}")
    for i, (s, e) in enumerate(moves):
        seg = slice(s, e + 1)
        dA = pA[e] - pA[s]
        line = f"{i + 1:>4} {t[s]:5.1f}-{t[e]:5.1f} {t[e] - t[s]:5.1f} {fmt(dA):>22}"
        if two:
            dF = pF[e] - pF[s]
            gap = np.max(np.linalg.norm((pA[seg] - pA[s]) - (pK2A[seg] - pK2A[s]), axis=1))
            line += f" {fmt(dF):>22} {gap * 100:9.1f}cm"
        a_lin_body = Rwb[seg].inv().apply(lin(aA)[seg])
        c, expl = fixed_pivot(a_lin_body, g[seg], alpha[seg])
        line += f"   {np.round(c * 100, 1)} fit {expl:.2f}"
        print(line)

        fig, ax = plt.subplots(1, 2, figsize=(11, 5))
        for k, (u, v, name) in enumerate(((0, 1, 'top view (x, y)'), (0, 2, 'side view (x, z)'))):
            P = pF if two else pA
            tipw = P[seg] + Rwb[seg].apply(tip_b)
            ax[k].plot(*(P[seg] - P[s])[:, [u, v]].T * 100, color='#7a9a01', lw=2, label='tsuba point (fused)' if two else 'tsuba point')
            ax[k].plot(*(tipw - P[s])[:, [u, v]].T * 100, color='#d1495b', lw=1.5, label=f'virtual tip ({args.tip * 100:.0f} cm)')
            if two:
                kw = P[seg] + Rwb[seg].apply(r)
                ax[k].plot(*(kw - P[s])[:, [u, v]].T * 100, color='#2e86ab', lw=1.2, label='tsuka point')
                ax[k].plot(*(pA[seg] - pA[s])[:, [u, v]].T * 100, color='#7a9a01', lw=1, ls='--', label='tsuba-only')
                ax[k].plot(*(pK2A[seg] - pK2A[s])[:, [u, v]].T * 100, color='#2e86ab', lw=1, ls='--', label='tsuka-only')
            # board drawn every 0.1 s
            for j in range(s, e + 1, 20):
                ends = np.array([P[j] + Rwb[j].apply(tip_b), P[j] + Rwb[j].apply(r)]) - P[s]
                ax[k].plot(*ends[:, [u, v]].T * 100, color='grey', lw=0.6, alpha=0.5)
            ax[k].set_title(f'move {i + 1}: {name}')
            ax[k].set_xlabel('cm'); ax[k].set_ylabel('cm'); ax[k].axis('equal'); ax[k].grid(alpha=0.3)
        ax[0].legend(fontsize=8)
        fig.tight_layout()
        fig.savefig(os.path.join(outdir, f'move_{i + 1:02d}.png'), dpi=110)
        plt.close(fig)
    print(f"\nplots: {outdir}")
    print("displacements are end − start of each move: (x, y, z) cm, z = up. "
          "'1 vs 2 diff' = largest gap between the tsuba-only and tsuka-only paths (an error estimate).")


def fmt(d):
    return f"({d[0] * 100:5.1f},{d[1] * 100:5.1f},{d[2] * 100:5.1f})"


if __name__ == '__main__':
    main()

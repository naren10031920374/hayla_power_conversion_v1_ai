"""Step 1 of the noise work: how much sensor error can version A take?

The trained network is NOT changed and Simulink is NOT run. Errors are added to
the 12 readings the network sees, on the 100 in-range validation settings, and
the source-current gap its answer would leave is estimated with the same
Simulink-measured sensitivities used for the clean results.

Two kinds of error, always tested separately:
  fixed   each physical sensor reads wrong by a constant percent of its reading
          (drawn once per sensor set, uniform in +/- the bound). Averaging does
          not remove it.
  jitter  random error left on the averaged reading (Gaussian, new every time).

Three ways for the network to get the injection actually applied:
  two       voltage after minus voltage before, from two separate ~800 V sensors
  zeroed    the same, but the difference read with the converter at zero is
            stored first and subtracted from later readings
  command   the injection the controller asked for (no sensor at all)

Run (from this folder):
    python noise_sweep_version_a.py
    python noise_sweep_version_a.py --phil "<path to Phil's Rigol T1 Screen Data.csv>"
"""
import argparse
import json
import os

import numpy as np

import three_bus_data as D

HERE = os.path.dirname(os.path.abspath(__file__))
N_SETS = 500                       # random sensor sets (or jitter draws) per level
CLIP_V = 5.0                       # converter range
FIXED_LEVELS = [0.001, 0.002, 0.005, 0.01, 0.02, 0.05, 0.1, 0.2, 0.5]   # percent
JITTER_V = [0.001, 0.003, 0.01, 0.03, 0.06, 0.1, 0.3, 1.0, 4.0]         # volts
JITTER_A = [0.01, 0.03, 0.05, 0.1, 0.27, 0.5, 1.0, 1.6, 3.0]            # amps
GROUPS = ['load', 'line', 'voltage', 'all']
MODES = ['two', 'zeroed', 'command']


def load_net(path):
    with open(path) as f:
        m = json.load(f)
    assert m['variant'] == 'diff'
    layers = [(np.array(l['W']), np.array(l['b'])) for l in m['layers']]
    xm, xs, ym, ys = (np.array(m[k]) for k in ('x_mean', 'x_std', 'y_mean', 'y_std'))

    def predict(X):
        a = (X - xm) / xs
        for i, (W, b) in enumerate(layers):
            a = a @ W + b
            if i < len(layers) - 1:
                a = np.maximum(a, 0.0)
        return a * ys + ym
    return predict


class Bench:
    def __init__(self, data_dir, weights):
        clean_rows, _ = D.clean(D.read_dir(os.path.join(data_dir, 'train')))
        _, val = D.split_settings(clean_rows, 100, seed=0)
        self.sens = D.sensitivities(val)
        self.val = val
        # step 1 of the closed loop: every setting read with zero injection
        r0 = val[val.run_id == 'R0'].sort_values('setting_id').reset_index(drop=True)
        self.r0 = r0
        self.load = r0[D.LOAD].to_numpy(float)
        self.line = r0[D.TIE].to_numpy(float)
        self.vb = r0[D.VBUS].to_numpy(float)
        self.vt = r0[D.VT].to_numpy(float)
        self.cmd = r0[['cmd_A', 'cmd_B', 'cmd_C']].to_numpy(float)
        self.i0 = np.array([self.sens[s][0] for s in r0.setting_id])
        self.d1 = np.array([self.sens[s][1] for s in r0.setting_id])
        self.d2 = np.array([self.sens[s][2] for s in r0.setting_id])
        self.predict = load_net(weights)
        self.no_injection_gap = float(r0.spread_A.mean())

    def gap(self, q):
        """Estimated source-current gap (A) for injections q = [qA, qB] per setting."""
        q = np.clip(q, -CLIP_V, CLIP_V)
        i = self.i0 + q[..., 0:1] * self.d1 + (q[..., 0:1] + q[..., 1:2]) * self.d2
        return i.max(-1) - i.min(-1)

    def run(self, mode, group, kind, level, seed=0):
        """kind: 'fixed' (level in percent), 'jitter_v' (volts), 'jitter_a' (amps)
        or 'clean'. Returns gaps, shape (N_SETS, settings)."""
        rng = np.random.default_rng(seed)
        n = len(self.r0)
        parts = {'load': self.load, 'line': self.line, 'vb': self.vb, 'vt': self.vt}
        hit = {'load': ['load'], 'line': ['line'], 'voltage': ['vb', 'vt'],
               'all': ['load', 'line', 'vb', 'vt'], 'none': []}[group]
        m = {}
        gain = {}
        for name, true in parts.items():
            # draw for every sensor every time, so levels and groups are compared
            # on the same sensor sets
            u = rng.uniform(-1, 1, (N_SETS, 1, 3))
            z = rng.standard_normal((N_SETS, n, 3))
            val = np.broadcast_to(true, (N_SETS, n, 3))
            g = np.zeros((N_SETS, 1, 3))
            if name in hit:
                if kind == 'fixed':
                    g = u * level / 100.0
                    val = val * (1 + g)
                elif kind == 'jitter_v' and name in ('vb', 'vt'):
                    val = val + level * z
                elif kind == 'jitter_a' and name in ('load', 'line'):
                    val = val + level * z
            m[name], gain[name] = val, g
        if mode == 'command':
            diff = np.broadcast_to(self.cmd, (N_SETS, n, 3))
        else:
            diff = m['vt'] - m['vb']
            if mode == 'zeroed':
                # stored once, with the converter at zero, at a typical bus voltage
                v0 = self.vb.mean(0)
                diff = diff - v0 * (gain['vt'] - gain['vb'])
        X = np.concatenate([m['load'], m['line'], m['vb'], diff], axis=-1)
        return self.gap(self.predict(X))


def summary(g):
    return {'mean': float(g.mean()), 'p95': float(np.percentile(g, 95)), 'max': float(g.max())}


def phil_jitter(path):
    """Jitter in Phil's recording, raw and after a 50 ms average (100 readings),
    over stretches where the command did not change. CH3 = current probe
    (1.25 A per volt, Phil's figure), CH4 = injection voltage probe."""
    d = np.loadtxt(path, delimiter=',', skiprows=1)
    t = -117 + np.arange(len(d)) * 0.0005          # the file's time column is rounded
    print("\nPhil's recording: std of single readings -> std of 50 ms averages")
    for name, t0, t1 in [('idle before', -116, -97), ('100% duty', -85, -77),
                         ('0% duty', -73, -66), ('idle after', -16, -2)]:
        pick = d[(t >= t0) & (t <= t1)]
        for unit, y in (('A', pick[:, 3] * 1.25), ('V', pick[:, 4])):
            avg = y[:len(y) // 100 * 100].reshape(-1, 100).mean(1)
            print(f'  {name:12s} {y.std():.3f} {unit} -> {avg.std():.3f} {unit}')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--data', default=os.path.join(HERE, '..', 'data', 'three_bus_v0_6'))
    ap.add_argument('--weights', default=os.path.join(HERE, 'weights', 'nn_weights_version_a.json'))
    ap.add_argument('--out', default=os.path.join(HERE, 'results', 'noise'))
    ap.add_argument('--phil', help="Phil's Rigol screen-data CSV (optional)")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    b = Bench(a.data, a.weights)

    res = {'settings': len(b.r0), 'sensor_sets': N_SETS,
           'no_injection_gap_mean_A': b.no_injection_gap,
           'clean': {md: summary(b.run(md, 'none', 'clean', 0)) for md in MODES},
           'fixed_percent': {}, 'jitter_volts': {}, 'jitter_amps': {}}
    for md in MODES:
        res['fixed_percent'][md] = {
            gr: {str(l): summary(b.run(md, gr, 'fixed', l)) for l in FIXED_LEVELS} for gr in GROUPS}
        res['jitter_volts'][md] = {str(l): summary(b.run(md, 'voltage', 'jitter_v', l)) for l in JITTER_V}
        res['jitter_amps'][md] = {
            gr: {str(l): summary(b.run(md, gr, 'jitter_a', l)) for l in JITTER_A}
            for gr in ('load', 'line')}
    with open(os.path.join(a.out, 'noise_sweep_results.json'), 'w') as f:
        json.dump(res, f, indent=1)

    print(f"settings {res['settings']}, no-injection gap {b.no_injection_gap:.3f} A")
    for md in MODES:
        print(f"\n=== injection from: {md}   clean gap {res['clean'][md]['mean']:.4f} A")
        print('fixed error %   ' + ''.join(f'{g:>10s}' for g in GROUPS) + '   (mean gap, A)')
        for l in FIXED_LEVELS:
            print(f'{l:<16}' + ''.join(f"{res['fixed_percent'][md][g][str(l)]['mean']:10.3f}" for g in GROUPS))
        print('voltage jitter V: ' + ', '.join(f"{l}: {res['jitter_volts'][md][str(l)]['mean']:.3f}" for l in JITTER_V))
        for gr in ('load', 'line'):
            print(f'{gr} jitter A: ' + ', '.join(f"{l}: {res['jitter_amps'][md][gr][str(l)]['mean']:.3f}" for l in JITTER_A))

    plot(res, a.out)
    if a.phil:
        phil_jitter(a.phil)


def plot(res, out):
    import matplotlib
    matplotlib.use('Agg')
    import matplotlib.pyplot as plt

    ink, sub, grid = '#191919', '#666666', '#e6e6e6'
    col = ['#257de0', '#f47230', '#00b894']
    plt.rcParams.update({'font.size': 11, 'text.color': ink, 'axes.labelcolor': sub,
                         'xtick.color': sub, 'ytick.color': sub, 'axes.edgecolor': '#bbbbbb'})
    fig, ax = plt.subplots(1, 2, figsize=(12.5, 5.2), sharey=True)
    nothing = res['no_injection_gap_mean_A']

    series = [('two', 'two 800 V sensors (today)'), ('zeroed', 'two sensors, zeroed first'),
              ('command', 'use the commanded value (dashed)')]
    for k, (md, label) in enumerate(series):
        y = [res['fixed_percent'][md]['all'][str(l)]['mean'] for l in FIXED_LEVELS]
        ax[0].plot(FIXED_LEVELS, y, color=col[k], lw=2, marker='o',
                   ms=[6, 9, 5][k], ls='--' if md == 'command' else '-', label=label)
    ax[0].set_title('Fixed error on every sensor\nby how the network gets the injection', fontsize=12, loc='left')
    ax[0].set_xlabel('sensor error, percent of reading')
    ax[0].set_ylabel('gap between source currents (A)')

    names = [('load', 'load currents'), ('line', 'line currents'), ('voltage', 'bus voltages')]
    for k, (gr, label) in enumerate(names):
        y = [res['fixed_percent']['command'][gr][str(l)]['mean'] for l in FIXED_LEVELS]
        ax[1].plot(FIXED_LEVELS, y, color=col[k], lw=2, marker=['s', '^', 'D'][k], ms=6, label=label)
    ax[1].set_title('Which sensors matter\n(one group wrong at a time, commanded value used)', fontsize=12, loc='left')
    ax[1].set_xlabel('sensor error, percent of reading')

    for x in ax:
        x.set_xscale('log')
        x.set_yscale('log')
        x.set_ylim(0.002, 60)
        x.set_xticks([0.001, 0.01, 0.1, 0.5], ['0.001%', '0.01%', '0.1%', '0.5%'])
        x.grid(True, which='major', color=grid, lw=0.8)
        x.set_axisbelow(True)
        x.spines[['top', 'right']].set_visible(False)
        x.axhline(nothing, color=sub, lw=1.2, ls='--')
        x.text(0.001, nothing * 1.18, f'no injection at all: {nothing:.1f} A', color=sub, fontsize=10)
        x.axvline(0.5, color=sub, lw=1, ls=':')
        x.text(0.47, 0.0026, "Don's 0.5%", color=sub, fontsize=10, ha='right')
        x.legend(frameon=False, loc='upper left', fontsize=10)
    fig.text(0.01, 0.005, 'Version A, 100 in-range settings, first step. Mean of 500 random sensor sets. '
             'Offline estimate, not a Simulink run.',
             color=sub, fontsize=9)
    fig.tight_layout(rect=(0, 0.03, 1, 1))
    fig.savefig(os.path.join(out, 'noise_sweep_version_a.png'), dpi=160, facecolor='white')


if __name__ == '__main__':
    main()

"""Step 5 of the noise work: how much error on the CURRENT sensors can the network take?

Step 4 showed that, with the voltage sensors as assumed (0.5 % fixed + 0.1 V jitter),
almost all of the remaining gap (about 0.02 A) comes from the current sensors: the
load, tie-line and source currents. The size of that error was my assumption
(0.5 % fixed + 0.27 A jitter), not a Hayla number. This script varies it.

Two sweeps, always one at a time, voltage sensors kept as in the earlier tests:
  fixed    current sensors read wrong by up to +/- x % of the reading (jitter 0.27 A)
  jitter   random error of x amps on every current reading (fixed error 0.5 %)
plus the case with perfect current sensors.

For every level two kinds of network are compared, version A and version B:
  standard  trained once at the usual level (0.5 % + 0.27 A) and then tested at this level
  matched   trained at this level and tested at this level (the best case: the network
            knows how noisy the sensors are)

The same data, split by load setting (400 train / 100 validation, seed 0), 5 seeds
(the one with the lowest validation error is kept) and the same 100 validation settings
as the earlier steps. Offline estimates of the source-current gap, not Simulink.

Run (from this folder, after train_version_c.py is in place):
    python current_sensor_sweep.py                  # writes results/current_sensor_sweep/
    python current_sensor_sweep.py --max_epochs 30 --patience 10 --out results/sweep_quick   # quick check
"""
import argparse
import copy
import json
import os
from multiprocessing import Pool

os.environ.setdefault('OMP_NUM_THREADS', '1')
os.environ.setdefault('OPENBLAS_NUM_THREADS', '1')
import numpy as np

import three_bus_data as D
import train_version_b as B
import train_version_c as C
from train_three_bus_nn import MLP, Adam

HERE = os.path.dirname(os.path.abspath(__file__))
CUR, VOLT = ('load', 'line', 'src'), ('vb', 'vt')
VOLT_FIXED, VOLT_JIT = 0.005, 0.1          # voltage sensors: as in the earlier tests
STD = (0.005, 0.27)                         # standard current level: fixed fraction, jitter in A
FIXED_SWEEP = [0.0, 0.001, 0.0025, 0.005, 0.01, 0.02]          # fraction of the reading
JITTER_SWEEP = [0.0, 0.05, 0.1, 0.27, 0.5, 1.0]                # amps
LEVELS = [(0.0, 0.0)] + [(f, STD[1]) for f in FIXED_SWEEP] + \
         [(STD[0], j) for j in JITTER_SWEEP if (STD[0], j) != STD]
LEVELS = list(dict.fromkeys(LEVELS))
NAMES = ['A_diff', 'B_diff']
SEEDS = 5
LIMIT_A = 0.05                              # gap I call "still good" (about 2 % of no injection)


def corrupt(raw, rng, cur_fixed, cur_jit):
    """Current sensors (load, line, source): fixed error up to cur_fixed of the reading plus
    jitter cur_jit amps. Voltage sensors as in the earlier tests."""
    o1 = B.corrupt(raw, rng, fixed=cur_fixed, jit_a=cur_jit, jit_v=0.0, groups=CUR)
    o2 = B.corrupt(raw, rng, fixed=VOLT_FIXED, jit_a=0.0, jit_v=VOLT_JIT, groups=VOLT)
    out = dict(raw)
    for k in CUR:
        out[k] = o1[k]
    for k in VOLT:
        out[k] = o2[k]
    return out


def train_one(job):
    name, level, seed, data_dir, max_epochs, patience = job
    cf, cj = level
    tr, va = B.load_split(data_dir)
    raw_tr, raw_va = B.raw_readings(tr), B.raw_readings(va)
    rng = np.random.default_rng(seed + 1)

    X0 = np.vstack([C.inputs(corrupt(raw_tr, np.random.default_rng(100 + i), cf, cj), name) for i in range(5)])
    xm, xs = X0.mean(0), X0.std(0) + 1e-12
    Ytr, Yva = D.make_targets(tr), D.make_targets(va)
    ym, ys = Ytr.mean(0), Ytr.std(0)
    vrng = np.random.default_rng(999)
    Xva = np.vstack([C.inputs(corrupt(raw_va, vrng, cf, cj), name) for _ in range(10)])
    Xva = (Xva - xm) / xs
    Yva = np.tile((Yva - ym) / ys, (10, 1))

    net = MLP([X0.shape[1], 16, 16, 2], seed)
    opt = Adam(net)
    Ysc = (Ytr - ym) / ys
    lr, best, best_net, wait, lr_wait, best_ep = 3e-3, np.inf, None, 0, 0, 0
    for ep in range(max_epochs):
        X = (C.inputs(corrupt(raw_tr, rng, cf, cj), name) - xm) / xs
        perm = rng.permutation(len(X))
        for s in range(0, len(X), 64):
            idx = perm[s:s + 64]
            out, acts, zs = net.forward(X[idx], keep=True)
            gW, gb = net.backward(acts, zs, (out - Ysc[idx]) / len(idx))
            opt.step(net, gW, gb, lr)
        val = float(np.mean((net.forward(Xva) - Yva) ** 2))
        if val < best * (1 - 1e-3) - 1e-9:
            best, best_net, wait, lr_wait, best_ep = val, copy.deepcopy(net), 0, 0, ep
        else:
            wait += 1
            lr_wait += 1
        if lr_wait >= 30:
            lr, lr_wait = lr * 0.5, 0
        if wait >= patience:
            break
    print(f'{name} fixed {cf * 100:.2f} % jitter {cj:.2f} A seed {seed}: val mse {best:.3e} '
          f'epoch {best_ep} of {ep + 1}', flush=True)
    return {'name': name, 'level': level, 'seed': seed, 'val_mse': best,
            'W': best_net.W, 'b': best_net.b, 'xm': xm, 'xs': xs, 'ym': ym, 'ys': ys}


def gap(r, raw, ids, sens, level, n_sets=100):
    """Mean and 95th percentile gap over all validation rows and n_sets sensor draws.
    The same sensor errors for every network."""
    rng = np.random.default_rng(7)
    g = np.array([C.predict_gap(r, corrupt(raw, rng, *level), ids, sens) for _ in range(n_sets)])
    return {'mean_A': float(g.mean()), 'p95_A': float(np.percentile(g, 95))}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--data', default=os.path.join(HERE, '..', 'data', 'three_bus_v0_6'))
    ap.add_argument('--out', default=os.path.join(HERE, 'results', 'current_sensor_sweep'))
    ap.add_argument('--max_epochs', type=int, default=3000)
    ap.add_argument('--patience', type=int, default=300)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)

    jobs = [(n, lv, s, a.data, a.max_epochs, a.patience) for n in NAMES for lv in LEVELS for s in range(SEEDS)]
    with Pool(min(os.cpu_count(), len(jobs))) as pool:
        runs = pool.map(train_one, jobs, chunksize=1)

    def best_of(name, level):
        return min((r for r in runs if r['name'] == name and r['level'] == level), key=lambda r: r['val_mse'])

    _, va = B.load_split(a.data)
    sens = D.sensitivities(va)
    raw, ids = B.raw_readings(va), va.setting_id.to_numpy()
    results = {'limit_A': LIMIT_A, 'voltage_sensors': {'fixed': VOLT_FIXED, 'jitter_V': VOLT_JIT}, 'levels': []}
    for lv in LEVELS:
        row = {'fixed_pct': lv[0] * 100, 'jitter_A': lv[1]}
        for n in NAMES:
            row[n + ' matched'] = gap(best_of(n, lv), raw, ids, sens, lv)
            row[n + ' standard'] = gap(best_of(n, STD), raw, ids, sens, lv)
        results['levels'].append(row)
    with open(os.path.join(a.out, 'results_current_sensor_sweep.json'), 'w') as f:
        json.dump(results, f, indent=1)

    cols = [n + ' ' + k for n in NAMES for k in ('standard', 'matched')]
    print(f'\nmean gap (A) on the 100 held-out settings; "still good" = at most {LIMIT_A} A')
    print(f'{"current fixed %":>16s}{"jitter A":>10s}' + ''.join(f'{c:>18s}' for c in cols))
    for row in results['levels']:
        print(f'{row["fixed_pct"]:16.2f}{row["jitter_A"]:10.2f}' +
              ''.join(f'{row[c]["mean_A"]:18.4f}' for c in cols))


if __name__ == '__main__':
    main()

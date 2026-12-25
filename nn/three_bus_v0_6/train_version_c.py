"""Step 4 of the noise work: give the network the injection voltage as its own
reading, instead of working it out from two noisy 800 V readings.

Why: the Hayla team confirmed (22 Dec) that the injection voltage is measured
directly as a differential signal, about -14 V to +14 V, 0.5 % accuracy, 16 bit
(about 1.2 mV per count as stated). So the "voltage after minus before" input of
versions A and B can be replaced by a direct reading of the injection.

What the data hold: inj_A, inj_B, inj_C are the injection voltages actually
applied in each Simulink run (they equal VT - vBus). They play the role of the
"true" injection. The sensor error is added on top.

Open question for Hayla: is the 0.5 % of the reading, or of the full scale?
Both are tested:
  R   error up to +/-0.5 % of the reading (a 0.08 V injection is read to ~0.0004 V)
  F   error up to +/-0.5 % of the 14 V full scale, i.e. +/-0.07 V, whatever the reading
In both cases a random jitter (0.1 V as in the earlier tests, and 0.02 V) and the
1.2 mV step of the converter are added. All other sensors are as in version B.

Networks (all plain ReLU networks, two hidden layers of 16, trained on noisy readings):
  A_diff   version A as before (voltage after minus before from two 800 V readings)
  B_diff   version B as before
  A_inj    version A with the directly measured injection in place of that difference
  B_inj    version B with the directly measured injection
  A_inj and B_inj are trained once for case R and once for case F.

Same data, same split by load setting (400 train / 100 validation, seed 0) and
the same 5 seeds as version B; the network with the lowest validation error is kept.
The beyond-range set is not loaded.

Run (from this folder):
    python train_version_c.py                  # trains, evaluates, writes results/version_c/
    python train_version_c.py --max_epochs 30 --patience 10 --out results/version_c_quick   # quick check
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
from train_three_bus_nn import MLP, Adam

HERE = os.path.dirname(os.path.abspath(__file__))
INJ = ['inj_A', 'inj_B', 'inj_C']
NETS = {'A_diff': ['load', 'line', 'vb', 'diff'],
        'B_diff': ['load', 'line', 'vb', 'diff', 'src'],
        'A_inj': ['load', 'line', 'vb', 'injm'],
        'B_inj': ['load', 'line', 'vb', 'injm', 'src']}
INPUT_LABELS = {'load': D.LOAD, 'line': D.TIE, 'vb': D.VBUS, 'src': D.ISRC,
                'diff': ['VT-vBus_A', 'VT-vBus_B', 'VT-vBus_C'],
                'injm': ['injMeasured_A', 'injMeasured_B', 'injMeasured_C']}
INJ_R = 0.005        # 0.5 % of the reading
INJ_F = 0.07         # 0.5 % of the 14 V full scale, in volts
QUANT = 0.0012       # volts per converter count, as stated by Hayla (to be confirmed)
INJ_JIT = 0.1        # volts, jitter used in training (same as the other voltage readings)
SEEDS = 5

# what is trained: (network, case). The diff networks do not use the injection sensor.
MODELS = [('A_diff', None), ('B_diff', None),
          ('A_inj', 'R'), ('B_inj', 'R'), ('A_inj', 'F'), ('B_inj', 'F')]


def key_of(name, case):
    return name if case is None else f'{name} {case}'


def raw_readings(df):
    raw = B.raw_readings(df)
    raw['inj'] = df[INJ].to_numpy(float)
    return raw


def corrupt(raw, rng, inj_rng, inj=None, inj_fixed=0.0, inj_jit=0.0, **others):
    """Errors on the usual sensors exactly as in version B (same random draws), then
    the directly measured injection: true value + error + jitter, rounded to the
    converter step. With no `inj` the injection is read perfectly."""
    out = B.corrupt(raw, rng, **others)
    x = raw['inj']
    if inj is None:
        out['injm'] = x
        return out
    u = inj_rng.uniform(-1, 1, x.shape)
    z = inj_rng.standard_normal(x.shape)
    m = x * (1 + inj_fixed * u) if inj == 'R' else x + inj_fixed * u
    m = m + inj_jit * z
    out['injm'] = np.round(m / QUANT) * QUANT
    return out


def inputs(raw, name):
    return np.hstack([raw['vt'] - raw['vb'] if g == 'diff' else raw[g] for g in NETS[name]])


def train_noise(case):
    n = dict(B.TRAIN_NOISE)
    if case is not None:
        n.update(inj=case, inj_fixed=INJ_R if case == 'R' else INJ_F, inj_jit=INJ_JIT)
    return n


def train_one(job):
    name, case, seed, data_dir, max_epochs, patience = job
    tr, va = B.load_split(data_dir)
    raw_tr, raw_va = raw_readings(tr), raw_readings(va)
    rng = np.random.default_rng(seed + 1)
    inj_rng = np.random.default_rng(seed + 500)
    noise = train_noise(case)

    X0 = np.vstack([inputs(corrupt(raw_tr, np.random.default_rng(100 + i),
                                   np.random.default_rng(600 + i), **noise), name) for i in range(5)])
    xm, xs = X0.mean(0), X0.std(0) + 1e-12
    Ytr, Yva = D.make_targets(tr), D.make_targets(va)
    ym, ys = Ytr.mean(0), Ytr.std(0)
    vrng, vinj = np.random.default_rng(999), np.random.default_rng(998)
    Xva = np.vstack([inputs(corrupt(raw_va, vrng, vinj, **noise), name) for _ in range(10)])
    Xva = (Xva - xm) / xs
    Yva = np.tile((Yva - ym) / ys, (10, 1))

    net = MLP([X0.shape[1], 16, 16, 2], seed)
    opt = Adam(net)
    Ysc = (Ytr - ym) / ys
    lr, best, best_net, wait, lr_wait, best_ep = 3e-3, np.inf, None, 0, 0, 0
    for ep in range(max_epochs):
        X = (inputs(corrupt(raw_tr, rng, inj_rng, **noise), name) - xm) / xs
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
    print(f'{key_of(name, case):10s} seed {seed}: val mse {best:.3e} best epoch {best_ep} of {ep + 1}', flush=True)
    return {'name': name, 'case': case, 'seed': seed, 'val_mse': best, 'best_epoch': best_ep,
            'W': best_net.W, 'b': best_net.b, 'xm': xm, 'xs': xs, 'ym': ym, 'ys': ys}


TR = B.TRAIN_NOISE
DOUBLE = {'fixed': 0.01, 'jit_a': TR['jit_a'], 'jit_v': TR['jit_v']}
TESTS = [('perfect sensors', {}),
         ('injection 0.5 % of reading, jitter 0.1 V',
          dict(TR, inj='R', inj_fixed=INJ_R, inj_jit=0.1)),
         ('injection 0.5 % of full scale, jitter 0.1 V',
          dict(TR, inj='F', inj_fixed=INJ_F, inj_jit=0.1)),
         ('injection 0.5 % of reading, jitter 0.02 V',
          dict(TR, inj='R', inj_fixed=INJ_R, inj_jit=0.02)),
         ('injection 0.5 % of full scale, jitter 0.02 V',
          dict(TR, inj='F', inj_fixed=INJ_F, inj_jit=0.02)),
         ('double error, of reading (1 % / jitter 0.1 V)',
          dict(DOUBLE, inj='R', inj_fixed=2 * INJ_R, inj_jit=0.1)),
         ('double error, of full scale (0.14 V / jitter 0.1 V)',
          dict(DOUBLE, inj='F', inj_fixed=2 * INJ_F, inj_jit=0.1))]


def predict_gap(r, raw, ids, sens):
    q = np.clip(B.predict(r, inputs(raw, r['name'])), -5, 5)
    return D.est_spread(ids, q[:, 0], q[:, 1], sens)


def evaluate(r, va, sens, n_sets=100):
    """Gap over all validation rows, split into the first step (read with no
    injection) and the later rows (an injection already applied). n_sets sensor
    draws; the same draws for every network."""
    raw, ids = raw_readings(va), va.setting_id.to_numpy()
    first = (va.run_id == 'R0').to_numpy()
    out = {}
    for label, noise in TESTS:
        rng, inj_rng = np.random.default_rng(7), np.random.default_rng(8)
        g = np.array([predict_gap(r, corrupt(raw, rng, inj_rng, **noise), ids, sens)
                      for _ in range(n_sets if noise else 1)])
        out[label] = {'mean_A': float(g.mean()), 'p95_A': float(np.percentile(g, 95)),
                      'max_A': float(g.max()),
                      'first_step_mean_A': float(g[:, first].mean()),
                      'later_rows_mean_A': float(g[:, ~first].mean())}
    return out


def export(r, path):
    names = []
    for g in NETS[r['name']]:
        names += INPUT_LABELS[g]
    with open(path, 'w') as f:
        json.dump({'description': f'{r["name"]} trained on noisy readings (injection sensor case {r["case"]}). '
                   'q = forward((x-x_mean)./x_std).*y_std+y_mean; output = [q_A, q_B]; q_C = -(q_A+q_B).',
                   'variant': r['name'], 'case': r['case'], 'input_names': names,
                   'x_mean': r['xm'].tolist(), 'x_std': r['xs'].tolist(),
                   'y_mean': r['ym'].tolist(), 'y_std': r['ys'].tolist(),
                   'layers': [{'W': W.tolist(), 'b': b.tolist()} for W, b in zip(r['W'], r['b'])]}, f)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--data', default=os.path.join(HERE, '..', 'data', 'three_bus_v0_6'))
    ap.add_argument('--out', default=os.path.join(HERE, 'results', 'version_c'))
    ap.add_argument('--max_epochs', type=int, default=3000)
    ap.add_argument('--patience', type=int, default=300)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)

    jobs = [(n, c, s, a.data, a.max_epochs, a.patience) for n, c in MODELS for s in range(SEEDS)]
    with Pool(min(os.cpu_count(), len(jobs))) as pool:
        runs = pool.map(train_one, jobs, chunksize=1)

    _, va = B.load_split(a.data)
    sens = D.sensitivities(va)
    results = {}
    for name, case in MODELS:
        group = [r for r in runs if r['name'] == name and r['case'] == case]
        best = min(group, key=lambda r: r['val_mse'])
        n_par = sum(W.size + b.size for W, b in zip(best['W'], best['b']))
        results[key_of(name, case)] = {'seed': best['seed'], 'best_epoch': best['best_epoch'],
                                       'parameters': int(n_par), 'tests': evaluate(best, va, sens)}
        if case is not None:
            export(best, os.path.join(a.out, f'nn_weights_{name.lower()}_{case}.json'))
    with open(os.path.join(a.out, 'results_version_c.json'), 'w') as f:
        json.dump(results, f, indent=1)

    for metric, title in (('mean_A', 'mean gap (A), all validation rows'),
                          ('first_step_mean_A', 'mean gap (A), first step only (read with no injection)'),
                          ('later_rows_mean_A', 'mean gap (A), rows with an injection already applied')):
        print('\n' + title)
        print(f'{"test":54s}' + ''.join(f'{k:>10s}' for k in results))
        for label, _ in TESTS:
            print(f'{label:54s}' + ''.join(f'{results[k]["tests"][label][metric]:10.4f}' for k in results))


if __name__ == '__main__':
    main()

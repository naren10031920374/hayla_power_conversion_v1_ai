"""Version B of the three-bus network: version A's 12 inputs + 3 source currents.

Also trains the comparison networks, all plain ReLU NNs, two hidden layers of 16,
same data, same split by load setting (400 train / 100 validation, seed 0) and
the same 5 seeds. Each is kept at the seed with the lowest validation error
(validation only; the beyond-range set is not loaded at all).

  A            12 inputs: loads, lines, bus voltages, after-minus-before
  B            15 inputs: A + 3 source currents
  B_novolt      9 inputs: loads, lines, sources          (no voltage readings)
  B_cmd        12 inputs: loads, lines, commanded injection, sources

"clean" nets are trained on perfect readings. "noisy" nets get fresh sensor
errors every epoch: each sensor off by up to +/-0.5 % of its reading, plus small
jitter (0.27 A on currents, 0.1 V on voltages). The errors are the same kind as
in the step 1 noise sweep.

Run (from this folder):
    python train_version_b.py                 # trains, evaluates, writes results/version_b/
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
from train_three_bus_nn import MLP, Adam

HERE = os.path.dirname(os.path.abspath(__file__))
CMD = ['cmd_A', 'cmd_B', 'cmd_C']
RAW = {'load': D.LOAD, 'line': D.TIE, 'vb': D.VBUS, 'vt': D.VT, 'cmd': CMD, 'src': D.ISRC}
NETS = {'A': ['load', 'line', 'vb', 'diff'],
        'B': ['load', 'line', 'vb', 'diff', 'src'],
        'B_novolt': ['load', 'line', 'src'],
        'B_cmd': ['load', 'line', 'cmd', 'src']}
CURRENTS, VOLTAGES = ('load', 'line', 'src'), ('vb', 'vt')
TRAIN_NOISE = {'fixed': 0.005, 'jit_a': 0.27, 'jit_v': 0.1}
SEEDS = 5


def raw_readings(df):
    return {k: df[c].to_numpy(float) for k, c in RAW.items()}


def corrupt(raw, rng, fixed=0.0, jit_a=0.0, jit_v=0.0, groups=('load', 'line', 'vb', 'vt', 'src')):
    """Sensor errors on the listed groups. fixed = bound as a fraction of the
    reading, drawn per row and per sensor. The command is not a sensor."""
    out = dict(raw)
    for k in ('load', 'line', 'vb', 'vt', 'src'):
        u = rng.uniform(-1, 1, raw[k].shape)
        z = rng.standard_normal(raw[k].shape)
        if k in groups:
            j = jit_a if k in CURRENTS else jit_v
            out[k] = raw[k] * (1 + fixed * u) + j * z
    return out


def inputs(raw, name):
    return np.hstack([raw['vt'] - raw['vb'] if g == 'diff' else raw[g] for g in NETS[name]])


def load_split(data_dir):
    rows, _ = D.clean(D.read_dir(os.path.join(data_dir, 'train')))
    return D.split_settings(rows, 100, seed=0)


def train_one(job):
    name, noisy, seed, data_dir, max_epochs, patience = job
    tr, va = load_split(data_dir)
    raw_tr, raw_va = raw_readings(tr), raw_readings(va)
    rng = np.random.default_rng(seed + 1)
    noise = TRAIN_NOISE if noisy else {}

    # input scaling: from the training rows as the network will see them
    X0 = np.vstack([inputs(corrupt(raw_tr, np.random.default_rng(100 + i), **noise), name)
                    for i in range(5 if noisy else 1)])
    xm, xs = X0.mean(0), X0.std(0) + 1e-12
    Ytr, Yva = D.make_targets(tr), D.make_targets(va)
    ym, ys = Ytr.mean(0), Ytr.std(0)
    # fixed noisy copies of validation, so early stopping compares like with like
    vrng = np.random.default_rng(999)
    Xva = np.vstack([inputs(corrupt(raw_va, vrng, **noise), name) for _ in range(10 if noisy else 1)])
    Xva = (Xva - xm) / xs
    Yva = np.tile((Yva - ym) / ys, (10 if noisy else 1, 1))

    net = MLP([X0.shape[1], 16, 16, 2], seed)
    opt = Adam(net)
    Ysc = (Ytr - ym) / ys
    Xclean = (inputs(raw_tr, name) - xm) / xs
    lr, best, best_net, wait, lr_wait, best_ep = (3e-3 if noisy else 1e-3), np.inf, None, 0, 0, 0
    for ep in range(max_epochs):
        X = (inputs(corrupt(raw_tr, rng, **noise), name) - xm) / xs if noisy else Xclean
        perm = rng.permutation(len(X))
        for s in range(0, len(X), 64):
            idx = perm[s:s + 64]
            out, acts, zs = net.forward(X[idx], keep=True)
            gW, gb = net.backward(acts, zs, (out - Ysc[idx]) / len(idx))
            opt.step(net, gW, gb, lr)
        val = float(np.mean((net.forward(Xva) - Yva) ** 2))
        if val < best * (1 - (1e-3 if noisy else 0)) - 1e-9:
            best, best_net, wait, lr_wait, best_ep = val, copy.deepcopy(net), 0, 0, ep
        else:
            wait += 1
            lr_wait += 1
        if lr_wait >= 30:
            lr, lr_wait = lr * 0.5, 0
        if wait >= patience:
            break
    print(f'{name:9s} {"noisy" if noisy else "clean"} seed {seed}: val mse {best:.3e} '
          f'best epoch {best_ep} of {ep + 1}', flush=True)
    return {'name': name, 'noisy': noisy, 'seed': seed, 'val_mse': best, 'best_epoch': best_ep,
            'W': best_net.W, 'b': best_net.b, 'xm': xm, 'xs': xs, 'ym': ym, 'ys': ys}


def predict(r, X):
    a = (X - r['xm']) / r['xs']
    for i, (W, b) in enumerate(zip(r['W'], r['b'])):
        a = a @ W + b
        if i < len(r['W']) - 1:
            a = np.maximum(a, 0.0)
    return a * r['ys'] + r['ym']


def gap_of(r, raw, ids, sens):
    q = np.clip(predict(r, inputs(raw, r['name'])), -5, 5)
    return D.est_spread(ids, q[:, 0], q[:, 1], sens)


TESTS = [('perfect sensors', {}),
         ('fixed 0.01 %', {'fixed': 0.0001}),
         ('fixed 0.05 %', {'fixed': 0.0005}),
         ('fixed 0.1 %', {'fixed': 0.001}),
         ('fixed 0.5 %', {'fixed': 0.005}),
         ('fixed 0.5 % + jitter', TRAIN_NOISE),
         ('fixed 1 % (beyond training)', {'fixed': 0.01})]


def evaluate(r, va, sens, n_sets=100):
    """Mean / p95 gap over all validation rows (readings taken both with no
    injection and with various injections applied), n_sets sensor draws."""
    raw, ids = raw_readings(va), va.setting_id.to_numpy()
    r0 = (va.run_id == 'R0').to_numpy()
    out = {}
    for label, noise in TESTS:
        rng = np.random.default_rng(7)          # same sensor errors for every net
        g = np.array([gap_of(r, corrupt(raw, rng, **noise), ids, sens)
                      for _ in range(n_sets if noise else 1)])
        out[label] = {'mean_A': float(g.mean()), 'p95_A': float(np.percentile(g, 95)),
                      'max_A': float(g.max()), 'first_step_mean_A': float(g[:, r0].mean())}
    return out


def reliance(r, va, sens):
    """How much the answer depends on each group of readings: shuffle that group
    between rows (perfect sensors) and see how large the gap becomes."""
    raw, ids = raw_readings(va), va.setting_id.to_numpy()
    groups = {'load currents': ['load'], 'line currents': ['line'], 'voltages': ['vb', 'vt'],
              'injection command': ['cmd'], 'source currents': ['src']}
    used = set(NETS[r['name']])
    if 'diff' in used:
        used |= {'vt'}
    out = {}
    for label, keys in groups.items():
        if not used & set(keys):
            continue
        rng = np.random.default_rng(3)
        g = []
        for _ in range(20):
            perm = rng.permutation(len(va))
            mixed = dict(raw)
            for k in keys:
                mixed[k] = raw[k][perm]
            g.append(gap_of(r, mixed, ids, sens).mean())
        out[label] = float(np.mean(g))
    return out


def export(r, path, description):
    names = []
    for g in NETS[r['name']]:
        names += ['VT-vBus_A', 'VT-vBus_B', 'VT-vBus_C'] if g == 'diff' else RAW[g]
    with open(path, 'w') as f:
        json.dump({'description': description, 'variant': r['name'], 'input_names': names,
                   'x_mean': r['xm'].tolist(), 'x_std': r['xs'].tolist(),
                   'y_mean': r['ym'].tolist(), 'y_std': r['ys'].tolist(),
                   'layers': [{'W': W.tolist(), 'b': b.tolist()} for W, b in zip(r['W'], r['b'])]}, f)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--data', default=os.path.join(HERE, '..', 'data', 'three_bus_v0_6'))
    ap.add_argument('--out', default=os.path.join(HERE, 'results', 'version_b'))
    ap.add_argument('--max_epochs', type=int, default=3000)
    ap.add_argument('--patience', type=int, default=300)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)

    jobs = [(n, noisy, s, a.data, a.max_epochs, a.patience)
            for n in NETS for noisy in (False, True) for s in range(SEEDS)
            if not (n in ('B_novolt', 'B_cmd') and not noisy)]
    with Pool(os.cpu_count()) as pool:
        runs = pool.map(train_one, jobs, chunksize=1)

    _, va = load_split(a.data)
    sens = D.sensitivities(va)
    results = {}
    for name in NETS:
        for noisy in (False, True):
            group = [r for r in runs if r['name'] == name and r['noisy'] == noisy]
            if not group:
                continue
            best = min(group, key=lambda r: r['val_mse'])
            key = f'{name} {"noisy" if noisy else "clean"}'
            n_par = sum(W.size + b.size for W, b in zip(best['W'], best['b']))
            results[key] = {'seed': best['seed'], 'best_epoch': best['best_epoch'], 'parameters': int(n_par),
                            'tests': evaluate(best, va, sens), 'reliance_gap_A': reliance(best, va, sens)}
            if name == 'B':
                export(best, os.path.join(a.out, f'nn_weights_version_b_{"noisy" if noisy else "clean"}.json'),
                       f'Version B (15 inputs), trained on {"noisy" if noisy else "perfect"} readings. '
                       'q = forward((x-x_mean)./x_std).*y_std+y_mean; output = [q_A, q_B]; q_C = -(q_A+q_B).')
    with open(os.path.join(a.out, 'results_version_b.json'), 'w') as f:
        json.dump(results, f, indent=1)

    print('\nmean gap (A), all validation rows')
    print(f'{"test":30s}' + ''.join(f'{k:>16s}' for k in results))
    for label, _ in TESTS:
        print(f'{label:30s}' + ''.join(f'{results[k]["tests"][label]["mean_A"]:16.4f}' for k in results))
    print('\nreliance (gap when that group is shuffled)')
    for k, v in results.items():
        print(f'  {k:16s}', {g: round(x, 3) for g, x in v['reliance_gap_A'].items()})


if __name__ == '__main__':
    main()

"""Plain neural network for the three-bus ring (version A: 12 inputs).

Inputs : 3 load currents, 3 line currents, 3 bus voltages before injection,
         3 bus voltages after injection (or after minus before).
Outputs: injection q_A and q_B. q_C = -(q_A + q_B).
Network: a plain fully connected NN (ReLU), no straight-line formula.
Written in NumPy (no extra libraries); weights are exported as JSON for MATLAB.

Run:  python train_three_bus_nn.py --data <folder with train/ and outside/> --out <results folder>
"""
import argparse
import copy
import json
import os
import time

import numpy as np

import three_bus_data as D


class MLP:
    def __init__(self, sizes, seed):
        rng = np.random.default_rng(seed)
        self.W = [rng.normal(0.0, np.sqrt(2.0 / sizes[i]), (sizes[i], sizes[i + 1]))
                  for i in range(len(sizes) - 1)]
        self.b = [np.zeros(sizes[i + 1]) for i in range(len(sizes) - 1)]

    def forward(self, X, keep=False):
        a, acts, zs = X, [X], []
        last = len(self.W) - 1
        for i, (W, b) in enumerate(zip(self.W, self.b)):
            z = a @ W + b
            zs.append(z)
            a = np.maximum(z, 0.0) if i < last else z
            acts.append(a)
        return (a, acts, zs) if keep else a

    def backward(self, acts, zs, dout):
        L = len(self.W)
        gW, gb = [None] * L, [None] * L
        d = dout
        for i in reversed(range(L)):
            gW[i] = acts[i].T @ d
            gb[i] = d.sum(axis=0)
            if i > 0:
                d = (d @ self.W[i].T) * (zs[i - 1] > 0)
        return gW, gb


class Adam:
    def __init__(self, net, b1=0.9, b2=0.999, eps=1e-8):
        self.b1, self.b2, self.eps, self.t = b1, b2, eps, 0
        self.mW = [np.zeros_like(w) for w in net.W]
        self.vW = [np.zeros_like(w) for w in net.W]
        self.mb = [np.zeros_like(b) for b in net.b]
        self.vb = [np.zeros_like(b) for b in net.b]

    def step(self, net, gW, gb, lr):
        self.t += 1
        c1, c2 = 1 - self.b1 ** self.t, 1 - self.b2 ** self.t
        for i in range(len(net.W)):
            for p, g, m, v in ((net.W, gW, self.mW, self.vW), (net.b, gb, self.mb, self.vb)):
                m[i] = self.b1 * m[i] + (1 - self.b1) * g[i]
                v[i] = self.b2 * v[i] + (1 - self.b2) * g[i] ** 2
                p[i] -= lr * (m[i] / c1) / (np.sqrt(v[i] / c2) + self.eps)


def train(Xtr, Ytr, Xva, Yva, hidden, seed, lr=1e-3, batch=64, max_epochs=1000, patience=100):
    net = MLP([Xtr.shape[1], *hidden, Ytr.shape[1]], seed)
    opt = Adam(net)
    rng = np.random.default_rng(seed + 1)
    best, best_net, wait, lr_wait, best_ep = np.inf, None, 0, 0, 0
    for ep in range(max_epochs):
        perm = rng.permutation(len(Xtr))
        for s in range(0, len(Xtr), batch):
            idx = perm[s:s + batch]
            out, acts, zs = net.forward(Xtr[idx], keep=True)
            gW, gb = net.backward(acts, zs, (out - Ytr[idx]) / len(idx))   # MSE gradient
            opt.step(net, gW, gb, lr)
        val = float(np.mean((net.forward(Xva) - Yva) ** 2))
        if val < best - 1e-9:
            best, best_net, wait, lr_wait, best_ep = val, copy.deepcopy(net), 0, 0, ep
        else:
            wait += 1
            lr_wait += 1
        if lr_wait >= 30:
            lr, lr_wait = lr * 0.5, 0
        if wait >= patience:
            break
    return best_net, {'best_val_mse_scaled': best, 'best_epoch': best_ep, 'epochs_run': ep + 1}


def predict_q(net, X, xm, xs, ym, ys):
    """Scaled network output -> injections q_A, q_B, q_C in volts."""
    qAB = net.forward((X - xm) / xs) * ys + ym
    return qAB[:, 0], qAB[:, 1], -(qAB[:, 0] + qAB[:, 1])


def evaluate(net, df, variant, scale, sens):
    xm, xs, ym, ys = scale
    X = D.make_inputs(df, variant)
    qA, qB, qC = predict_q(net, X, xm, xs, ym, ys)
    T = df[D.TGT].to_numpy(float)
    err = np.c_[qA, qB, qC] - T
    sp = D.est_spread(df.setting_id.to_numpy(), qA, qB, sens)
    r0 = (df.run_id == 'R0').to_numpy()
    return {
        'rows': int(len(df)), 'settings': int(df.setting_id.nunique()),
        'rmse_V': float(np.sqrt(np.mean(err ** 2))), 'max_abs_err_V': float(np.abs(err).max()),
        'est_spread_mean_A': float(sp.mean()), 'est_spread_p95_A': float(np.percentile(sp, 95)),
        'est_spread_max_A': float(sp.max()),
        'R0_rows': {'est_spread_mean_A': float(sp[r0].mean()), 'est_spread_max_A': float(sp[r0].max()),
                    'no_injection_spread_mean_A': float(df.loc[r0, 'spread_A'].mean()),
                    'no_injection_spread_max_A': float(df.loc[r0, 'spread_A'].max())},
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--data', required=True, help='folder holding train/ and outside/')
    ap.add_argument('--out', required=True)
    ap.add_argument('--n_val', type=int, default=100)
    ap.add_argument('--seeds', type=int, default=3)
    ap.add_argument('--variants', default='raw,diff', help='input forms to compare')
    ap.add_argument('--widths', default='32,64,128', help='hidden-layer widths to compare (two hidden layers each)')
    ap.add_argument('--max_epochs', type=int, default=1000)
    ap.add_argument('--patience', type=int, default=100)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)

    tr_all, bad_tr = D.clean(D.read_dir(os.path.join(a.data, 'train')))
    te, bad_te = D.clean(D.read_dir(os.path.join(a.data, 'outside')))
    tr, va = D.split_settings(tr_all, a.n_val, seed=0)
    print(f'train {len(tr)} rows / {tr.setting_id.nunique()} settings | val {len(va)} / {va.setting_id.nunique()}'
          f' | beyond-range test {len(te)} / {te.setting_id.nunique()} (dropped settings: {bad_te})')
    sens = {**D.sensitivities(va), **D.sensitivities(te)}

    configs = [(v, (int(w), int(w))) for v in a.variants.split(',') for w in a.widths.split(',')]
    results = []
    for variant, hidden in configs:
        Xtr, Xva = D.make_inputs(tr, variant), D.make_inputs(va, variant)
        xm, xs = Xtr.mean(0), Xtr.std(0) + 1e-12
        Ytr, Yva = D.make_targets(tr), D.make_targets(va)
        ym, ys = Ytr.mean(0), Ytr.std(0)
        for seed in range(a.seeds):
            t0 = time.time()
            net, info = train((Xtr - xm) / xs, (Ytr - ym) / ys, (Xva - xm) / xs, (Yva - ym) / ys, hidden, seed,
                             max_epochs=a.max_epochs, patience=a.patience)
            ev = evaluate(net, va, variant, (xm, xs, ym, ys), sens)
            results.append({'variant': variant, 'hidden': hidden, 'seed': seed, 'net': net,
                            'scale': (xm, xs, ym, ys), 'val': ev, 'info': info})
            print(f'{variant:4s} {str(hidden):10s} seed {seed}: val RMSE {ev["rmse_V"]*1000:7.3f} mV, '
                  f'est spread mean {ev["est_spread_mean_A"]:.4f} A max {ev["est_spread_max_A"]:.4f} A, '
                  f'epochs {info["epochs_run"]} ({time.time()-t0:.0f} s)', flush=True)

    # choose the configuration by mean validation RMSE (the beyond-range test is NOT used to choose)
    groups = {}
    for r in results:
        groups.setdefault((r['variant'], r['hidden']), []).append(r['val']['rmse_V'])
    summary = {f'{k[0]} {k[1]}': {'mean_val_rmse_mV': 1000 * float(np.mean(v)), 'min': 1000 * float(np.min(v)),
                                  'max': 1000 * float(np.max(v))} for k, v in groups.items()}
    best_key = min(groups, key=lambda k: np.mean(groups[k]))
    best = min((r for r in results if (r['variant'], r['hidden']) == best_key), key=lambda r: r['val']['rmse_V'])
    print('\nchosen configuration:', best_key, 'seed', best['seed'])

    final = {
        'chosen': {'variant': best['variant'], 'hidden': list(best['hidden']), 'seed': best['seed']},
        'config_summary_val': summary, 'training_info': best['info'],
        'validation': best['val'],
        'train': evaluate(best['net'], tr, best['variant'], best['scale'], D.sensitivities(tr)),
        'beyond_range_test': evaluate(best['net'], te, best['variant'], best['scale'], sens),
        'dropped_settings_test': bad_te,
    }
    print(json.dumps({k: final[k] for k in ('chosen', 'train', 'validation', 'beyond_range_test')}, indent=1))
    with open(os.path.join(a.out, 'results.json'), 'w') as f:
        json.dump(final, f, indent=1)

    xm, xs, ym, ys = best['scale']
    net = best['net']
    export = {
        'description': 'Plain NN for the three-bus ring, version A. q = forward((x-x_mean)./x_std).*y_std+y_mean; '
                       'output = [q_A, q_B]; q_C = -(q_A+q_B). ReLU on hidden layers, linear output. '
                       'In MATLAB: a = x; for each layer: a = a*W+b, ReLU except the last.',
        'variant': best['variant'], 'input_names': D.INPUT_NAMES[best['variant']],
        'x_mean': xm.tolist(), 'x_std': xs.tolist(), 'y_mean': ym.tolist(), 'y_std': ys.tolist(),
        'layers': [{'W': W.tolist(), 'b': b.tolist()} for W, b in zip(net.W, net.b)],
    }
    with open(os.path.join(a.out, 'nn_weights_version_a.json'), 'w') as f:
        json.dump(export, f)
    np.savez(os.path.join(a.out, 'nn_weights_version_a.npz'),
             **{f'W{i+1}': W for i, W in enumerate(net.W)}, **{f'b{i+1}': b for i, b in enumerate(net.b)},
             x_mean=xm, x_std=xs, y_mean=ym, y_std=ys)
    print('saved results.json and weights to', a.out)


if __name__ == '__main__':
    main()

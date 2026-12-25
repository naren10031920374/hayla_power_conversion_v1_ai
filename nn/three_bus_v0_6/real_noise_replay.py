"""Test the noise-trained networks against REAL recorded current noise instead of a bell curve.

Source: Phil's Rigol screen-data recording (10-29-2026 open-loop voltage control test,
channel 3 = current probe, 0.5 ms per reading). Scale 1.25 A per volt as Phil gave for his
current data (NOT confirmed). The networks read a 50 ms average (100 readings), so the
recorded noise is cut into non-overlapping 50 ms windows and each window's mean (minus the
mean of its phase) is one jitter value. Each simulated current sensor draws one window.

Networks: version A and B trained on the usual noise (0.5 % fixed + 0.27 A jitter), as in
current_sensor_sweep.py. Voltage sensors stay at 0.5 % + 0.1 V. Tested with:
  gaussian 0.27 A      the bell curve used in training
  gaussian, same std   a bell curve with the std of the recorded windows
  recorded idle        windows from the stretches with no switching
  recorded driven      windows while the converter output was being driven
  recorded driven x2   the same, doubled (the scale is not confirmed)
  single readings      no 50 ms average at all (the real averaging is not known)
Run: python real_noise_replay.py --recording "<Screen Data csv>"
"""
import argparse
import json
import os
from multiprocessing import Pool

import numpy as np
import pandas as pd

import current_sensor_sweep as S
import train_version_b as B
import three_bus_data as D

HERE = os.path.dirname(os.path.abspath(__file__))
A_PER_V = 1.25          # Phil: current (A) = 1.25 x (V - offset); scale not confirmed
WINDOW = 100            # readings per 50 ms average (0.5 ms per reading)
PHASES = {'idle': [(-117, -96), (-94, -87), (-17, -1)],      # no switching, converter idle
          'driven': [(-85, -20.5)]}                          # V_INJ driven, gates held or toggling


def windows(csv):
    d = pd.read_csv(csv)
    t = -117.0 + np.arange(len(d)) * 0.0005          # the Time column is rounded: rebuild it
    y = d['CH3(V)'].to_numpy()
    out = {}
    single = {}
    for name, spans in PHASES.items():
        vals = []
        sing = []
        for a, b in spans:
            seg = y[(t >= a) & (t < b)] * A_PER_V
            seg = seg - seg.mean()
            sing.append(seg)
            n = len(seg) // WINDOW
            vals.append(seg[:n * WINDOW].reshape(n, WINDOW).mean(axis=1))
        out[name] = np.concatenate(vals)
        single[name] = np.concatenate(sing)
    out['_single'] = single
    raw_std = {name: float(np.std(np.concatenate([(y[(t >= a) & (t < b)] * A_PER_V) -
                                                  (y[(t >= a) & (t < b)] * A_PER_V).mean() for a, b in spans])))
               for name, spans in PHASES.items()}
    return out, raw_std


def stats(w):
    z = (w - w.mean()) / w.std()
    return {'windows': int(len(w)), 'std_A': float(w.std()), 'max_abs_A': float(np.abs(w).max()),
            'excess_kurtosis': float((z ** 4).mean() - 3), 'lag1_corr': float(np.corrcoef(w[:-1], w[1:])[0, 1])}


def corrupt_pool(raw, rng, fixed, sampler):
    """Currents: fixed gain error + a jitter value from sampler(shape). Voltages as in the sweep."""
    o1 = B.corrupt(raw, rng, fixed=fixed, jit_a=0.0, jit_v=0.0, groups=S.CUR)
    o2 = B.corrupt(raw, rng, fixed=S.VOLT_FIXED, jit_a=0.0, jit_v=S.VOLT_JIT, groups=S.VOLT)
    out = dict(raw)
    for k in S.CUR:
        out[k] = o1[k] + sampler(raw[k].shape)
    for k in S.VOLT:
        out[k] = o2[k]
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--recording', required=True)
    ap.add_argument('--data', default=os.path.join(HERE, '..', 'data', 'three_bus_v0_6'))
    ap.add_argument('--out', default=os.path.join(HERE, 'results', 'real_noise'))
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)

    w, raw_std = windows(a.recording)
    single = w.pop('_single')
    info = {n: stats(v) for n, v in w.items()}
    for n in info:
        info[n]['raw_reading_std_A'] = raw_std[n]
    print(json.dumps(info, indent=1))

    jobs = [(n, S.STD, s, a.data, 3000, 300) for n in ('A_diff', 'B_diff') for s in range(5)]
    with Pool(min(os.cpu_count(), len(jobs))) as pool:
        runs = pool.map(S.train_one, jobs, chunksize=1)
    _, va = B.load_split(a.data)
    sens = D.sensitivities(va)
    raw, ids = B.raw_readings(va), va.setting_id.to_numpy()
    import train_version_c as C

    def pooled(arr, scale=1.0):
        return lambda shape, g: scale * g.choice(arr, size=shape)

    tests = {
        'gaussian 0.27 A (training)': lambda g: (lambda sh: 0.27 * g.standard_normal(sh)),
        'gaussian, std of recorded driven windows': lambda g: (lambda sh: info['driven']['std_A'] * g.standard_normal(sh)),
        'recorded idle windows': lambda g: (lambda sh: g.choice(w['idle'], size=sh)),
        'recorded driven windows': lambda g: (lambda sh: g.choice(w['driven'], size=sh)),
        'recorded driven windows x2': lambda g: (lambda sh: 2 * g.choice(w['driven'], size=sh)),
        'recorded idle single readings (no averaging)': lambda g: (lambda sh: g.choice(single['idle'], size=sh)),
        'recorded driven single readings (no averaging)': lambda g: (lambda sh: g.choice(single['driven'], size=sh)),
    }
    results = {'recording_windows': info}
    for name in ('A_diff', 'B_diff'):
        r = min([x for x in runs if x['name'] == name], key=lambda x: x['val_mse'])
        results[name] = {}
        for label, mk in tests.items():
            rng = np.random.default_rng(7)
            gen = np.random.default_rng(11)
            g = np.array([C.predict_gap(r, corrupt_pool(raw, rng, S.STD[0], mk(gen)), ids, sens) for _ in range(100)])
            results[name][label] = {'mean_A': float(g.mean()), 'p95_A': float(np.percentile(g, 95))}
            print(f'{name:7s} {label:44s} mean {g.mean():.4f}  p95 {np.percentile(g, 95):.4f}')
    with open(os.path.join(a.out, 'results_real_noise_replay.json'), 'w') as f:
        json.dump(results, f, indent=1)


if __name__ == '__main__':
    main()

"""Train version A on noisy readings (same recipe, seeds and data as train_version_b.py)
and write its weights for the Simulink closed-loop test.

Version A was only exported trained on perfect readings. The Simulink noise test
(run_three_bus_nn_closed_loop_noise_v0_6.m) needs the noisy-trained one too, so the
two networks can be compared on the same loads and the same sensor errors.

Run: python export_version_a_noisy.py
Writes weights/nn_weights_version_a_noisy.json and prints the check value that the
MATLAB script compares against.
"""
import argparse
import json
import os
from multiprocessing import Pool

import numpy as np

import three_bus_data as D
import train_version_b as B

HERE = os.path.dirname(os.path.abspath(__file__))

# Same test row as the MATLAB script (checkNet): 12 readings.
X12 = [22.4444643392482, 128.403411770926, 69.270588961766, 32.6580991598047, -19.2734266202513,
       13.3846725395534, 794.51310178314, 793.873950537776, 793.9830096745, -0.2378066022560006,
       0.07477248776308443, 0.15844967049008574]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--data', default=os.path.join(HERE, '..', 'data', 'three_bus_v0_6'))
    ap.add_argument('--out', default=os.path.join(HERE, 'weights'))
    ap.add_argument('--max_epochs', type=int, default=3000)
    ap.add_argument('--patience', type=int, default=300)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)

    jobs = [('A', True, s, a.data, a.max_epochs, a.patience) for s in range(B.SEEDS)]
    with Pool(min(os.cpu_count(), len(jobs))) as pool:
        runs = pool.map(B.train_one, jobs, chunksize=1)
    best = min(runs, key=lambda r: r['val_mse'])
    print(f'best seed {best["seed"]}, best epoch {best["best_epoch"]}, val mse {best["val_mse"]:.3e}')

    # Same test as the training script: mean gap with 0.5 % fixed error + jitter.
    _, va = B.load_split(a.data)
    sens = D.sensitivities(va)
    res = B.evaluate(best, va, sens)
    print('mean gap, 0.5 %% + jitter: %.4f A   perfect sensors: %.4f A' % (
        res['fixed 0.5 % + jitter']['mean_A'], res['perfect sensors']['mean_A']))

    path = os.path.join(a.out, 'nn_weights_version_a_noisy.json')
    B.export(best, path, 'Version A (12 inputs), trained on noisy readings. '
             'q = forward((x-x_mean)./x_std).*y_std+y_mean; output = [q_A, q_B]; q_C = -(q_A+q_B).')
    q = B.predict(best, np.array([X12]))[0]
    print('wrote', path)
    print('check value for the MATLAB script (q_A, q_B, q_C):',
          repr(float(q[0])), repr(float(q[1])), repr(float(-(q[0] + q[1]))))


if __name__ == '__main__':
    main()

# Plain NN for the three-bus ring (Apoorv's v0.6 model), version A

Version A = 12 inputs: 3 load currents, 3 line currents, 3 bus voltages before
injection, and 3 bus voltages after injection (written as after minus before).
Output: injections q_A and q_B; q_C = -(q_A + q_B). Plain network, no
straight-line formula. NumPy only.

Data (copied from the cluster, not committed): nn/data/three_bus_v0_6/train (job 680687)
and nn/data/three_bus_v0_6/outside (job 814264).

Run (from this folder):
    python train_three_bus_nn.py --data ../data/three_bus_v0_6 --out results_new \
        --variants diff --widths 4,8,16 --seeds 5 --max_epochs 3000 --patience 300

Files
- three_bus_data.py       load, clean (drop rules), split by setting_id, inputs, spread estimate
- train_three_bus_nn.py   the NN, training loop, selection on validation, evaluation, export
- weights/nn_weights_version_a.json / .npz  weights + scaling, for MATLAB / Simulink (committed;
                                            the results/ folder is ignored by .gitignore)
- weights/results_final.json                chosen network and all numbers
- results/results_final.json                same, local copy
- results/results_round1_both_forms.json    round 1 (raw vs after-minus-before voltage)
- results/training_log_round*.txt           the three training rounds

Choosing: configurations were compared by mean validation RMSE only. The
beyond-range test set was never used to choose. The estimated source spread
uses the Simulink-measured sensitivities of each setting (runs R0, R1, R2); it
is an estimate. The real check is the Simulink closed loop.

Noise test (step 1, offline, version A unchanged)
- noise_sweep_version_a.py   adds fixed sensor error or random jitter to the 12 readings and
                             estimates the gap. Run: `python noise_sweep_version_a.py`
                             (needs matplotlib; writes to results/noise/, not committed)

Version B (step 2 of the noise work)
- train_version_b.py         version B = A's 12 inputs + 3 source currents (15-16-16-2), trained on
                             perfect and on noisy readings, with comparison networks.
                             Run: `python train_version_b.py` (writes to results/version_b/)
- weights/nn_weights_version_b_noisy.json / _clean.json, weights/results_version_b.json
  Offline estimates only; not yet run in the Simulink closed loop.

Noise test in the Simulink closed loop (step 3)
- ../../scripts/run_three_bus_nn_closed_loop_noise_v0_6.m / .sbatch   same repeated-run loop as the
  version A test, but the network reads noisy sensor values (fixed gain error up to 0.5 % per sensor
  plus jitter). The logged spread is the true one. In-range loads only. ARM=b_noisy | b_clean | a_clean
  picks the network; the same loads and sensor errors are used for every arm.

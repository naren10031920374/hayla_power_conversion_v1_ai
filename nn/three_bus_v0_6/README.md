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

Direct injection reading (step 4, offline)
- train_version_c.py         versions A and B with the injection voltage read directly (as the Hayla team
                             described: differential signal, +/-14 V, 0.5 %, 16 bit) in place of the
                             "voltage after minus before" computed from two 800 V readings. Both readings of
                             the 0.5 % are tested: of the reading (R) and of the 14 V full scale (F, 0.07 V).
                             Trained on noisy readings only. Run: `python train_version_c.py`
                             (writes to results/version_c/)
- weights/results_version_c.json   results of that run
  Offline estimates only; not run in Simulink.

Current-sensor sweep (step 5, offline)
- current_sensor_sweep.py    how much error on the load, tie-line and source current sensors the network
                             can take: fixed error 0 to 2 % (jitter 0.27 A) and jitter 0 to 1 A (fixed 0.5 %),
                             versions A and B, trained at the usual level and matched to each level.
                             Needs train_version_b.py and train_version_c.py. Run: `python current_sensor_sweep.py`
                             (writes to results/current_sensor_sweep/)
- weights/results_current_sensor_sweep.json   results of that run
  Offline estimates only; not run in Simulink. The error sizes are assumptions, not Hayla numbers.

Simulink runs after the sensor sweeps (step 6)
- export_version_a_noisy.py   trains version A on noisy readings (same recipe and seeds as train_version_b.py,
                              mean gap 0.0238 A at 0.5 % + jitter) and writes weights/nn_weights_version_a_noisy.json.
                              Run: `python export_version_a_noisy.py`
- ../../scripts/run_three_bus_nn_closed_loop_noise_v0_6.m  two additions: NOISE_FIXED_V (fixed error of the voltage
                              sensors on its own, default = NOISE_FIXED, so the older runs are unchanged) and the
                              self-check for the noisy version A. ARM=a_noisy added to the .sbatch.
  Arms: a_noisy (standard error); b_noisy with the current sensors at 1 % + 0.5 A and at 2 % + 1 A, voltages 0.5 %.
  Offline estimates for B: 0.042 A and 0.083 A (A: 0.045 and 0.089), against about 2.5 A with no injection.
- weights/results_simulink_noise_step6.json   Simulink closed-loop results of these arms (50 settings, 3 steps), with the
                              Step 3 arms b_noisy and a_clean for comparison. Mean gap over steps 1 to 3: A noisy 0.0240 A,
                              B noisy 0.0216 A, B at 1 % + 0.5 A 0.041 A, B at 2 % + 1 A 0.082 A (no injection 2.53 A).

Real recorded noise (step 7, offline)
- real_noise_replay.py   tests the noise-trained networks A and B against the real current noise in Phil's Rigol
                         screen-data recording (10-29 test, current probe, 0.5 ms per reading, 1.25 A per V as Phil
                         gave, scale not confirmed) instead of a bell curve. The recording is cut into 50 ms
                         windows (100 readings) and each current sensor draws one window. Also tests single
                         readings (no averaging). Needs the recording: python real_noise_replay.py --recording "<csv>"
- weights/results_real_noise_replay.json   results (mean gap A / B: bell curve 0.27 A 0.024 / 0.022; recorded
                         driven windows 0.017 / 0.014; recorded idle windows 0.016 / 0.012; single driven
                         readings with no averaging 0.109 / 0.113)
  Offline only. The recording is a current probe on the injection leg, not the load, tie or source sensors, and
  Phil considers that data obsolete.

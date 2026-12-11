"""Load, clean and split the three-bus v0.6 dataset, build the NN inputs and
estimate the source-current spread that a predicted injection would leave.

Data comes only from runs of Apoorv's v0.6 Simulink model (see
scripts/generate_three_bus_dataset_v0_6.m). One row = one 0.6 s run.
"""
import glob
import os

import numpy as np
import pandas as pd

LOAD = ['iLoad_A', 'iLoad_B', 'iLoad_C']
TIE = ['iTie_AB', 'iTie_BC', 'iTie_AC']
VBUS = ['vBus_A', 'vBus_B', 'vBus_C']      # bus voltage before injection
VT = ['VT_A', 'VT_B', 'VT_C']              # bus voltage after injection
ISRC = ['iSource_A', 'iSource_B', 'iSource_C']
TGT = ['tgt_A', 'tgt_B', 'tgt_C']          # label: injection that equalizes the sources
MAIN_RUNS = ['R0', 'R1', 'R2', 'R3', 'F1', 'F2']
NUDGE = 0.1                                # volts, size of the R1/R2 nudges

INPUT_NAMES = {
    'raw':  LOAD + TIE + VBUS + VT,
    'diff': LOAD + TIE + VBUS + ['VT-vBus_A', 'VT-vBus_B', 'VT-vBus_C'],
}


def read_dir(folder):
    files = sorted(glob.glob(os.path.join(folder, 'rows_task*.csv')))
    if not files:
        raise FileNotFoundError('no rows_task*.csv in ' + folder)
    return pd.concat([pd.read_csv(f) for f in files], ignore_index=True)


def clean(df):
    """Keep usable rows. If any main run (R0..R3, F1, F2) of a setting is
    unusable, its label is doubtful, so the whole setting is dropped."""
    bad = set(df.loc[(df.usable != 1) & df.run_id.isin(MAIN_RUNS), 'setting_id'])
    out = df[(df.usable == 1) & ~df.setting_id.isin(bad)].reset_index(drop=True)
    return out, sorted(bad)


def split_settings(df, n_val, seed=0):
    """Split by setting_id (never by row): the rows of one setting share a label."""
    ids = np.array(sorted(df.setting_id.unique()))
    rng = np.random.default_rng(seed)
    rng.shuffle(ids)
    val_ids = set(ids[:n_val])
    is_val = df.setting_id.isin(val_ids).to_numpy()
    return df[~is_val].reset_index(drop=True), df[is_val].reset_index(drop=True)


def make_inputs(df, variant):
    """12 inputs (version A). 'raw' = the voltage after injection as measured;
    'diff' = voltage after minus voltage before (same information, other form)."""
    base = df[LOAD + TIE + VBUS].to_numpy(float)
    after = df[VT].to_numpy(float)
    if variant == 'diff':
        after = after - df[VBUS].to_numpy(float)
    elif variant != 'raw':
        raise ValueError(variant)
    return np.hstack([base, after])


def make_targets(df):
    """The NN predicts q_A and q_B. q_C = -(q_A + q_B) (the three sum to zero)."""
    return df[['tgt_A', 'tgt_B']].to_numpy(float)


def sensitivities(df):
    """Per load setting, from the Simulink runs R0, R1, R2: the source currents
    with no injection (i0) and how they change per volt of the two nudge
    directions u1=[1,-1,0] (d1) and u2=[0,1,-1] (d2)."""
    out = {}
    for sid, g in df.groupby('setting_id'):
        r = g.set_index('run_id')
        if not {'R0', 'R1', 'R2'} <= set(r.index):
            continue
        i0 = r.loc['R0', ISRC].to_numpy(float)
        d1 = (r.loc['R1', ISRC].to_numpy(float) - i0) / NUDGE
        d2 = (r.loc['R2', ISRC].to_numpy(float) - i0) / NUDGE
        out[sid] = (i0, d1, d2)
    return out


def est_spread(setting_ids, qA, qB, sens):
    """Estimated source-current spread (max - min, in amps) if the injection
    q = [qA, qB, -(qA+qB)] were applied. q = x1*u1 + x2*u2 with x1 = qA and
    x2 = qA + qB. This is the same small-step model that made the labels, so
    it is an estimate; the Simulink closed loop is the real test."""
    spread = np.empty(len(qA))
    for k, sid in enumerate(setting_ids):
        i0, d1, d2 = sens[sid]
        i = i0 + qA[k] * d1 + (qA[k] + qB[k]) * d2
        spread[k] = i.max() - i.min()
    return spread

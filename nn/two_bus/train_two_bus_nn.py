"""
train_two_bus_nn.py - NN v1 for Apoorv's two-bus v0.5 model.

  inputs  : load current of bus 1 and bus 2 (A)
  output  : q (V) = injection at bus 1 (Converter 21). Bus 2 (Converter 12) gets -q.
  label   : the q that makes the two source currents equal, from the steady-state equations
            of his model (these matched his Simulink model to 0.006 A on 4 cases).
  models  : straight line (baseline), plain NN, and "straight line + small NN correction"
  choose  : lowest error on the VALIDATION set. Test sets are only read at the end.

Run:  python train_two_bus_nn.py        (needs numpy, scipy, scikit-learn)
Writes next to this file: two_bus_nn_v1.mat, two_bus_nn_v1.json, two_bus_results.json
"""
import json
import os
import warnings

import numpy as np
from scipy.io import savemat
from sklearn.exceptions import ConvergenceWarning
from sklearn.neural_network import MLPRegressor

warnings.filterwarnings("ignore", category=ConvergenceWarning)
HERE = os.path.dirname(os.path.abspath(__file__))

# ---- Apoorv's v0.5 parameters --------------------------------------------------------------
KS, RSAC, RA, RB, VBREF = 0.25, 1.16e-3, 12.5e-3, 9.4e-3, 48.0
E, RS, RT = 800.0, 0.08, 10e-3
IMAX = 125.0                                   # source current limit, A


# ---- steady state of his two-bus model (many rows at once) ---------------------------------
def network(v, q, iL):
    """v: (N,2) bus voltages, q: (N,) injection at bus 1, iL: (N,2) load currents."""
    inj = np.c_[q, -q]
    iT = ((v[:, 0] + inj[:, 0]) - (v[:, 1] + inj[:, 1])) / RT
    iF = np.c_[iL[:, 0] + iT, iL[:, 1] - iT]
    iS = iF.copy()
    for s in range(2):
        d = 1 - s                              # converter fed by bus s injects into bus d
        c = iF[:, d]
        vdc = (KS * VBREF + np.sqrt((KS * VBREF) ** 2 - 4 * RSAC * (inj[:, d] + RA * c) * c)) / 2
        m = (inj[:, d] + RA * c) / vdc
        iB = KS * m * c
        iS[:, s] += (RB * iB + VBREF) / v[:, s] * iB
    return v - (E - RS * iS), iS, iT


def newton(f, x):
    for _ in range(40):
        r = f(x)
        if np.abs(r).max() < 1e-9:
            return x
        J = np.stack([(f(x + 1e-6 * e) - r) / 1e-6 for e in np.eye(x.shape[1])], axis=2)
        x = x - np.linalg.solve(J, r[..., None])[..., 0]
    assert np.abs(f(x)).max() < 1e-7, "Newton did not converge"
    return x


def solve_equal(iL):
    """Injection q that makes the two source currents equal."""
    def f(x):
        r, iS, _ = network(x[:, :2], x[:, 2], iL)
        return np.c_[r, iS[:, 0] - iS[:, 1]]
    x = newton(f, np.tile([E, E, 0.0], (len(iL), 1)))
    _, iS, iT = network(x[:, :2], x[:, 2], iL)
    return x[:, 2], iS, iT


def solve_given(iL, q):
    """Source currents when the injection q is applied."""
    def f(v):
        return network(v, q, iL)[0]
    v = newton(f, np.full((len(iL), 2), E))
    return network(v, q, iL)[1]


def amps(kW):
    return np.asarray(kW, float) * 1000 / E


# ---- dataset -------------------------------------------------------------------------------
def sample(n, rng):
    """In-range loads, 0 to 100 kW per bus, keeping both sources inside 125 A."""
    n_u, n_b = int(0.7 * n), int(0.15 * n)
    uniform = rng.uniform(0, 100, (n_u, 2))
    base = rng.uniform(0, 100, (n_b, 1))
    balanced = np.clip(base + rng.normal(0, 3, (n_b, 2)), 0, 100)
    n_e = n - n_u - n_b
    extreme = np.c_[rng.uniform(0, 10, n_e), rng.uniform(80, 100, n_e)]
    swap = rng.random(n_e) < 0.5
    extreme[swap] = extreme[swap][:, ::-1]
    return np.r_[uniform, balanced, extreme]


def build(n, rng, kind="in"):
    keep_kW, keep_q, keep_iS = [], [], []
    total = 0
    while total < n:
        if kind == "in":
            kW = sample(n, rng)
        else:                                  # one bus above the training range
            kW = np.c_[rng.uniform(100, 150, n), rng.uniform(0, 90, n)]
            swap = rng.random(n) < 0.5
            kW[swap] = kW[swap][:, ::-1]
        q, iS, _ = solve_equal(amps(kW))
        ok = (np.abs(iS) <= IMAX).all(1)
        keep_kW.append(kW[ok]), keep_q.append(q[ok]), keep_iS.append(iS[ok])
        total += ok.sum()
    kW, q, iS = np.r_[tuple(keep_kW)], np.r_[tuple(keep_q)], np.r_[tuple(keep_iS)]
    pick = rng.permutation(len(q))[:n]
    return dict(kW=kW[pick], iL=amps(kW[pick]), q=q[pick], iS=iS[pick])


def main():
    rng = np.random.default_rng(1)
    data = build(30000, rng)
    train = {k: v[:24000] for k, v in data.items()}
    val = {k: v[24000:27000] for k, v in data.items()}
    test = {k: v[27000:] for k, v in data.items()}
    extrap = build(3000, rng, "extrap")
    print("rows: train %d, val %d, test %d, outside-range %d" %
          (len(train["q"]), len(val["q"]), len(test["q"]), len(extrap["q"])))
    print("injection labels: %.4f to %.4f V" % (train["q"].min(), train["q"].max()))

    x_mean, x_std = train["iL"].mean(0), train["iL"].std(0)
    A = np.c_[train["iL"], np.ones(len(train["q"]))]
    line = np.linalg.lstsq(A, train["q"], rcond=None)[0]          # w1, w2, constant

    def line_q(iL):
        return iL @ line[:2] + line[2]

    resid = train["q"] - line_q(train["iL"])
    r_mean, r_std = resid.mean(), resid.std()
    q_mean, q_std = train["q"].mean(), train["q"].std()

    def fit(hidden, residual, seed):
        target = (resid - r_mean) / r_std if residual else (train["q"] - q_mean) / q_std
        m = MLPRegressor(hidden_layer_sizes=hidden, activation="tanh", solver="adam",
                         learning_rate_init=3e-3, batch_size=256, max_iter=400, tol=1e-10,
                         n_iter_no_change=30, alpha=0.0, random_state=seed)
        m.fit((train["iL"] - x_mean) / x_std, target)
        m.residual = residual
        return m

    def predict(m, iL):
        out = m.predict((iL - x_mean) / x_std)
        if m.residual:
            return line_q(iL) + r_mean + r_std * out
        return q_mean + q_std * out

    def rms_mV(pred, split):
        return float(1e3 * np.sqrt(np.mean((pred - split["q"]) ** 2)))

    print("\nvalidation rms error (mV)")
    print("  %-18s %.5f" % ("straight line", rms_mV(line_q(val["iL"]), val)))
    fitted = {}
    for name, hidden, residual in [("plain_16x16", (16, 16), False), ("line+nn_8", (8,), True),
                                   ("line+nn_16x16", (16, 16), True)]:
        fitted[name] = fit(hidden, residual, 0)
        print("  %-18s %.5f" % (name, rms_mV(predict(fitted[name], val["iL"]), val)))
    best = min(fitted, key=lambda k: rms_mV(predict(fitted[k], val["iL"]), val))
    m = fitted[best]
    print("chosen by validation error:", best)
    seeds = [rms_mV(predict(fit(m.hidden_layer_sizes, m.residual, s), val["iL"]), val) for s in (1, 2)]
    print("same design, 2 more seeds: %s mV" % np.round(seeds, 5))

    # ---- judged by what the injection does to the two sources --------------------------------
    def judge(split, q):
        iS = solve_given(split["iL"], q)
        gap = np.abs(iS[:, 0] - iS[:, 1])
        return dict(q_err_mV_max=float(1e3 * np.abs(q - split["q"]).max()),
                    gap_A_max=float(gap.max()), gap_A_mean=float(gap.mean()))

    results = dict(chosen=best, seeds_val_rms_mV=seeds, line=line.tolist(), splits={})
    print("\nsource current gap |iS1 - iS2| when the injection is applied")
    for label, split in (("test", test), ("outside range", extrap)):
        results["splits"][label] = {
            "no injection": judge(split, np.zeros(len(split["q"]))),
            "straight line": judge(split, line_q(split["iL"])),
            "NN": judge(split, predict(m, split["iL"]))}
        print("[%s]" % label)
        for k, r in results["splits"][label].items():
            print("  %-14s max gap %9.5f A   mean gap %9.5f A   max injection error %8.4f mV" %
                  (k, r["gap_A_max"], r["gap_A_mean"], r["q_err_mV_max"]))

    # ---- cases to be run inside the Simulink model -------------------------------------------
    case_kW = np.array([[10, 90], [90, 10], [30, 70], [0, 100], [47, 83], [66, 21], [100, 60], [90, 90]], float)
    case_q = predict(m, amps(case_kW))
    case_iS_nn = solve_given(amps(case_kW), case_q)
    case_iS_zero = solve_given(amps(case_kW), np.zeros(len(case_kW)))
    check_iL = np.r_[amps(case_kW), amps([[50, 50], [12, 34]])]
    check_q = predict(m, check_iL)

    layers = list(zip(m.coefs_, m.intercepts_))
    mat = dict(n_layers=len(layers), x_mean=x_mean, x_std=x_std, line_w=line[:2], line_b=line[2],
               residual=int(m.residual),
               out_mean=r_mean if m.residual else q_mean, out_std=r_std if m.residual else q_std,
               case_kW=case_kW, case_q=case_q, case_iS_nn=case_iS_nn, case_iS_zero=case_iS_zero,
               check_iL=check_iL, check_q=check_q)
    for i, (W, b) in enumerate(layers, 1):
        mat["W%d" % i], mat["b%d" % i] = W, b
    savemat(os.path.join(HERE, "two_bus_nn_v1.mat"), mat)
    with open(os.path.join(HERE, "two_bus_nn_v1.json"), "w") as fh:
        json.dump({k: (np.asarray(v).tolist()) for k, v in mat.items()}, fh, indent=1)
    with open(os.path.join(HERE, "two_bus_results.json"), "w") as fh:
        json.dump(results, fh, indent=2)

    # ---- independent check of the exported file ----------------------------------------------
    saved = json.load(open(os.path.join(HERE, "two_bus_nn_v1.json")))
    z = (check_iL - saved["x_mean"]) / np.array(saved["x_std"])
    for i in range(1, saved["n_layers"] + 1):
        z = z @ np.array(saved["W%d" % i]).reshape(z.shape[1], -1) + np.array(saved["b%d" % i])
        if i < saved["n_layers"]:
            z = np.tanh(z)
    q = saved["out_mean"] + saved["out_std"] * z[:, 0]
    if saved["residual"]:
        q = q + check_iL @ np.array(saved["line_w"]) + saved["line_b"]
    print("\nexported file vs trained model, largest difference: %.2e V" % np.abs(q - check_q).max())
    print("\ncases for the Simulink run (kW1 kW2 | NN injection V | iS1 iS2 with NN | iS1 iS2 without)")
    for k, nnq, a, z0 in zip(case_kW, case_q, case_iS_nn, case_iS_zero):
        print("  %4.0f %4.0f | %+.5f | %8.3f %8.3f | %8.3f %8.3f" % (k[0], k[1], nnq, a[0], a[1], z0[0], z0[1]))
    print("straight line weights (mV/A): %.5f %.5f, constant %.5f mV" % tuple(1e3 * line))


if __name__ == "__main__":
    main()

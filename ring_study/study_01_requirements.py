"""
study_01_requirements.py - first discovery study for the new topology.

Question: what does a neural network for the ring-with-series-injectors need?
  1. Solver sanity checks (so the numbers can be trusted).
  2. Coupling: how strongly does one bus's load change the offsets everywhere?
  3. Size of the offsets and line currents vs line resistance (vs the injector range).
  4. How exact must the voltage be? (error tolerance)
  5. How exact must the load reading be? (error tolerance)

All inputs are ASSUMPTIONS to be replaced by real data (see ASSUMPTIONS below).
Run:  python study_01_requirements.py
Writes figures and results_step1.json next to this file.
"""
import json
import os
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

import ring_core as rc

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "results")
os.makedirs(OUT, exist_ok=True)

# ----------------------------- ASSUMPTIONS ---------------------------------
N = 10                    # buses in the ring
R_BASE = 1.5e-3           # ohm per line (Apoorv: about 1 to 2 milliohm)
P_LOW, P_HIGH = 10e3, 100e3   # W, random load range per bus (placeholder)
N_PATTERNS = 2000         # random load patterns
INJECTOR_RANGE_V = 7.5    # V, injector target in the controller material (provisional)
SENSOR_ERR_V = 0.005 * rc.V0  # V, Don's 0.5% sensor accuracy at 800 V = 4 V
SEED = 1
# ---------------------------------------------------------------------------

rng = np.random.default_rng(SEED)
results = {"assumptions": dict(N=N, R_BASE_ohm=R_BASE, load_range_W=[P_LOW, P_HIGH],
                               n_patterns=N_PATTERNS, injector_range_V=INJECTOR_RANGE_V,
                               sensor_error_V=SENSOR_ERR_V, seed=SEED)}

# Matplotlib style: white background, strong colours, thick lines
plt.rcParams.update({"figure.facecolor": "white", "axes.facecolor": "white",
                     "savefig.facecolor": "white", "axes.grid": True,
                     "grid.color": "#bbbbbb", "lines.linewidth": 2.4,
                     "font.size": 12, "axes.labelsize": 13, "axes.titlesize": 14})
BLACK, RED, BLUE, GREEN, ORANGE = "#000000", "#d62728", "#0044cc", "#007a33", "#e67300"

# ===================== 1. Sanity checks ====================================
print("== 1. Solver sanity checks")
# 3-bus hand case (loads 10, 50, 90 kW, 0.01 ohm lines): only a check of the solver.
P3 = np.array([10e3, 50e3, 90e3])
s3 = rc.solve_exact(P3, 0.01)
print("   3-bus offsets (V):", np.round(s3.dv, 4), " line currents (A):", np.round(s3.I_line, 2))
assert s3.converged
assert np.allclose(s3.dv, [0.1667, 0.0, -0.1667], atol=2e-3), "3-bus offsets differ from hand calculation"
assert np.allclose(s3.S, s3.S.mean(), atol=1e-3), "sources not equal"
assert abs(s3.S.sum() - (P3.sum() + s3.loss)) < 1e-3, "power balance broken"

P10 = rng.uniform(P_LOW, P_HIGH, N)
s10 = rc.solve_exact(P10, R_BASE)
lin10 = rc.solve_linear(P10, R_BASE)
print("   10-bus: converged =", s10.converged,
      " max |exact - linear| offset (V) = %.2e" % np.max(np.abs(s10.dv - lin10)),
      " source spread (W) = %.2e" % np.ptp(s10.S))
assert s10.converged and np.ptp(s10.S) < 1e-3
assert abs(s10.S.sum() - (P10.sum() + s10.loss)) < 1e-3
results["sanity"] = dict(ok=True,
                         max_exact_vs_linear_offset_V=float(np.max(np.abs(s10.dv - lin10))),
                         loss_W_example=float(s10.loss))

# ===================== 2. Coupling =========================================
print("== 2. Coupling between buses")
M = rc.sensitivity_matrix(N, R_BASE) * 1e3 * 1e3   # V/W -> mV per kW
diag = np.abs(np.diag(M)).mean()
off = np.abs(M - np.diag(np.diag(M)))
dist = np.array([[min((i - j) % N, (j - i) % N) for j in range(N)] for i in range(N)])
by_dist = {int(d): float(np.abs(M[dist == d]).mean()) for d in range(N // 2 + 1)}
print("   mean |effect| (mV per kW) by ring distance:", {k: round(v, 4) for k, v in by_dist.items()})
results["coupling_mV_per_kW_by_ring_distance"] = by_dist

fig, ax = plt.subplots(figsize=(7.2, 6))
im = ax.imshow(M, cmap="RdBu_r", vmin=-np.abs(M).max(), vmax=np.abs(M).max())
ax.set_xticks(range(N)); ax.set_yticks(range(N))
ax.set_xticklabels([f"{j+1}" for j in range(N)]); ax.set_yticklabels([f"{i+1}" for i in range(N)])
ax.set_xlabel("Bus whose load changes (+1 kW)")
ax.set_ylabel("Bus whose needed offset changes")
ax.set_title("Coupling: change in needed offset (mV) per +1 kW of load\n(10-bus ring, 1.5 mOhm lines)")
ax.grid(False)
cb = fig.colorbar(im, ax=ax); cb.set_label("mV per kW")
fig.tight_layout(); fig.savefig(os.path.join(OUT, "fig1_coupling.png"), dpi=160); plt.close(fig)

# ===================== 3. Offsets and currents vs R ========================
print("== 3. Needed offsets and line currents")
P_all = rng.uniform(P_LOW, P_HIGH, (N_PATTERNS, N))
r_grid = np.logspace(np.log10(0.5e-3), np.log10(10e-3), 12)
stats = {"r_ohm": r_grid.tolist(), "p50": [], "p95": [], "max": []}
for r in r_grid:
    Lp = np.linalg.pinv(rc.laplacian(N, r))
    dv = ((P_all.mean(1, keepdims=True) - P_all) / rc.V0) @ Lp.T
    dv -= dv.mean(1, keepdims=True)
    m = np.abs(dv).max(1)
    stats["p50"].append(float(np.percentile(m, 50)))
    stats["p95"].append(float(np.percentile(m, 95)))
    stats["max"].append(float(m.max()))
# Line currents do not depend on R when all lines are equal (Kirchhoff)
Lp = np.linalg.pinv(rc.laplacian(N, R_BASE))
dv = ((P_all.mean(1, keepdims=True) - P_all) / rc.V0) @ Lp.T
dv -= dv.mean(1, keepdims=True)
I_max = np.abs((rc.V0 + dv) - np.roll(rc.V0 + dv, -1, axis=1)).max(1) / R_BASE
cur = dict(p50=float(np.percentile(I_max, 50)), p95=float(np.percentile(I_max, 95)),
           max=float(I_max.max()))
idx = int(np.argmin(np.abs(r_grid - R_BASE)))
print("   at 1.5 mOhm: max offset p50/p95/max (V) = %.3f / %.3f / %.3f" %
      (stats["p50"][idx], stats["p95"][idx], stats["max"][idx]))
print("   largest line current p50/p95/max (A) = %.0f / %.0f / %.0f" % (cur["p50"], cur["p95"], cur["max"]))
results["offset_vs_R"] = stats
results["line_current_A_any_R"] = cur

fig, ax = plt.subplots(figsize=(8, 5.4))
ax.loglog(r_grid * 1e3, stats["p50"], color=BLUE, marker="o", label="median pattern")
ax.loglog(r_grid * 1e3, stats["p95"], color=GREEN, marker="s", label="95th percentile")
ax.loglog(r_grid * 1e3, stats["max"], color=BLACK, marker="^", label="worst of 2000")
ax.axhline(INJECTOR_RANGE_V, color=RED, ls="--", label="injector range 7.5 V (provisional)")
ax.axhline(SENSOR_ERR_V, color=ORANGE, ls="--", label="0.5% voltage-sensor error = 4 V")
ax.axvspan(1, 2, color="#cfe0ff", alpha=0.6, label="real line resistance (1-2 mOhm)")
ax.set_xlabel("Resistance of each ring line (mOhm)")
ax.set_ylabel("Largest offset needed on any bus (V)")
ax.set_title("Offsets needed to equalise source power\n(10 buses, random loads 10-100 kW)")
ax.legend(loc="center left", bbox_to_anchor=(0.0, 0.62), fontsize=10, framealpha=0.95)
fig.tight_layout(); fig.savefig(os.path.join(OUT, "fig2_offsets_vs_resistance.png"), dpi=160); plt.close(fig)

# ===================== 4. Voltage error tolerance ==========================
print("== 4. How exact must the voltage be?")
sub = P_all[:200]
sig_v = np.logspace(-4, 0.7, 14)  # 0.1 mV .. 5 V
imb_v, ierr_v = [], []
for s in sig_v:
    imb, ier = [], []
    for P in sub:
        dv_ok = rc.solve_linear(P, R_BASE)
        dv_bad = dv_ok + rng.normal(0, s, N)
        S = rc.source_power(dv_bad, P, R_BASE)
        imb.append(np.std(S))                              # W
        i_ok = rc.line_currents(rc.V0 + dv_ok, R_BASE)
        i_bad = rc.line_currents(rc.V0 + dv_bad, R_BASE)
        ier.append(np.max(np.abs(i_bad - i_ok)))
    imb_v.append(float(np.mean(imb)) / 1e3)                 # kW
    ierr_v.append(float(np.mean(ier)))                      # A
v_tol = {"sigma_V": sig_v.tolist(), "imbalance_kW": imb_v, "max_line_current_error_A": ierr_v}
results["voltage_error_tolerance"] = v_tol
for target_a in (5, 20):
    k = int(np.argmin(np.abs(np.array(ierr_v) - target_a)))
    print("   line-current error ~%d A needs voltage error about %.1f mV" % (target_a, sig_v[k] * 1e3))

# ===================== 5. Load-reading error tolerance =====================
print("== 5. How exact must the load reading be?")
sig_rel = np.array([0.001, 0.005, 0.01, 0.02, 0.05])
imb_p = []
for s in sig_rel:
    imb = []
    for P in sub:
        P_read = P * (1 + rng.normal(0, s, N))
        dv = rc.solve_linear(P_read, R_BASE)
        imb.append(np.std(rc.source_power(dv, P, R_BASE)))
    imb_p.append(float(np.mean(imb)) / 1e3)
results["load_reading_error_tolerance"] = {"sigma_relative": sig_rel.tolist(),
                                           "imbalance_kW": imb_p,
                                           "mean_load_kW": float(sub.mean() / 1e3)}
print("   mean load per bus: %.1f kW" % (sub.mean() / 1e3))
for s, i in zip(sig_rel, imb_p):
    print("   load-reading error %.1f%% -> source imbalance (std) %.2f kW" % (s * 100, i))

fig, axs = plt.subplots(1, 2, figsize=(13, 5.2))
ax = axs[0]
ax.loglog(sig_v * 1e3, ierr_v, color=BLUE, marker="o")
ax.axvline(SENSOR_ERR_V * 1e3, color=ORANGE, ls="--", label="0.5% sensor error (4 V)")
ax.axvline(INJECTOR_RANGE_V * 1e3, color=RED, ls="--", label="injector range (7.5 V)")
ax.set_xlabel("Error in the voltage setting on each bus (mV, random)")
ax.set_ylabel("Resulting worst line-current error (A)")
ax.set_title("Voltage precision needed")
ax.legend(fontsize=10, loc="upper left")
ax = axs[1]
ax.plot(sig_rel * 100, imb_p, color=GREEN, marker="s")
ax.set_xlabel("Error in the load reading (% of reading, random)")
ax.set_ylabel("Source power imbalance, std (kW)")
ax.set_title("Load-reading precision needed")
fig.tight_layout(); fig.savefig(os.path.join(OUT, "fig3_error_tolerance.png"), dpi=160); plt.close(fig)

with open(os.path.join(OUT, "results_step1.json"), "w") as f:
    json.dump(results, f, indent=2)
print("Done. Files written to", OUT)

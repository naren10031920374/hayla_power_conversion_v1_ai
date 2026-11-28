"""
three_bus_ring_reference.py - Python reference for the v0.3 three-bus ring model.

Purpose
-------
The Simulink model v0.3 (three copies of the v0.2 five-state injector plant joined by
a three-line ring and constant-power bus loads) is checked against this file. It uses
EXACTLY the equations in docs/modeling/PLANT_ODE_SPEC.md (per bus) and
docs/modeling/THREE_BUS_RING_SPEC.md (network). Nothing here changes the plant.

Run:  python three_bus_ring_reference.py                      (example scenario, writes three_bus_ring_reference.json)
      python three_bus_ring_reference.py routing_55_17_26     (writes three_bus_ring_reference_routing_55_17_26.json)
The scenario can also be given with the environment variable RING_SCENARIO (same names as init_hyala_three_bus_ring.m).
Needs numpy and scipy only.
"""
import json
import os
import numpy as np
from scipy.integrate import solve_ivp

# ---- Plant parameters: same values and status as parameters/init_hyala_averaged_plant.m
P = dict(VBus=800.0, VSeriesBus=800.0, LB=200e-6 / 3, CB=3000e-6,
         RB=9.4e-3, KS=0.25, RSAC=1.16e-3, CDC=10e-3, LA=400e-6, RA=12.5e-3, CInj=100e-6)

# ---- Ring scenario (new, documented in THREE_BUS_RING_SPEC.md)
RING = dict(
    N=3,
    R_line=0.01,                       # ohm per line (Apoorv's 3-bus example value)
    PLoad=np.array([10e3, 50e3, 90e3]),  # W, constant-power loads (Apoorv's example)
    vInj_base=7.209,                   # V, PSIM reference injection level (mean over the three buses)
    vB_ref=48.0,                       # V, buck output reference (confirmed value)
    i48Load=np.zeros(3),               # A, optional local 48 V load, OFF by default
    load_law="constant_current",       # 'constant_current' (default), 'resistive' or 'constant_power'
)

# Load scenarios (W). Names match init_hyala_three_bus_ring.m.
SCENARIOS = {
    "example_10_50_90": [10e3, 50e3, 90e3],
    "routing_55_17_26": [55e3, 17e3, 26e3],
    "routing_130_40_60": [130e3, 40e3, 60e3],
}
DEFAULT_SCENARIO = "example_10_50_90"


def bus_load_current(V, ring=RING):
    """Bus load law (kept OUTSIDE the plant, as AGENTS.md requires). P_k is the nominal power at V_nom."""
    Vnom = P["VSeriesBus"] + ring["vInj_base"]
    Pl = ring["PLoad"]
    law = ring["load_law"]
    if law == "constant_current":
        return Pl / Vnom                  # fixed current, equals P_k/Vnom
    if law == "resistive":
        return V * Pl / Vnom ** 2         # R_k = Vnom^2 / P_k
    if law == "constant_power":
        return Pl / V
    raise ValueError(law)


def laplacian(R):
    g = 1.0 / R
    return g * np.array([[2.0, -1.0, -1.0], [-1.0, 2.0, -1.0], [-1.0, -1.0, 2.0]])


def network(vInj, ring=RING):
    """Ring network: bus voltages, line currents (1->2, 2->3, 3->1), load currents, source currents."""
    V = P["VSeriesBus"] + np.asarray(vInj, float)
    R = ring["R_line"]
    iLine = np.array([(V[0] - V[1]) / R, (V[1] - V[2]) / R, (V[2] - V[0]) / R])
    iBusLoad = bus_load_current(V, ring)
    iSrc = np.array([iBusLoad[0] + iLine[0] - iLine[2],
                     iBusLoad[1] + iLine[1] - iLine[0],
                     iBusLoad[2] + iLine[2] - iLine[1]])
    return V, iLine, iBusLoad, iSrc


def design_offsets(ring=RING):
    """Injection voltages that make every bus node deliver the same power S = V_i * iSrc_i."""
    Pl = ring["PLoad"]
    V0b = P["VSeriesBus"] + ring["vInj_base"]
    L = laplacian(ring["R_line"])
    dv = np.linalg.pinv(L) @ ((Pl.mean() - Pl) / V0b)
    dv -= dv.mean()
    s = Pl.mean()
    x = np.concatenate([dv, [s]])
    for _ in range(50):
        def F(x):
            V = V0b + x[:3]
            S = V * (bus_load_current(V, ring) + L @ V)
            return np.concatenate([(S - x[3]) / 1e3, [x[:3].mean()]])
        f = F(x)
        J = np.zeros((4, 4))
        for k in range(4):
            h = 1e-6 * max(1.0, abs(x[k]))
            xp = x.copy(); xp[k] += h
            J[:, k] = (F(xp) - f) / h
        step = np.linalg.solve(J, -f)
        x += step
        if np.max(np.abs(step)) < 1e-13:
            break
    return x[:3], x[3]


def bus_equilibrium(iA0, vInj0, i48Load0=0.0):
    """Per-bus steady state of the five-state plant (PLANT_ODE_SPEC.md 'Steady-state equations')."""
    a = P["RSAC"] * iA0
    b = -P["KS"] * RING["vB_ref"]
    c = vInj0 + P["RA"] * iA0
    m0 = (-b - np.sqrt(b * b - 4 * a * c)) / (2 * a)     # smaller root, |m0| < 1
    vB0 = RING["vB_ref"]
    iSAC_out0 = m0 * iA0
    vDC0 = P["KS"] * vB0 - P["RSAC"] * iSAC_out0
    iB0 = P["KS"] * iSAC_out0 + i48Load0
    dB0 = (P["RB"] * iB0 + vB0) / P["VBus"]
    dA0 = (m0 + 1.0) / 2.0
    return dict(m0=m0, dB=dB0, dA=dA0, x0=[iB0, vB0, vDC0, iA0, vInj0])


def design():
    dv, S = design_offsets()
    vInj = RING["vInj_base"] + dv
    V, iLine, iBusLoad, iSrc = network(vInj)
    buses = [bus_equilibrium(iSrc[k], vInj[k], RING["i48Load"][k]) for k in range(3)]
    return dict(dv=dv, S_target=S, vInj=vInj, V=V, iLine=iLine, iBusLoad=iBusLoad, iSrc=iSrc, buses=buses)


def rhs(t, X, dB, dA):
    X = X.reshape(3, 5)
    vInj = X[:, 4]
    V, iLine, iBusLoad, iSrc = network(vInj)
    out = np.zeros((3, 5))
    for k in range(3):
        iB, vB, vDC, iA, vI = X[k]
        m = 2 * dA[k] - 1
        iSACout = (P["KS"] * vB - vDC) / P["RSAC"]
        out[k, 0] = (dB[k] * P["VBus"] - P["RB"] * iB - vB) / P["LB"]
        out[k, 1] = (iB - P["KS"] * iSACout - RING["i48Load"][k]) / P["CB"]
        out[k, 2] = (iSACout - m * iA) / P["CDC"]
        out[k, 3] = (m * vDC - P["RA"] * iA - vI) / P["LA"]
        out[k, 4] = (iA - iSrc[k]) / P["CInj"]
    return out.ravel()


def jacobian(X, dB, dA):
    n = X.size
    J = np.zeros((n, n))
    f0 = rhs(0, X, dB, dA)
    for k in range(n):
        h = 1e-6 * max(1.0, abs(X[k]))
        Xp = X.copy(); Xp[k] += h
        J[:, k] = (rhs(0, Xp, dB, dA) - f0) / h
    return J


def summarize(X, dB, dA):
    X = X.reshape(3, 5)
    V, iLine, iBusLoad, iSrc = network(X[:, 4])
    return dict(vInj=X[:, 4].tolist(), vOut=V.tolist(), iLine=iLine.tolist(), iBusLoad=iBusLoad.tolist(),
                iSrc=iSrc.tolist(), S_node=(V * iSrc).tolist(), S_series_source=(P["VSeriesBus"] * iSrc).tolist(),
                iA=X[:, 3].tolist(), vDC=X[:, 2].tolist(), vB=X[:, 1].tolist(), iB=X[:, 0].tolist())


def eig_for_law(law):
    """Eigenvalues of the open-loop coupled system at the designed equilibrium for one load law."""
    old = RING["load_law"]
    RING["load_law"] = law
    d = design()
    dB = np.array([b["dB"] for b in d["buses"]]); dA = np.array([b["dA"] for b in d["buses"]])
    X0 = np.array([b["x0"] for b in d["buses"]]).ravel()
    ev = np.linalg.eigvals(jacobian(X0, dB, dA))
    out = dict(max_real=float(np.max(ev.real)), min_real=float(np.min(ev.real)),
               max_abs_derivative=float(np.max(np.abs(rhs(0, X0, dB, dA)))))
    RING["load_law"] = old
    return out


def main():
    import sys
    scenario = sys.argv[1] if len(sys.argv) > 1 else (os.environ.get("RING_SCENARIO") or DEFAULT_SCENARIO)
    if scenario not in SCENARIOS:
        raise SystemExit("Unknown scenario %r. Use one of: %s" % (scenario, ", ".join(SCENARIOS)))
    RING["PLoad"] = np.array(SCENARIOS[scenario], float)
    d = design()
    dB = np.array([b["dB"] for b in d["buses"]])
    dA = np.array([b["dA"] for b in d["buses"]])
    X0 = np.array([b["x0"] for b in d["buses"]]).ravel()
    res = dict(design={k: (v.tolist() if hasattr(v, "tolist") else v) for k, v in d.items() if k != "buses"},
               buses=[{k: (list(v) if isinstance(v, (list, np.ndarray)) else float(v)) for k, v in b.items()} for b in d["buses"]])

    # 1) equilibrium residual: derivatives at the designed point must be ~0
    f0 = rhs(0, X0, dB, dA)
    res["equilibrium_max_abs_derivative"] = float(np.max(np.abs(f0)))

    # 2) stiffness: eigenvalues of the open-loop coupled system at the equilibrium
    ev = np.linalg.eigvals(jacobian(X0, dB, dA))
    res["eig_max_real"] = float(np.max(ev.real))
    res["eig_min_real"] = float(np.min(ev.real))
    res["eig_fastest_time_constant_s"] = float(1.0 / abs(np.min(ev.real)))
    res["eig_slowest_stable_time_constant_s"] = float(1.0 / abs(max(e.real for e in ev if e.real < -1e-9)))

    res["load_law"] = RING["load_law"]
    res["scenario"] = scenario
    loadP = d["iBusLoad"] * d["V"]          # W actually drawn by each bus load (constant current)
    nodeP = d["V"] * d["iSrc"]
    res["load_power_kW"] = (loadP / 1e3).tolist()
    res["ring_flow_into_bus_kW"] = ((loadP - nodeP) / 1e3).tolist()     # positive = bus receives from the ring
    res["peak_source_kW"] = float(nodeP.max() / 1e3)
    res["peak_alone_kW"] = float(loadP.max() / 1e3)
    res["saving_percent"] = float(100 * (1 - nodeP.max() / loadP.max()))
    res["stability_by_load_law"] = {law: eig_for_law(law) for law in ("constant_current", "resistive", "constant_power")}

    # 3) hold-at-equilibrium run (0.05 s)
    sol = solve_ivp(rhs, (0, 0.05), X0, args=(dB, dA), method="Radau", rtol=1e-10, atol=1e-12)
    res["hold_final"] = summarize(sol.y[:, -1], dB, dA)
    res["hold_max_state_drift"] = float(np.max(np.abs(sol.y[:, -1] - X0)))

    # 4) zero-energy startup (like v0.1) to 0.75 s: does the open-loop ring settle on the design?
    sol0 = solve_ivp(rhs, (0, 0.75), np.zeros(15), args=(dB, dA), method="Radau", rtol=1e-8, atol=1e-10)
    res["startup_final"] = summarize(sol0.y[:, -1], dB, dA)
    res["startup_max_abs_error_vs_design"] = float(np.max(np.abs(sol0.y[:, -1] - X0)))
    res["startup_nfev"] = int(sol0.nfev)

    # 5) how hard is the stiffness for a non-stiff solver? (ode45-like Dormand-Prince)
    import time
    t0 = time.time()
    sol45 = solve_ivp(rhs, (0, 0.01), X0 * 0.999, args=(dB, dA), method="RK45", rtol=1e-6, atol=1e-8, max_step=1e-5)
    res["rk45_steps_for_10ms"] = int(len(sol45.t))
    res["rk45_seconds_for_10ms"] = float(time.time() - t0)
    t0 = time.time()
    solr = solve_ivp(rhs, (0, 0.01), X0 * 0.999, args=(dB, dA), method="Radau", rtol=1e-6, atol=1e-8, max_step=1e-5)
    res["radau_steps_for_10ms"] = int(len(solr.t))

    here = os.path.dirname(os.path.abspath(__file__))
    fname = "three_bus_ring_reference.json" if scenario == DEFAULT_SCENARIO else "three_bus_ring_reference_%s.json" % scenario
    with open(os.path.join(here, fname), "w") as fh:
        json.dump(res, fh, indent=2)

    np.set_printoptions(precision=6, suppress=True, linewidth=120)
    print("scenario:                   ", scenario, " loads (kW):", RING["PLoad"] / 1e3)
    print("design offsets dv (V):      ", d["dv"])
    print("injection vInj (V):         ", d["vInj"])
    print("bus voltage vOut (V):       ", d["V"])
    print("line currents 1>2,2>3,3>1:  ", d["iLine"])
    print("bus load current (A):       ", d["iBusLoad"])
    print("source current iSrc (A):    ", d["iSrc"])
    print("node power V*iSrc (kW):     ", d["V"] * d["iSrc"] / 1e3, " target", d["S_target"] / 1e3)
    for k, b in enumerate(d["buses"]):
        print("bus%d: m0=%.6f dB=%.6f dA=%.6f x0=%s" % (k + 1, b["m0"], b["dB"], b["dA"], np.array(b["x0"])))
    print("max |dx/dt| at design:      ", res["equilibrium_max_abs_derivative"])
    print("eig real range:             ", res["eig_min_real"], res["eig_max_real"])
    print("fastest / slowest time const:", res["eig_fastest_time_constant_s"], res["eig_slowest_stable_time_constant_s"])
    for law, e in res["stability_by_load_law"].items():
        print("load law %-17s largest eig real part %+12.3f   (smallest %+.0f)" % (law, e["max_real"], e["min_real"]))
    print("hold drift:                 ", res["hold_max_state_drift"])
    print("startup max error vs design:", res["startup_max_abs_error_vs_design"])
    print("startup final iSrc:", np.array(res["startup_final"]["iSrc"]), " S_node kW:", np.array(res["startup_final"]["S_node"]) / 1e3)
    print("RK45 steps for 10 ms: %d (%.1f s) vs Radau %d" % (res["rk45_steps_for_10ms"], res["rk45_seconds_for_10ms"], res["radau_steps_for_10ms"]))


if __name__ == "__main__":
    main()

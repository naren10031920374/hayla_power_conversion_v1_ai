"""
ring_core.py - steady-state DC power flow of a ring of buses (ideal sources).

Model (kept deliberately simple, all values SI):
  * N buses in a ring. Line k joins bus k and bus (k+1) mod N, resistance r[k].
  * Bus i has a source (AC/DC converter plus series injector) whose terminal
    voltage is V_i = V0 + dv_i. The offset dv_i is the knob we can turn.
  * Bus i has a constant-power load P_i.
  * Source power S_i = V_i * (load current + current pushed into the ring)
                     = P_i + V_i * (L @ V)_i, with L the weighted ring Laplacian.
  * Goal used here: every source delivers the same power (the example Apoorv gave).
  * One extra equation fixes the common voltage level: mean(dv) = 0.
    (Shifting all voltages together changes almost nothing, so without this
    the answer would not be unique.)

No dynamics, no converter limits. This is the "physics only" layer.
"""
from dataclasses import dataclass
import numpy as np
from scipy.optimize import root

V0 = 800.0  # V, nominal bus voltage


def laplacian(n, r):
    """Weighted Laplacian (siemens) of a ring. r: scalar or length-n array of ohms."""
    r = np.full(n, float(r)) if np.isscalar(r) else np.asarray(r, float)
    g = 1.0 / r
    L = np.zeros((n, n))
    for k in range(n):
        a, b = k, (k + 1) % n
        L[a, a] += g[k]
        L[b, b] += g[k]
        L[a, b] -= g[k]
        L[b, a] -= g[k]
    return L


def line_currents(V, r):
    """Current on line k, positive from bus k to bus k+1 (A)."""
    n = len(V)
    r = np.full(n, float(r)) if np.isscalar(r) else np.asarray(r, float)
    return (V - np.roll(V, -1)) / r


def source_power(dv, P, r):
    """Power (W) each source delivers for offsets dv (V) and loads P (W)."""
    n = len(P)
    V = V0 + np.asarray(dv, float)
    L = laplacian(n, r)
    return np.asarray(P, float) + V * (L @ V)


@dataclass
class RingSolution:
    dv: np.ndarray        # V, offsets
    S: np.ndarray         # W, power from each source
    I_line: np.ndarray    # A, line currents (bus k -> k+1)
    loss: float           # W, line losses
    converged: bool


def solve_linear(P, r):
    """Small-offset (DC power flow) answer: L dv = (Sbar - P)/V0, mean(dv)=0."""
    P = np.asarray(P, float)
    L = laplacian(len(P), r)
    dv = np.linalg.pinv(L) @ ((P.mean() - P) / V0)
    return dv - dv.mean()


def solve_exact(P, r):
    """Exact answer for constant-power loads (Newton, started from the linear answer)."""
    P = np.asarray(P, float)
    n = len(P)
    L = laplacian(n, r)

    def F(x):
        dv, s_kw = x[:n], x[n]
        V = V0 + dv
        S = P + V * (L @ V)
        return np.concatenate([(S - s_kw * 1e3) / 1e3, [dv.mean()]])

    dv0 = solve_linear(P, r)
    x0 = np.concatenate([dv0, [P.mean() / 1e3]])
    sol = root(F, x0, method="hybr", tol=1e-13)
    dv = sol.x[:n]
    V = V0 + dv
    S = P + V * (L @ V)
    I = line_currents(V, r)
    rr = np.full(n, float(r)) if np.isscalar(r) else np.asarray(r, float)
    return RingSolution(dv, S, I, float(np.sum(I ** 2 * rr)), bool(sol.success))


def sensitivity_matrix(n, r):
    """d(dv)/d(P) in volts per watt (linear model). Column j = effect of load j."""
    L = laplacian(n, r)
    Lp = np.linalg.pinv(L)
    # dv = Lp @ ((mean(P) - P)/V0)  ->  d dv / dP = Lp @ (1/n * 1 1^T - I)/V0
    M = Lp @ (np.ones((n, n)) / n - np.eye(n)) / V0
    return M

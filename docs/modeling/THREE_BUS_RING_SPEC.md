# Three-Bus Ring Model v0.3 Specification

Status: DRAFT for review. Branch `naren-nn-limiter` only. Not pushed to, and not
intended for, the upstream repository.

## Purpose and scope

v0.3 joins three copies of the unchanged v0.2 single-bus injector plant with a
three-line DC ring and bus loads. It is an open-loop study model for finding what
a neural network for the new topology needs. It is not a validated design.

One modeling-level change is made: the plants are coupled through a ring network.
Nothing inside the plant changes (equations, signs, states, ports, parameter names).
The only edits to the copied plants are the integrator initial-condition
expressions (`x0b(k).*`) and the logged signal names (suffix `_b1`, `_b2`, `_b3`).

Not in scope, per AGENTS.md: controllers, closed-loop tuning, linearization,
switching-level validation, dynamics of the ring lines (no inductance or capacitance).

## Authoritative sources

1. `PLANT_ODE_SPEC.md`: each bus, unchanged.
2. This file: the ring network, the load law, the equilibrium design procedure.
3. `NOMINAL_PARAMETERS.md` and `parameters/init_hyala_averaged_plant.m`: plant values
   and their status. Provisional values stay provisional.

## Hierarchy

```text
Model
├─ Scenario Commands        dB, dA per bus (6 constants)
├─ Scenario Disturbances    VBus and optional local 48 V load per bus (6 constants)
├─ Averaged Plant Bus 1..3  exact copies of the v0.2 Averaged Plant
├─ Ring Network
│  ├─ Ring Line Currents    iLine_12, iLine_23, iLine_31
│  ├─ Bus Loads             iBusLoad_b1..b3 (the load law lives only here)
│  └─ Source Current Balance iSrc_b1..b3
├─ Select vOut b1..b3       bus selectors that read vOut from each plant bus
└─ Results and Logging
```

Seven subsystems at the root (limit seven). Depth: root plus three levels, as in v0.2.

## Network equations

Bus k = 1, 2, 3. Each plant keeps `vOut_k = VSeriesBus + vInj_k`.

```text
iLine_12 = (vOut_1 - vOut_2)/R_line      positive from bus 1 to bus 2
iLine_23 = (vOut_2 - vOut_3)/R_line
iLine_31 = (vOut_3 - vOut_1)/R_line

iSrc_1 = iBusLoad_1 + iLine_12 - iLine_31
iSrc_2 = iBusLoad_2 + iLine_23 - iLine_12
iSrc_3 = iBusLoad_3 + iLine_31 - iLine_23

plant iLoad_k = iSrc_k
```

`iSrc_k` is the current through the series path of bus k, which is the plant
`iLoad` input (current drawn from the injection-capacitor node). There is no
algebraic loop: `vOut_k` comes from the state `vInj_k`.

Node power used for the working goal: `S_k = vOut_k * iSrc_k`. The power delivered by
the 800 V series source alone is `VSeriesBus * iSrc_k`; the two differ by
`vInj_k * iSrc_k`, about 0.9 %. Which one counts as "source power" is an open question.

## Load law (decision)

The plant spec lists three load choices, kept outside the plant. v0.3 uses a
constant current per bus, `iBusLoad_k = PLoad_k / Vnom`, with `Vnom = VSeriesBus + vInj_base`.

Reason (Python reference, `reference/three_bus_ring_reference.py`), largest eigenvalue
real part of the open-loop coupled system at the designed equilibrium:

| Load law | Largest real part (1/s) | Result |
|---|---:|---|
| constant current | -16.0 | stable |
| resistive | -41.3 | stable |
| constant power | +367.3 | unstable, grows in about 3 ms |

With a constant-power load a rise in `vInj` lowers the load current, which charges the
injection capacitor further. Holding `vInj` needs a closed-loop voltage controller,
which is not authorized yet. Only the `Bus Loads` subsystem has to change to try
another law (it would then also need the `vOut` inputs).

## Equilibrium design (Step 2 of the workflow)

Working goal, NOT a confirmed control goal: every bus node delivers the same power.
Unknowns: three injection offsets `dv_k` and the common power `S`; one extra equation
`mean(dv) = 0`. Newton solve in `init_hyala_three_bus_ring.m`.

Per bus, with `iA0 = iSrc_k`, `vB0 = vB_ref = 48 V`:

```text
RSAC*iA0*m0^2 - KS*vB0*m0 + (vInj0 + RA*iA0) = 0     (smaller root)
vDC0 = KS*vB0 - RSAC*m0*iA0
iB0  = KS*m0*iA0 + i48Load0
dB0  = (RB*iB0 + vB0)/VBus
dA0  = (m0 + 1)/2
```

Result for PLoad = 10, 50, 90 kW, R_line = 0.01 ohm, vInj_base = 7.209 V:

| Quantity | Bus 1 | Bus 2 | Bus 3 |
|---|---:|---:|---:|
| injection offset (V) | +0.165136 | 0.000000 | -0.165136 |
| vInj (V) | 7.374136 | 7.209000 | 7.043864 |
| load current (A) | 12.388 | 61.942 | 111.495 |
| source current iSrc (A) | 61.929 | 61.942 | 61.954 |
| node power (kW) | 50.000 | 50.000 | 50.000 |
| m0 | 0.681804 | 0.667944 | 0.654087 |
| dB0 | 0.060124 | 0.060122 | 0.060119 |
| dA0 | 0.840902 | 0.833972 | 0.827043 |

Line currents 1>2, 2>3, 3>1: 16.514, 16.514, -33.027 A (33.0 A flows directly 1 to 3,
16.5 A the long way). The hand check at 800 V gave 0.167 V and 33.3 / 16.7 A; the small
difference is the 807 V base level (same physics). Held at this point the 15 states
change by about 1e-12; a zero-energy start settles to the design (largest state error 4e-4 in its own unit).

## Load scenarios (added 2026-11-28)

The built model does not contain the loads. It reads `ring.iBusLoad`, `ring.dB`, `ring.dA` and the initial states `x0b(k)` from `parameters/init_hyala_three_bus_ring.m`, so a new load case needs no rebuild. The case is chosen with the environment variable `RING_SCENARIO` (unset = `example_10_50_90`, identical to v0.3 as released). Each scenario has its own Python reference file, `reference/three_bus_ring_reference_<scenario>.json`, and the check script compares the Simulink design against the matching file.

| Scenario | Loads (kW) | Each source delivers (kW) | Ring flow into each bus (kW, + = receives) | Max line current (A) | Peak source: ring vs alone (kW) | Saving |
|---|---|---|---|---|---|---|
| `example_10_50_90` | 10 / 50 / 90 | 50.0 | -40 / 0 / +40 | 33.0 | 50 vs 90 | 44% |
| `routing_55_17_26` | 55 / 17 / 26 | 32.67 | +22.3 / -15.7 / -6.7 | 15.7 | 32.7 vs 55 | 41% |
| `routing_130_40_60` | 130 / 40 / 60 | 76.67 | +53.3 / -36.7 / -16.7 | 37.2 | 76.7 vs 130 | 41% |

Saving = 1 - (peak source power with the ring) / (biggest load without the ring). It assumes identical sources, an ideal ring and no losses. Source current at `routing_55_17_26` is about 40.5 A per bus, the operating point the plant was matched to; the example case runs it at about 62 A.

Status (2026-11-28, Great Lakes, MATLAB R2025b, jobs 66949382 and 66949384): `routing_55_17_26` and `example_10_50_90` pass inspection and the open-loop check in Simulink and match the Python reference (`PYTHON_REFERENCE_CHECKED=1`). `routing_130_40_60` has a Python reference but has not been run in Simulink.

| Simulink result | `routing_55_17_26` | `example_10_50_90` |
|---|---|---|
| Node power per bus (kW) | 32.6667 / 32.6667 / 32.6667 | 50.0000 / 50.0000 / 50.0000 |
| Ring flow into each bus (kW) | +22.327 / -15.665 / -6.666 | -39.998 / 0.000 / +39.982 |
| Line currents 1>2, 2>3, 3>1 (A) | -15.689 / 3.716 / 11.973 | 16.514 / 16.514 / -33.027 |
| Source current per bus (A) | 40.473 / 40.465 / 40.467 | 61.929 / 61.942 / 61.955 |
| Injection offsets (V) | -0.0922 / +0.0647 / +0.0275 | +0.1651 / 0 / -0.1651 |
| Saving (peak source vs biggest load drawn) | 40.60% | 44.43% |
| Max relative state drift | 8.9e-14 | 4.6e-14 |

The model starts at the designed equilibrium, so this check shows the ring and plants hold that point and agree with the reference. The design itself (injection offsets) is solved in `init_hyala_three_bus_ring.m`, not found by the model. Percentages use the load power actually drawn at the bus voltage (constant-current law), so they differ slightly from the nominal 44% and 41%.

## Parameters and status

| Item | Value | Status |
|---|---|---|
| R_line | 0.01 ohm | PROVISIONAL, Apoorv's example (real tie about 1-2 mohm) |
| PLoad | 10, 50, 90 kW | PROVISIONAL, Apoorv's example |
| vInj_base | 7.209 V | PSIM reference, as in v0.1/v0.2 |
| vB_ref | 48 V | confirmed |
| i48Load | 0 A on every bus | open decision; kept visible in Scenario Disturbances |
| VBus per bus | 800 V constant | v0.2 constant disturbance, not tied to the bus voltage |
| Plant values | unchanged | as in NOMINAL_PARAMETERS.md, provisional ones stay provisional |

## Solver

`ode15s` (stiff), RelTol 1e-6, AbsTol 1e-8, MaxStep 1e-4 s. The ring lines create a mode
near -3.0e6 1/s (about 0.33 microseconds). In the Python reference a non-stiff method
needed 9064 steps for 10 ms against 1003 for a stiff one. v0.1/v0.2 stay on `ode45`.

## Documented deviations from the profile and the standard

1. Scenario Inputs is split into Commands and Disturbances so each interface has
   six signals (Standard 4.7) and no signal fans out to more than two places.
2. Root Bus Selectors read `vOut` from the plant bus; the plant public interface is unchanged.
3. Solver changed from `ode45` to `ode15s` (stiffness above).
4. Known review item: a three-node ring cannot be drawn without one line crossing in
   `Ring Line Currents` and `Source Current Balance` (Standard 3.4). Check in the visual review.

## Acceptance

`inspect_three_bus_ring_model_v0_3.m`: 15 integrators, expressions and signs on all three
plants and the network, solver, compilation, objective style checker.
`check_three_bus_ring_v0_3.m`: model holds the designed equilibrium (state drift
below 1e-4), bus voltages within 5 mV, currents within 0.01 A, equal node power within
0.1 %, ring KCL closed, steady-state residuals below 0.01, and the MATLAB design equals
`reference/three_bus_ring_reference.json`. Then export the diagrams and review every layer.

## Open decisions

1. The real control goal: equal node power is a working assumption.
2. Whether the 48 V local load belongs in the target plant.
3. Real ring-line resistance and bus load levels.
4. Whether the injector must be regulated by a controller before constant-power loads
   can be modeled (needed for any closed-loop study).

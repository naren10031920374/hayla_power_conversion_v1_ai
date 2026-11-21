# Hyala Simulink Architecture Profile

## Purpose

This profile applies the reusable Simulink model-generation standard to the
five-state nonlinear averaged Hyala converter. The authoritative equations
remain in `PLANT_ODE_SPEC.md`; this profile changes presentation and hierarchy,
not plant behavior.

## Revision strategy

- Preserve all v0.1 model and generator artifacts unchanged.
- Generate the hierarchical refactor as v0.2 artifacts.
- Develop v0.2 on branch `version/v0.2-hierarchical-simulink-plant`.
- Use the same parameter definitions, operating scenario, solver, initial
  conditions, callbacks, and logged signal names as v0.1.

## Required hierarchy

```text
Model / Test Harness
├─ Scenario Inputs
├─ Averaged Plant
│  ├─ Buck Dynamics
│  ├─ SAC and Floating DC Link
│  ├─ AFB and Injection Dynamics
│  │  ├─ Modulation and Bridge
│  │  ├─ AFB Inductor Dynamics
│  │  └─ Injection Capacitor Dynamics
│  └─ Output Composition
└─ Results and Logging
```

`Scenario Inputs` owns constant stimulus blocks. `Results and Logging` owns
interactive Scopes and the external output interface. The root is a structural
layer and shall not contain primitive plant equations.

## Stage ownership and interfaces

### Buck Dynamics

States: `iB`, `vB`.

Inputs: `dB`, `VBus`, `iSAC_in`, `i48Load`.

Outputs: `iB`, `vB`.

### SAC and Floating DC Link

State: `vDC`.

Inputs: `vB`, `iAFB_in`.

Outputs: `vDC`, `iSAC_out`, `iSAC_in`.

### AFB and Injection Dynamics

States: `iA`, `vInj`.

Inputs: `dA`, `vDC`, `iLoad`.

Outputs: `iA`, `vInj`, `m`, `iAFB_in`, `vAFB`.

### Output Composition

Input: `vInj`.

Output: `vOut = VSeriesBus + vInj`.

## Coupling visibility

The plant structural layer shall visibly show:

- `vB` from Buck Dynamics to SAC and Floating DC Link;
- `vDC` from SAC and Floating DC Link to AFB and Injection Dynamics;
- `iAFB_in` feedback from AFB to the floating DC link;
- `iSAC_in` feedback from the SAC to the buck capacitor;
- `vInj` from the AFB/injection stage to Output Composition.

Goto/From blocks shall not replace these stage-boundary connections.
Each visible stage-boundary connection shall be straight or use at most one
horizontal-vertical-horizontal routing jog. Stage blocks and their ports shall
be aligned or repositioned to satisfy this rule; a stage signal shall not wrap
around a subsystem port or be hidden behind routing-only Goto/From blocks.

## Public signals and logging

Primary outputs remain explicit:

```text
iB, vB, vDC, iA, vInj, vOut
```

Diagnostics remain logged with stable names:

```text
m, iSAC_out, iSAC_in, iAFB_in, vAFB
```

The v0.2 model shall run directly from the Simulink editor, automatically load
parameters, retain full trajectories, and open interactive results in the same
manner as v0.1.

## Behavioral acceptance

- Five continuous states and no unintended discrete states.
- Identical authoritative equations and signs.
- Same variable-step `ode45` configuration as v0.1.
- All eleven logged trajectories compared against v0.1 under the same scenario.
- Maximum normalized trajectory difference no greater than `1e-6`.
- Steady-state residual and PSIM-comparison limits shall remain unchanged.

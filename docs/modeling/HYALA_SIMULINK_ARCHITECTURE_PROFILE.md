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

Inputs: `dB`, `VBus`, `iSAC_in`.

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

For the v0.5 two-bus model and later generated network models, Simulink Auto
Arrange is the layout authority. Connections shall be created between explicit
port handles before arrangement. The generator shall not snap blocks after
connection creation or rebuild lines from pixel coordinates. The one-jog rule
above remains the visual target for the preserved converter-stage diagrams;
network diagrams are accepted based on complete connectivity, absence of
dangling branches and block crossings, and visual review.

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

## Version 0.3 AFB-control extension

Version 0.3 preserves the complete v0.2 plant hierarchy and adds an `AFB
Controller` root subsystem. Its outer voltage PI and inner current SMC are
specified in `AFB_CONTROLLER_SPEC.md`. Scenario Inputs no longer supplies a
constant `dA`; it supplies `vInjRef`, while the buck duty remains open-loop.

The controller receives `iA` and `vInj` from the named plant output bus and
returns `dA` to the existing plant input. Long return signals may use local
Goto/From tags at the root because a direct route would violate the mandatory
one-jog and no-port-wrapping rules. Physical stage coupling inside the Averaged
Plant remains visible and unchanged.

The controller shall expose complete logged diagnostics while retaining the six
existing root outputs and eleven plant logs. It shall add no continuous state,
shall execute at 50 us, and shall remain directly runnable from the editor.

## Version 0.4 buck-control extension

Version 0.4 preserves the complete v0.3 plant and AFB controller and replaces
the open-loop buck-duty source with a `Buck Controller` root subsystem. Its
algorithm is specified in `BUCK_CONTROLLER_SPEC.md`.

The controller receives `iB`, `vB`, and `iSAC_in` from the named plant output
bus. Its PSIM-derived damping measurement shall use the confirmed sensor
polarity `iSAC_in - iB`; this does not change the physical plant KCL
`CB*dvB/dt = iB - iSAC_in`. The downstream series-injection `iLoad` signal
shall not be substituted for `iSAC_in`. Long feedback routes may use root-local
Goto/From blocks under the same routing exception used by the v0.3 AFB
controller.

The required controller hierarchy is:

```text
Buck Controller
├─ Voltage PI
├─ Capacitor Current Damping
└─ Duty Composition and Limiting
```

The 10 kHz Digital PI is discrete. The 1 kHz first-order damping filter is
continuous and adds one controller state; the physical plant must retain
exactly five continuous states. Buck-controller diagnostics shall be logged for
the complete run, and the model shall remain directly runnable from the editor.

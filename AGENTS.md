# Project Instructions

## Project objective

Develop a continuous-time averaged MATLAB/Simulink model of the Hyala power-converter architecture:

```text
800 V bus -> three-phase interleaved buck -> SAC -> floating DC link
          -> averaged AFB -> series-voltage injection network
```

The principal plant is the five-state nonlinear averaged model documented in `docs/modeling/PLANT_ODE_SPEC.md`.

## Workspace boundary

- Treat this project directory as the complete working boundary.
- Do not create, edit, move, or delete files outside this directory unless the user explicitly authorizes the exact external location and operation.
- Source files outside the project may be read when the user identifies them, but they must not be modified.
- Preserve user-created files and unrelated work.

## Authoritative model hierarchy

1. `docs/modeling/PLANT_ODE_SPEC.md` is the authoritative baseline plant definition.
2. `docs/modeling/PLANT_ODE_SPEC_7STATE.md` is the phase-resolved reference model.
3. `requirements/NOMINAL_PARAMETERS.md` records parameter status and provenance.
4. MATLAB scripts and Simulink models must implement the authoritative equations without silently changing signs, states, inputs, or load definitions.

## Baseline states and inputs

The retained baseline states are

```text
x = [iB, vB, vDC, iA, vInj]^T.
```

The commanded inputs are

```text
u = [dB, dA, iLoad],
m = 2*dA - 1.
```

`VBus` is an electrical disturbance. The sacrificial local 48 V load is not
part of the retained plant. Do not add individual buck phase-current states to
the baseline unless the work explicitly moves to the seven-state model.

## Required workflow

Proceed in this order:

1. Confirm nominal component values, operating point, units, polarity, and load definition.
2. Reconcile the equilibrium equations and calculate consistent initial conditions.
3. Implement the open-loop continuous-time plant.
4. Inspect the generated model structure and equations.
5. Run a minimal open-loop numerical check only after the nominal plant has been reviewed.
6. Add controllers, linearization, discretization, observers, and advanced validation only in later stages.

Do not jump directly to controller design, automated test suites, switching-level validation, or performance optimization before Steps 1 and 2 are complete.

## Modeling rules

- Keep SI units in all parameter definitions.
- Use explicit names and units for every parameter.
- Do not reintroduce the removed sacrificial local 48 V load without an explicit new requirement and a documented plant-equation revision.
- Keep the downstream load law outside the core plant ODE subsystem when practical.
- Preserve the SAC current-reflection relation and the AFB voltage/current modulation relations.
- Do not force `vDC = KS*vB`; `vDC` is an independent state in the five-state model.
- Do not set `RSAC = 0` in an ordinary ODE implementation. The zero-resistance limit creates an algebraic constraint and requires a different formulation.
- Treat provisional or inferred values as provisional. Never relabel them as confirmed without source evidence or user confirmation.
- Keep switching effects, dead time, semiconductor nonlinearities, and SAC resonant-tank dynamics outside the baseline averaged model.

## MATLAB and Simulink operations

- Before creating or editing any Simulink model or model-generation script,
  read and comply with `docs/standards/SIMULINK_MODEL_GENERATION_STANDARD.md`.
- Apply the relevant project profile under `docs/modeling/` in addition to the
  reusable core standard. The current converter profile is
  `docs/modeling/HYALA_SIMULINK_ARCHITECTURE_PROFILE.md`.
- Treat hierarchy, readability, deterministic layout, signal routing, and
  direct interactive usability as required model behavior, not optional
  presentation polish.
- A generated model is not complete until the objective style checker and the
  required visual review both pass.

- Use the installed MATLAB Engine for Python or MATLAB batch execution only from within this project.
- MATLAB/Simulink startup, model creation, compilation, and simulation may take time. Wait for completion and do not launch overlapping MATLAB operations against the same model.
- Save generated `.slx`, `.m`, logs, and exported results only inside this project.
- Separate model generation from simulation so failures can be located clearly.
- Do not overwrite a working model revision without preserving a recoverable copy or using version control.

## Change discipline

- Make one modeling-level change at a time.
- Document equation or parameter changes before propagating them into MATLAB or Simulink artifacts.
- When a source disagrees with the baseline, report the discrepancy instead of silently choosing one value.
- Avoid deriving a new numerical state-space matrix from stale single-phase-buck parameters.

## Current stopping point

The v0.2 open-loop plant remains the validated plant baseline, and v0.3 retains
the reviewed PSIM-derived AFB controller. Version 0.4 may add the confirmed
interleaved-buck voltage controller and capacitor-current damping path
documented in `docs/modeling/BUCK_CONTROLLER_SPEC.md`. Preserve the v0.3 AFB
controller without retuning. Switching-model comparison and formal validation
remain deferred until the v0.4 combined-control step is reviewed.

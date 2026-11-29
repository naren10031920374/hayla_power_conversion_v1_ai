# v0.6 Three-Bus Ring Verification

Run `inspect_three_bus_ring_model_v0_6` and
`run_three_bus_ring_checks_v0_6` from `scripts/` in MATLAB after generation.
The model and scripts are on `version/v0.6-three-bus-ring`. The user reviewed
the Simulink output plots and approved proceeding with commit and push on
2026-11-29. The remaining density warnings are recorded below for future
layout refinement.

The numerical run on 2026-11-29 compiled successfully with 24 continuous
states (three five-state converters, three damping filters, three bus
capacitors, three tie inductors). Objective style inspection reported zero
errors. Review warnings remain for the large ring and diagnostic/measurement
canvases; they do not indicate broken connections or block overlaps.

At 0.2 s with the documented default constants:

```text
iTie_AB, iTie_BC, iTie_AC [A] = -7.0592, +3.6282, -3.4309
pTieTransfer_AB, BC, AC [W] = -5630.4, +2893.9, -2736.4
source utilization A, B, C = 0.2391, 0.2470, 0.2407
combined energy residual = 8.2929e-11 (normalized)
```

The checks also verified three feeder KCL equations, symmetric near-zero
tie currents, AB sign reversal under opposite injection commands, finite
source-limit stress, and source currents within +/-125 A. Source terminal
power is used in the energy identity, so current saturation does not get
mistaken for ordinary ohmic source loss. The numbers above are demonstration
scenario results, not switching-level or hardware validation.

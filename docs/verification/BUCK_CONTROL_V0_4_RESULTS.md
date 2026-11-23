# Version 0.4 Buck-Control Verification Results

## Configuration

Version 0.4 preserves the validated v0.3 plant and AFB controller and adds the
interleaved-buck controller from `BUCK_CONTROLLER_SPEC.md` with the supplied
values unchanged:

```text
vBRef = 48 V
TsB = 100 us
PI gain = 0.0001
PI time constant = 0.025 s
PI limits = [-0.05, 0.05]
dFF = 0.064
dB limits = [0, 0.12]
Kd = +0.00025
LPF gain = 1
LPF cutoff = 1000 Hz
```

## Structural result

The generated model compiles and passes the objective style checker with zero
warnings. Inspection confirms five physical plant states, two 100 us buck-PI
ZOH blocks, and the specified continuous 1 kHz damping filter.

## Exact-controller numerical result

The exact supplied positive damping factor does not regulate the retained
averaged plant. A target-consistent initial-state run produced:

```text
0.25 s final-window mean vB = 64.2589 V
0.75 s final-window mean vB = 5.86353 V
```

The large movement with increased observation time indicates an oscillatory or
unstable loop rather than slow convergence.

## Non-persistent polarity isolation

A separate zero-state diagnostic varied only the damping factor in a
`Simulink.SimulationInput`; no model or parameter file was saved with these
temporary values.

| Damping factor | 0.28-0.30 s mean `vB` | Final `vB` | `dB` range |
|---:|---:|---:|---:|
| `+0.00025` | 9.409 V | -492.487 V | [0, 0.12] |
| `0` | 49.2431 V | 49.2066 V | [0.0592277, 0.0688] |
| `-0.00025` | 49.2789 V | 49.2413 V | [0.0211022, 0.0688] |

## Interpretation and polarity resolution

With the authoritative averaged-plant convention,

```text
iBuckCap = iB - iSAC_in = CB*dvB/dt.
```

Adding a positive filtered multiple of this current to duty creates positive
feedback. The diagnostic shows that removing or inverting this term restores a
stable response, strongly indicating that the retained PSIM current probes use
the opposite polarity for the damping signal, or that the damping term enters
the final sum with an unobserved negative sign.

The user subsequently confirmed that the PSIM capacitor-current measurement is
reversed relative to the physical averaged-plant KCL. Version 0.4 therefore
retains the supplied positive factor `+0.00025` and implements the controller
measurement as `iSAC_in - iB`. The physical plant equation is unchanged. The
historical failure above is retained as evidence for the polarity decision;
the corrected-polarity verification results are appended after rerunning.

## Corrected-polarity verification

With `iBuckCap,ctrl = iSAC_in - iB`, the exact supplied gains and limits pass
both required simulations without retuning:

| Metric | Near-equilibrium run | Zero-state startup |
|---|---:|---:|
| Final-window mean / final `vB` | 48.3257486 V | 48.3259605 V |
| Final-window mean / final `vInj` | 5.00000555 V | 5.00000555 V |
| `dB` range | [0.0604492393, 0.064] | [0.0211022438, 0.0688] |
| `dA` range | [0.708333333, 0.730475735] | [0.05, 0.95] |

The generated model compiles, the objective style checker reports zero
warnings, the physical plant retains five continuous states, the buck PI sample
period is 100 us, and the damping-filter cutoff is 1000 Hz.

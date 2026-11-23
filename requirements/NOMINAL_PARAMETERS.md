# Nominal Parameters and Open Decisions

This document records the starting parameter set for the five-state averaged plant. A value marked **confirmed** is directly supported by the current interleaved-buck design material. A value marked **provisional** must be checked against the latest retained PSIM circuit or component list before model implementation.

## Confirmed system and buck values

| Quantity | Symbol | Value | Status |
|---|---:|---:|---|
| Buck input bus | `VBus_nom` | 800 V | Confirmed |
| Series high-voltage bus | `VSeriesBus_nom` | 800 V | Confirmed nominal value |
| Buck output reference | `vB_ref` | 48 V | Confirmed |
| Number of buck phases | `Nphase` | 3 | Confirmed |
| Inductance per phase | `Lphase` | 200 uH | Confirmed |
| Common-mode equivalent inductance | `LB = Lphase/3` | 66.6667 uH | Derived from confirmed value |
| Total buck output capacitance | `CB` | 3000 uF | Confirmed |
| Individual phase PWM frequency | `fPWM` | 20 kHz | Confirmed switching-model value |
| Buck voltage-controller sample rate | `fControl` | 10 kHz | Confirmed controller value; not part of plant ODE |

## SAC and AFB values requiring confirmation

| Quantity | Symbol | Starting value | Status |
|---|---:|---:|---|
| SAC nominal voltage ratio | `KS` | approximately 0.25 | Provisional |
| SAC low-frequency output resistance | `RSAC` | approximately 1.16 mOhm | Provisional and topology-dependent |
| Floating DC-link capacitance | `CDC` | approximately 10 mF | Provisional |
| AFB injection-path inductance | `LA` | approximately 400 uH | Provisional |
| AFB injection-path resistance | `RA` | approximately 12-13 mOhm | Provisional |
| Injection capacitance | `CInj` | approximately 100 uF | Provisional |
| Buck common-mode resistance | `RB` | TBD | Must be calculated from actual per-phase resistance |

## Operating-point quantities requiring confirmation

| Quantity | Symbol | Current information |
|---|---:|---|
| Nominal injected-voltage target | `vInj_ref` | 7.5 V is stated in the controller material; latest export is near 7.21 V |
| Floating-link nominal voltage | `vDC_nom` | Approximately 11.9-12 V |
| Downstream load definition | `iLoad` or load law | Confirm resistor, constant power, or prescribed current |
| Nominal high-voltage load | `RLoad` / `PLoad` | A 20 ohm operating case appears in the latest export |
| Nominal buck duty | `dB0` | Approximately 0.06 before loss compensation |
| Nominal AFB duty/modulation | `dA0`, `m0` | Must be recalculated from the confirmed equilibrium |

## Equilibrium equations to use after confirmation

```text
iA0 = iLoad0

iSAC,out0 = m0*iA0

KS*vB0 - vDC0 = RSAC*iSAC,out0

vInj0 = m0*vDC0 - RA*iA0

iB0 = KS*iSAC,out0

dB0*VBus0 = RB*iB0 + vB0

m0 = 2*dA0 - 1.
```

All initial conditions and nominal duties must satisfy these equations simultaneously. Values from an earlier single-phase-buck linearization must not be copied without resolving the new equilibrium.

## Decisions required before implementation

1. Confirm the downstream load law and nominal operating point.
2. Confirm `RSAC`, `CDC`, `LA`, `RA`, and `CInj` from the latest retained circuit.
3. Confirm whether `LA` already represents every series inductor carrying `iA`.
4. Confirm the positive polarity of `vInj` and whether negative injection must be supported.

## Version 0.1 provisional implementation set

The first nonlinear Simulink implementation uses the following explicitly
provisional values. These values enable model construction and a numerical
comparison with the latest retained PSIM operating case; they are not promoted
to confirmed component values.

| Quantity | Symbol | Version 0.1 value | Basis |
|---|---:|---:|---|
| Buck common-mode resistance | `RB` | 9.4 mOhm | Inferred from the latest reported buck duty, voltage, and total current |
| SAC voltage ratio | `KS` | 0.25 | Existing provisional value |
| SAC equivalent resistance | `RSAC` | 1.16 mOhm | Existing provisional value |
| Floating DC-link capacitance | `CDC` | 10 mF | Existing provisional value |
| AFB injection inductance | `LA` | 400 uH | Existing provisional value |
| AFB injection resistance | `RA` | 12.5 mOhm | Midpoint of the existing 12-13 mOhm provisional range |
| Injection capacitance | `CInj` | 100 uF | Existing provisional value |

The version 0.1 startup scenario starts all five states from zero and applies
constant external inputs:

```text
VBus       = 800 V
dB         = 0.060006
dA         = 0.82207
iLoad      = 40.36 A
VSeriesBus = 800 V
```

The sacrificial local 48 V load used in an earlier combined PSIM case is
explicitly excluded from the retained plant. Consequently, that older PSIM
operating point is not a direct numerical reference for the revised startup
scenario; a consistent no-local-load operating point must be recalculated.

The model is not initialized at a precomputed equilibrium. Its first numerical
check applies these duties and disturbances from zero stored energy, allows the
nonlinear ODEs to approach steady state, and then evaluates the five equilibrium
residuals. Comparison with PSIM requires a new reference case using the same
no-local-load architecture.

## Version 0.3 AFB-controller translation

Version 0.3 adds the sampled AFB controller documented in
`docs/modeling/AFB_CONTROLLER_SPEC.md`. Its values are confirmed as a faithful
translation of the retained PSIM controller implementation, but this status
does not promote the corresponding physical plant values from provisional to
confirmed.

| Quantity | Symbol | Value | Status |
|---|---:|---:|---|
| AFB controller sample period | `Ts` | 50 us | Confirmed from PSIM control code |
| Injection-voltage reference | `vInjRef` | 5 V | Confirmed retained PSIM behavior |
| Controller duty-normalization voltage | `VdcNom` | 12 V | Confirmed from PSIM control code |
| Outer proportional gain | `Kp` | 0.653 | Confirmed from PSIM control code |
| Outer integral gain | `Ki` | 6.3165 | Confirmed from PSIM control code |
| Inner linear sliding gain | `Kr` | 1.44 | Confirmed from PSIM control code |
| Inner switching gain | `Ksm` | 2.5 | Confirmed from PSIM control code |
| Sliding boundary layer | `phi` | 1 | Confirmed from PSIM control code |
| Sliding integral coefficient | `lambda` | 100 1/s | Confirmed from PSIM control code |

## Version 0.4 interleaved-buck controller translation

Version 0.4 closes the buck-output-voltage loop while retaining the consolidated
five-state plant. The three measured phase currents in PSIM are represented by
their authoritative sum `iB`; `Buck_ILoad` is represented by the reflected SAC
input current `iSAC_in`, not by the downstream series-injection load input.
The user confirmed that the PSIM capacitor-current damping measurement has the
reverse polarity, so the controller uses `iSAC_in - iB` while the physical
plant KCL remains `CB*dvB/dt = iB - iSAC_in`.

| Quantity | Symbol | Value | Status |
|---|---:|---:|---|
| Buck voltage reference | `vBRef` | 48 V | User confirmed from retained PSIM controller |
| Digital PI sample period | `TsB` | 100 us | Confirmed by the 10 kHz PSIM dialog setting |
| Digital PI gain | `K` | 0.0001 | Confirmed from PSIM dialog |
| Digital PI time constant | `Ti` | 0.025 s | Confirmed from PSIM dialog |
| Parallel proportional gain | `KpB` | 0.0001 | Derived as `K` |
| Parallel integral gain | `KiB` | 0.004 1/(V*s) | Derived as `K/Ti` |
| PI correction limits | `uPI,min`, `uPI,max` | -0.05, 0.05 | Confirmed from PSIM dialog |
| Duty feedforward | `dFF` | 0.064 | User confirmed |
| Final duty limits | `dB,min`, `dB,max` | 0, 0.12 | User confirmed |
| Capacitor-current damping factor | `Kd` | 0.00025 | User confirmed |
| Damping-filter gain | `Gf` | 1 | Confirmed from PSIM dialog |
| Damping-filter cutoff | `fc` | 1000 Hz | Confirmed from PSIM dialog |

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
| Optional local 48 V load | `i48Load` | Present in at least one combined PSIM result; confirm whether retained in the target plant |
| Nominal buck duty | `dB0` | Approximately 0.06 before loss compensation |
| Nominal AFB duty/modulation | `dA0`, `m0` | Must be recalculated from the confirmed equilibrium |

## Equilibrium equations to use after confirmation

```text
iA0 = iLoad0

iSAC,out0 = m0*iA0

KS*vB0 - vDC0 = RSAC*iSAC,out0

vInj0 = m0*vDC0 - RA*iA0

iB0 = KS*iSAC,out0 + i48Load0

dB0*VBus0 = RB*iB0 + vB0

m0 = 2*dA0 - 1.
```

All initial conditions and nominal duties must satisfy these equations simultaneously. Values from an earlier single-phase-buck linearization must not be copied without resolving the new equilibrium.

## Decisions required before implementation

1. Confirm whether the local 48 V load belongs in the target plant.
2. Confirm the downstream load law and nominal operating point.
3. Confirm `RSAC`, `CDC`, `LA`, `RA`, and `CInj` from the latest retained circuit.
4. Confirm whether `LA` already represents every series inductor carrying `iA`.
5. Confirm the positive polarity of `vInj` and whether negative injection must be supported.

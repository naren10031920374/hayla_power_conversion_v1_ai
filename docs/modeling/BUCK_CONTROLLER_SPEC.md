# Interleaved-Buck Controller Specification

## Scope and provenance

This specification translates the retained PSIM interleaved-buck controller
into the continuous-time averaged Simulink architecture. The source evidence is
the user-supplied PSIM schematic and parameter dialogs. It does not reproduce
the three phase-shifted PWM carriers; their common duty command is applied
directly to the averaged plant input `dB`.

## Interfaces

Inputs:

```text
vBRef       buck-output-voltage reference
vB          measured buck output voltage
iB          sum of the three buck phase-inductor currents
iSAC_in     current drawn from the buck capacitor by the SAC
```

Output:

```text
dB          common averaged duty applied to all three buck phases
```

The PSIM signal `Buck_ILoad` is `iSAC_in`. It is not the external
series-injection load input `iLoad`.

## Digital voltage PI

The PSIM Digital PI dialog gives gain `K = 0.0001`, time constant
`Ti = 0.025 s`, limits `[-0.05, 0.05]`, and sample frequency `10 kHz`.
The parallel realization is

```text
TsB = 100 us
KpB = K = 0.0001
KiB = K/Ti = 0.004 1/(V*s)

eV[k] = vBRef[k] - vB[k]
uPI,raw[k] = KpB*eV[k] + zPI[k]
uPI[k] = clamp(uPI,raw[k], -0.05, 0.05)
```

The integral state uses forward-Euler integration with conditional anti-windup:

```text
zPI[k+1] = zPI[k] + KiB*TsB*eV[k]
```

Integration is held when the PI output is saturated and the present error would
drive it farther into saturation. This is an explicit Simulink translation of
the limited PSIM Digital PI; it is not a retuning.

## Capacitor-current damping

The PSIM damping-current measurement uses the polarity confirmed by the user:

```text
iCB,ctrl = iSAC_in - iB
```

The authoritative physical plant equation remains
`CB*dvB/dt = iB - iSAC_in`; only the controller sensor polarity is reversed.
The supplied damping factor and first-order filter are

```text
Kd = 0.00025
Gf = 1
fc = 1000 Hz
wc = 2*pi*fc

Hdamp(s) = Gf*wc/(s + wc)
uDamp(s) = Hdamp(s) * Kd*iCB,ctrl(s)
```

This continuous filter adds one controller state. It does not change the five
physical plant states.

## Duty composition

The supplied feedforward and final limits are

```text
dFF = 0.064
dB,min = 0
dB,max = 0.12
```

The command is

```text
dB,raw = dFF + uPI + uDamp
dB = clamp(dB,raw, 0, 0.12).
```

## Required diagnostics

The complete trajectories of the following signals shall be logged:

```text
dB, dBRaw, vBError, uBuckPI, piBuckIntegral,
iBuckCap, uBuckDamping
```

## Verification policy

- Preserve the v0.3 plant and AFB controller equations and parameters.
- Confirm five continuous plant states plus one damping-filter state.
- Confirm the 100 us PI sample period and the 1000 Hz filter pole.
- Confirm `dB` remains within `[0, 0.12]`.
- Run a target-consistent near-nominal check and a zero-state startup stress
  check without retuning either controller.
- Stop and report if the exact supplied controller does not regulate the
  averaged plant; do not silently alter gains, limits, or signs.

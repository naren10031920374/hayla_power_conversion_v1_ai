# AFB Cascaded Controller Specification

## Scope and source

This specification records the first closed-loop addition to the five-state
averaged plant. The numerical values and sampled algorithms are translated from
the AFB control implementation in `Buck_AFB_SAC_v4_0_1.psimsch`. The buck duty
remains an external constant command, and the SAC remains an algebraic plant
stage without a controller.

The controller runs at 20 kHz:

```text
Ts = 50 us
```

The plant remains continuous-time and retains exactly five continuous states.

## Outer injection-voltage PI controller

Inputs are the injection-voltage reference `vInjRef`, measured injection
voltage `vInj`, and downstream load current `iLoad`. The output is the AFB
inductor-current reference `iARef`.

```text
eV       = vInjRef - vInj
trimRaw  = Kp*eV + zV
iTrim    = clamp(trimRaw, -10 A, 10 A)
iARef    = iLoad + iTrim
```

The integrator uses conditional anti-windup. Integration is held when the raw
trim is at a limit and the error would drive it farther into saturation.

```text
zV[k+1] = zV[k] + Ki*Ts*eV[k]
Kp      = 0.653
Ki      = 6.3165
```

The retained PSIM reference is `vInjRef = 5 V`.

## Inner AFB-current sliding-mode controller

Inputs are `iARef`, measured AFB inductor current `iA`, and measured injection
voltage `vInj`.

```text
eI    = iARef - iA
s     = eI + lambda*zI
satS  = clamp(s/phi, -1, 1)
uEq   = L*lambda*eI
uLin  = Kr*s
uSmc  = Ksm*satS
u     = vInj + uEq + uLin + uSmc
dRaw  = 0.5 + u/(2*VdcNom)
dA    = clamp(dRaw, 0.05, 0.95)
```

Parameters are:

```text
L       = 400 uH
VdcNom  = 12 V
Kr      = 1.44
Ksm     = 2.5
phi     = 1
lambda  = 100 1/s
|zI|    <= 0.002 A*s
```

The current-error integrator uses the same conditional anti-windup principle
as the outer loop. `integralRaw` is an unbounded monitor only and does not
affect the duty command.

## Averaged-plant interface

The controller output enters the existing plant through:

```text
m = 2*dA - 1
vAFB = m*vDC
```

`VdcNom = 12 V` is used only by the controller duty normalization. The plant
continues to use the independent dynamic state `vDC`; it is not replaced by the
controller's nominal value.

Logged controller diagnostics are `vError`, `iARef`, `iTrim`, `outerIntegral`,
`iError`, `integralRaw`, `slidingSurface`, `dARaw`, `innerIntegral`, and `dA`.

## Verification policy

The exact PSIM values are tested before any retuning. A near-nominal regulation
case is the acceptance case. The existing zero-energy startup is retained as a
stress diagnostic because applying a prescribed 40.36 A load to an initially
uncharged injection capacitor creates a severe startup transient. If the exact
controller fails, report the mismatch rather than silently changing gains,
limits, reference, or control law.

# Five-State Nonlinear Averaged Plant ODEs

## Architecture and modeling level

The retained converter architecture is

```text
800 V DC bus -> three-phase interleaved buck -> SAC -> floating DC link
             -> averaged AFB -> series-injection LC stage -> DC bus/load
```

This specification retains the principal energy-storage and cross-coupling dynamics while consolidating the three balanced buck phase currents into one total-current state.

The five physical states are

```text
x = [iB, vB, vDC, iA, vInj]^T
```

where:

- `iB` is the sum of the three buck phase-inductor currents;
- `vB` is the common buck output-capacitor voltage and SAC input voltage;
- `vDC` is the floating DC-link voltage at the SAC output and AFB input;
- `iA` is the averaged AFB injection-inductor current;
- `vInj` is the series-injection capacitor voltage.

The SAC remains an algebraic two-port. It does not add a state by itself, but the physical floating DC-link capacitor adds the state `vDC`.

## Inputs and parameters

The commanded plant inputs are

```text
u = [dB, dA, iLoad]
```

where:

- `dB` is the common averaged duty applied to all three buck phases;
- `dA` is the averaged AFB duty;
- `iLoad` is the load current drawn from the injection-capacitor node.

Define the bipolar averaged AFB modulation factor as

```text
m = 2*dA - 1.
```

The electrical disturbances are

```text
w = [VBus, i48Load]
```

where `VBus` is the buck input voltage and `i48Load` is any additional load physically connected to the 48 V buck output. Set `i48Load = 0` when that branch is absent.

The retained parameters are

```text
LB, RB          common-mode equivalent buck inductance and resistance
CB              total common buck output capacitance
KS              SAC nominal voltage-conversion ratio
RSAC            SAC output-side low-frequency equivalent resistance
CDC             floating DC-link capacitance
LA, RA          total AFB injection-path inductance and resistance
CInj            injection capacitance
VSeriesBus      high-voltage source in the series-injection path
```

## 1. Consolidated three-phase interleaved buck

For three identical phases,

```text
iB = iL1 + iL2 + iL3.
```

With the same averaged duty `dB` applied to every phase,

```text
LB = Lphase/3
RB = Rphase/3.
```

Summing the three phase equations gives the common-mode inductor ODE

```text
LB*diB/dt = dB*VBus - RB*iB - vB.
```

Therefore,

```text
diB/dt = (dB*VBus - RB*iB - vB)/LB.                (1)
```

KCL at the buck output capacitor gives

```text
CB*dvB/dt = iB - iSAC,in - i48Load.                (2)
```

The SAC input-current relation below produces the fully coupled form of this equation.

The common-mode reduction assumes matched phase inductances and resistances, equal averaged duties, and balanced operation. The 120-degree PWM carrier offsets affect switching ripple but do not appear in this averaged ODE.

## 2. SAC algebraic two-port

The SAC ideal internal voltage is

```text
vIdeal,SAC = KS*vB.                                (3)
```

The actual output voltage is the independently stored floating-link voltage `vDC`. Retain a finite output-side equivalent resistance:

```text
RSAC*iSAC,out = KS*vB - vDC.                       (4)
```

Hence,

```text
iSAC,out = (KS*vB - vDC)/RSAC.                     (5)
```

The SAC input current reflected through the ideal conversion ratio is

```text
iSAC,in = KS*iSAC,out.                             (6)
```

Substituting into Equation (2) gives the buck-capacitor ODE

```text
dvB/dt = [iB - KS*(KS*vB - vDC)/RSAC
          - i48Load]/CB.                           (7)
```

The finite resistance accounts for retained low-frequency SAC voltage drop and loss:

```text
vB*iSAC,in - vDC*iSAC,out = RSAC*iSAC,out^2.
```

`RSAC` is a low-frequency equivalent parameter, not a model of the resonant tank or its switching-frequency impedance.

## 3. Floating DC-link capacitor

The AFB DC-side input current is

```text
iAFB,in = m*iA.                                    (8)
```

KCL at the floating DC-link capacitor gives

```text
CDC*dvDC/dt = iSAC,out - m*iA.                     (9)
```

Therefore,

```text
dvDC/dt = [(KS*vB - vDC)/RSAC - m*iA]/CDC.        (10)
```

This state preserves transient energy storage between the SAC and AFB. It also provides the downstream-to-upstream coupling path through the SAC current.

## 4. AFB series-injection stage

The averaged bridge voltage is

```text
vAFB = m*vDC.                                      (11)
```

KVL around the retained AFB injection-inductor path gives

```text
LA*diA/dt = m*vDC - RA*iA - vInj.                 (12)
```

Therefore,

```text
diA/dt = (m*vDC - RA*iA - vInj)/LA.               (13)
```

KCL at the injection-capacitor node gives

```text
CInj*dvInj/dt = iA - iLoad.                       (14)
```

Therefore,

```text
dvInj/dt = (iA - iLoad)/CInj.                     (15)
```

The series-aided output voltage is

```text
vOut = VSeriesBus + vInj.                         (16)
```

Positive `vInj` adds voltage to the series bus.

## Consolidated five-state plant

With


```text
m = 2*dA - 1
iSAC,out = (KS*vB - vDC)/RSAC,
```

the complete nonlinear averaged plant is

```text
diB/dt = (dB*VBus - RB*iB - vB)/LB

dvB/dt = [iB - KS*(KS*vB - vDC)/RSAC
           - i48Load]/CB

dvDC/dt = [(KS*vB - vDC)/RSAC - m*iA]/CDC

diA/dt = (m*vDC - RA*iA - vInj)/LA

dvInj/dt = (iA - iLoad)/CInj
```

The algebraic quantities and outputs are

```text
m          = 2*dA - 1
iSAC,out   = (KS*vB - vDC)/RSAC
iSAC,in    = KS*iSAC,out
iAFB,in    = m*iA
vAFB       = m*vDC
vOut       = VSeriesBus + vInj.
```

## Cross-coupling paths

The model retains the full low-frequency interaction between the stages:

```text
Buck voltage -> SAC current:
    vB affects iSAC,out through KS*vB.

SAC current -> buck capacitor:
    KS*iSAC,out is removed from CB.

SAC current -> floating link:
    iSAC,out charges or discharges CDC.

AFB current -> floating link:
    m*iA is drawn from CDC.

Floating-link voltage -> AFB:
    m*vDC drives the AFB injection inductor.

Load -> complete converter:
    iLoad first changes vInj, then iA, vDC, SAC current, vB, and iB.
```

This coupling would be lost if `vDC` were forced algebraically equal to `KS*vB` or if the reflected SAC input current were omitted from the buck capacitor equation.

## Load input choices

The plant accepts `iLoad(t)` directly as an input. The load law can be implemented outside the plant subsystem:

```text
Resistive load:       iLoad = (VSeriesBus + vInj)/RLoad
Constant-power load:  iLoad = PLoad/(VSeriesBus + vInj)
Prescribed transient: iLoad = commanded waveform
```

The optional local 48 V load can similarly be defined outside the ODE block:

```text
No local load:        i48Load = 0
Resistive local load: i48Load = vB/R48
Constant-power load:  i48Load = P48/vB.
```

## Steady-state equations

For constant inputs, set all five derivatives to zero:

```text
iA0 = iLoad0

iSAC,out0 = m0*iA0

KS*vB0 - vDC0 = RSAC*iSAC,out0

vInj0 = m0*vDC0 - RA*iA0

iB0 = KS*iSAC,out0 + i48Load0

dB0*VBus0 = RB*iB0 + vB0

m0 = 2*dA0 - 1.
```

These equations should determine the initial conditions and nominal duty ratios before the Simulink model is simulated.

## Energy consistency

Define the retained stored energy as

```text
E = 0.5*LB*iB^2 + 0.5*CB*vB^2 + 0.5*CDC*vDC^2
    + 0.5*LA*iA^2 + 0.5*CInj*vInj^2.
```

Substitution of the five ODEs gives

```text
dE/dt = dB*VBus*iB
        - RB*iB^2
        - RSAC*iSAC,out^2
        - RA*iA^2
        - vB*i48Load
        - vInj*iLoad.
```

The internal buck-SAC-DC-link-AFB exchange terms cancel. This verifies the current-reflection relation and the signs of the coupling terms.

## Modeling boundary

This five-state model includes the buck common mode, floating DC-link dynamics, finite SAC low-frequency output resistance, AFB injection dynamics, and bidirectional low-frequency coupling.

It intentionally excludes phase-current imbalance, switching ripple, SAC resonant-tank dynamics, PWM dead time, semiconductor nonlinearities, control integrators, observers, and discrete-time implementation effects.

If phase-current imbalance or independent phase balancing becomes a study objective, use the phase-resolved seven-state formulation in `PLANT_ODE_SPEC_7STATE.md`. For the same-duty balanced plant, this five-state formulation is the retained baseline.

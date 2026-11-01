# Seven-State Nonlinear Averaged Plant ODEs

## Architecture and modeling level

The retained power-converter architecture is

```text
800 V DC bus -> three-phase interleaved buck -> SAC -> floating DC link
             -> averaged AFB -> series-injection LC stage -> DC bus/load
```

This document specifies a **seven-state, component-representative nonlinear averaged plant**. It retains the three independent buck phase-inductor currents, the common buck output capacitance, the floating DC-link capacitance, and the AFB injection inductor and capacitor. The SAC is modeled as a fixed-ratio, power-conserving two-port with a finite equivalent output resistance. This is a low-frequency model of the coupled conversion stages, **not** an exact switching or resonant-tank model.

The seven physical states, in the order used throughout this document, are

```text
x = [iL1, iL2, iL3, vB, vDC, iA, vInj]^T
```

where:

- `iL1`, `iL2`, `iL3` are the three buck phase-inductor currents;
- `vB` is the common buck output-capacitor voltage (SAC input voltage);
- `vDC` is the floating DC-link voltage at the SAC output / AFB input;
- `iA` is the averaged AFB differential injection-inductor current; and
- `vInj` is the series-injection capacitor voltage.

The total buck current is the algebraic quantity

```text
iB = iL1 + iL2 + iL3.
```

No state-space matrices are needed to define this nonlinear plant. Linearization, discretization, and controller-integrator states belong to subsequent control-design steps.

## Inputs and parameters

The commanded duty ratios are

```text
u = [d1, d2, d3, dA]^T
```

where `d1`, `d2`, and `d3` are the **averaged** buck phase duties and `dA` is the averaged AFB duty. A shared-voltage-controller implementation can set

```text
d1 = d2 = d3 = dB,
```

while retaining separate current states. Independent duties allow future phase-current balancing without changing the plant equations.

The external electrical inputs are

```text
w = [VBus, iLoad, i48Load]^T
```

where `VBus` is the high-voltage buck input, `iLoad` is the series-output load current, and `i48Load` is any **physically present** additional load on the 48 V buck bus. Set `i48Load = 0` if that branch is absent. A resistive shunt can instead be represented algebraically as `i48Load = vB/Rsh`.

Define the bipolar averaged AFB modulation factor as

```text
m = 2*dA - 1.
```

Component parameters are:

```text
L1, L2, L3      individual buck phase inductances
R1, R2, R3      corresponding buck phase series resistances
CB              total capacitance connected to the common buck output node
KS              SAC nominal voltage-conversion ratio (e.g., 0.25 for 48 -> 12 V)
RSAC            effective SAC output-side series resistance, RSAC > 0
CDC             floating DC-link capacitance
LA              total AFB differential-path series inductance
RA              total AFB differential-path series resistance
CInj            series-injection capacitance
VSeriesBus      upstream high-voltage bus in the series-injection path
```

If several buck output capacitors connect directly in parallel across the same two nodes, use their **sum** for `CB`; they do not introduce independent voltage states. Likewise, two inductors in the same AFB differential-current path can be combined as `LA`, and their resistances as `RA`, provided they carry the same current.

Use the **actual component values of the retained PSIM circuit** when populating these parameters. Earlier single-phase-buck values and previously inferred SAC resistance values must not be automatically treated as final interleaved-buck design parameters.

## 1. Three-phase interleaved-buck ODEs

For each phase, the averaged inductor voltage is its duty-weighted input voltage minus the common buck output voltage and series resistance drop:

```text
L1*diL1/dt = d1*VBus - R1*iL1 - vB.                (1)
L2*diL2/dt = d2*VBus - R2*iL2 - vB.                (2)
L3*diL3/dt = d3*VBus - R3*iL3 - vB.                (3)
```

Therefore,

```text
diL1/dt = (d1*VBus - R1*iL1 - vB)/L1.
diL2/dt = (d2*VBus - R2*iL2 - vB)/L2.
diL3/dt = (d3*VBus - R3*iL3 - vB)/L3.
```

KCL at the common buck output capacitor gives

```text
CB*dvB/dt = iL1 + iL2 + iL3 - iSAC,in - i48Load.  (4)
```

Using the SAC input-current relation developed below,

```text
dvB/dt = (iL1 + iL2 + iL3 - KS*iSAC,out
         - i48Load)/CB.
```

For identical phases with equal duty, the familiar common-mode equivalent is

```text
iB = iL1 + iL2 + iL3
LB = Lphase/3
RB = Rphase/3
LB*diB/dt = dB*VBus - RB*iB - vB.
```

That common-mode reduction is useful for interpretation, but the **seven-state plant keeps all three currents** to preserve independent phase-current and imbalance dynamics. The 120-degree PWM carrier phase offsets are not explicit in averaged ODEs; their effects on switching ripple require a switching-level model.

## 2. SAC averaged two-port and current reflection

The SAC has a nominal fixed voltage ratio `KS`, but its **actual output voltage** is the independent floating-link state `vDC`. To avoid incorrectly forcing `vDC = KS*vB` during transients, use an ideal voltage transformation with an output-side equivalent series resistance:

```text
vIdeal,SAC = KS*vB.                                (5)

RSAC*iSAC,out = KS*vB - vDC.                        (6)
```

Hence,

```text
iSAC,out = (KS*vB - vDC)/RSAC.                      (7)
```

The input current reflected through the ideal ratio is

```text
iSAC,in = KS*iSAC,out.                              (8)
```

This relation follows from power conservation in the **ideal transformation element**:

```text
vB*iSAC,in = (KS*vB)*iSAC,out.
```

The finite resistance introduces a dissipative difference between ideal transferred power and actual output-port power:

```text
vB*iSAC,in - vDC*iSAC,out = RSAC*iSAC,out^2 >= 0.
```

Thus, the SAC creates no independent ODE in this model, but it **couples the buck capacitor and floating DC-link equations in both directions**.

**Parameter interpretation:** `RSAC` is an effective **low-frequency** output-side resistance. If it is inferred only from a steady-state voltage drop, it is not automatically a validated frequency-dependent incremental output impedance. This model does not claim to reproduce the SAC resonant tank or switching-frequency dynamics. Keep `RSAC` finite for this seven-state realization; setting it exactly to zero introduces an algebraic constraint rather than the same seven ordinary ODEs.

## 3. Floating DC-link capacitor ODE

The DC-link capacitor current is the SAC output current minus the current drawn by the averaged AFB:

```text
CDC*dvDC/dt = iSAC,out - iAFB,in.                  (9)
```

For an ideal averaged full bridge, the DC-side current associated with its modulation is

```text
iAFB,in = m*iA.
```

Substituting Equation (7),

```text
dvDC/dt = ((KS*vB - vDC)/RSAC - m*iA)/CDC.       (10)
```

Unlike the earlier four-state ideal-gain model, `vDC` can now move independently of `vB` during a transient. The SAC output current, DC-link capacitor, and AFB input-current demand together determine that movement.

## 4. AFB series-injection-stage ODEs

The averaged AFB bridge voltage is

```text
vAFB = m*vDC.                                      (11)
```

KVL around the total differential injection-inductor path gives

```text
LA*diA/dt = m*vDC - RA*iA - vInj.                 (12)
```

Therefore,

```text
diA/dt = (m*vDC - RA*iA - vInj)/LA.
```

KCL at the series-injection capacitor node gives

```text
CInj*dvInj/dt = iA - iLoad.                        (13)
```

Therefore,

```text
dvInj/dt = (iA - iLoad)/CInj.
```

The series-aided high-voltage output is

```text
vOut = VSeriesBus + vInj.                          (14)
```

Positive `vInj` adds voltage to the main bus; negative `vInj` subtracts voltage. This is a sign convention for the averaged electrical model, not proof that every SAC hardware implementation supports reverse power flow.

## Consolidated seven-state plant

With `m = 2*dA - 1` and `iSAC,out = (KS*vB - vDC)/RSAC`, the complete cross-coupled nonlinear averaged ODE set is

```text
diL1/dt = (d1*VBus - R1*iL1 - vB)/L1

diL2/dt = (d2*VBus - R2*iL2 - vB)/L2

diL3/dt = (d3*VBus - R3*iL3 - vB)/L3

dvB/dt  = (iL1 + iL2 + iL3
            - KS*(KS*vB - vDC)/RSAC - i48Load)/CB

dvDC/dt = ((KS*vB - vDC)/RSAC - m*iA)/CDC

diA/dt  = (m*vDC - RA*iA - vInj)/LA

dvInj/dt = (iA - iLoad)/CInj
```

with algebraic quantities and outputs

```text
m         = 2*dA - 1
iB        = iL1 + iL2 + iL3
iSAC,out  = (KS*vB - vDC)/RSAC
iSAC,in   = KS*iSAC,out
iAFB,in   = m*iA
vAFB      = m*vDC
vOut      = VSeriesBus + vInj.
```

The source `VSeriesBus` may be the same nominal 800 V bus or an independently modeled series-bus source, depending on the actual circuit connection; do not impose equality if the physical system uses separate sources.

## Cross-coupling check

The upstream-to-downstream and downstream-to-upstream paths are explicit:

```text
Buck -> SAC:     KS*vB contributes to iSAC,out.
SAC -> buck:     KS*iSAC,out is removed from the buck output capacitor.
SAC -> DC link:  iSAC,out charges/discharges CDC.
AFB -> DC link:  m*iA is drawn from CDC.
DC link -> AFB:  m*vDC drives the AFB inductor.
Load -> AFB:     iLoad directly changes the injection-capacitor current.
```

For example, a sudden increase in `iLoad` initially changes `dvInj/dt`; subsequent changes in `vInj` and `iA` affect the AFB DC-side current `m*iA`, the floating-link voltage `vDC`, the SAC output current, and finally the buck output capacitor and its three inductor currents.

Removing `KS*iSAC,out` from the buck capacitor equation would incorrectly make the cascade one-way coupled. Replacing `vDC` with `KS*vB` would remove the separately stored DC-link energy and its transient behavior.

## Load input choices

The plant accepts `iLoad(t)` as an external input. Different load laws can be implemented **outside** the seven ODEs without changing the plant subsystem:

```text
Resistive load:       iLoad = (VSeriesBus + vInj)/RLoad
Constant-power load:  iLoad = PLoad/(VSeriesBus + vInj)
Prescribed transient: iLoad = commanded waveform
```

For a constant-power load, the denominator must remain physically meaningful (positive, nonzero output voltage). The different load laws have different incremental impedances and therefore can change the linearized poles and damping even when the converter ODEs are unchanged.

If a 48 V shunt or other local buck-side load exists, retain its algebraic current:

```text
Resistive shunt:      i48Load = vB/Rsh
No local load:        i48Load = 0.
```

This local branch is not silently discarded: its presence should be checked against the actual PSIM schematic. For example, a 1.5-ohm shunt draws 32 A at 48 V and materially changes the operating point.

## Steady-state equations

For constant electrical inputs, duty ratios, and load current, set all seven state derivatives to zero. The resulting equilibrium relations are

```text
iA0        = iLoad0

iSAC,out0  = m0*iA0

KS*vB0 - vDC0 = RSAC*iSAC,out0

vInj0      = m0*vDC0 - RA*iA0

iL10 + iL20 + iL30 = KS*iSAC,out0 + i48Load0

d10*VBus0  = R1*iL10 + vB0

d20*VBus0  = R2*iL20 + vB0

d30*VBus0  = R3*iL30 + vB0

m0         = 2*dA0 - 1.
```

For matched phase components and equal duties, equal phase currents form a balanced steady-state solution. For unequal resistances or independent duties, the three current values must satisfy their individual phase equations.

These relations allow the initial conditions and duty offsets to be computed and checked before using the ODEs in Simulink or generating Jacobians. They should not be replaced with operating-point values from the earlier single-buck circuit without re-solving the new equilibrium.

## Energy consistency

The stored energy represented by the seven physical states is

```text
E = 0.5*L1*iL1^2 + 0.5*L2*iL2^2 + 0.5*L3*iL3^2
    + 0.5*CB*vB^2 + 0.5*CDC*vDC^2
    + 0.5*LA*iA^2 + 0.5*CInj*vInj^2.
```

Differentiating and substituting the seven ODEs gives

```text
dE/dt = VBus*(d1*iL1 + d2*iL2 + d3*iL3)
        - R1*iL1^2 - R2*iL2^2 - R3*iL3^2
        - RSAC*iSAC,out^2
        - RA*iA^2
        - vB*i48Load
        - vInj*iLoad.
```

The internal exchange terms between buck, SAC, DC-link capacitor, and AFB cancel. The SAC resistance contributes the nonnegative loss `RSAC*iSAC,out^2`. The term `vInj*iLoad` is power delivered by the **series injection stage**; the energy supplied directly by `VSeriesBus` is outside the converter's listed storage elements.

This result checks the coupling signs and the ideal SAC current-reflection relation without assuming the SAC is lossless overall.

## Modeling boundary

**Included in the locked seven-state model:**

- Three independent, averaged buck phase currents and individual inductor resistances.
- One common buck output-capacitor voltage (using actual total parallel capacitance).
- SAC nominal conversion ratio, finite equivalent output resistance, and power-conserving current reflection.
- Independent floating DC-link capacitor voltage.
- AFB duty-dependent bridge voltage and current relation.
- Combined AFB differential inductance/resistance and series-injection capacitance.
- Bidirectional **dynamic coupling** and selectable downstream/local-bus load laws.

**Intentionally excluded at this modeling level:**

- Switching transitions and interleaved PWM ripple; buck dead time and switch losses.
- SAC resonant-tank, transformer magnetizing/leakage, and switching-frequency dynamics.
- Semiconductor nonlinearities, detailed converter parasitics, and protection logic.
- Controller integrator states, observers, and numerical discretization.
- Separate voltage states for capacitors electrically connected in parallel, or current states for inductors constrained to carry the same series current.

This model is **component-representative within its averaged bandwidth**, not an exact switching-circuit model. In particular, SAC impedance and dynamics near or above its neglected internal bandwidth cannot be validated using the constant `KS`/`RSAC` approximation alone. A zero-resistance ideal SAC limit also requires consistent treatment of the constrained DC-link voltage and its reflected capacitor energy; it is not obtained by simply deleting `CDC`.

The seven-state formulation is the locked baseline for subsequent operating-point analysis, linearization, modal analysis, disturbance-frequency analysis, and control development.

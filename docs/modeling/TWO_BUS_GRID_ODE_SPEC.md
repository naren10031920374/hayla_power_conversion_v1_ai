# v0.5 Two-Bus Cross-Injection Grid ODE Specification

## Scope

This document defines the first two-bus extension of the validated v0.4
converter. Two identical controlled converters are used:

- `Converter_12`: powered from Bus 1 and injecting a series voltage into Bus 2;
- `Converter_21`: powered from Bus 2 and injecting a series voltage into Bus 1.

The automatic common/differential supervisory controller is deferred to v0.6.
Version 0.5 uses commanded signed injection-voltage references and independent
commanded local load currents so that topology, signs, limits, and energy
accounting can be checked first.

## Bus and feeder definitions

`v1` and `v2` are the pre-injection terminal voltages of the two source buses.
The post-injection feeder nodes are

```text
VT1 = v1 + vInj21
VT2 = v2 + vInj12
```

where positive `vInj12` and `vInj21` add voltage in the direction from the
converter source bus toward the opposite bus feeder.

Define positive intertie current from post-injection node 1 to node 2:

```text
iT > 0: Bus 1 supplies Bus 2
```

The finite intertie is modeled as

```text
LT*diT/dt = VT1 - VT2 - RT*iT.
```

The measured current delivered by each post-injection feeder is

```text
iF1 = iLoad1 + iT
iF2 = iLoad2 - iT
```

These feeder currents are the `iLoad` inputs to `Converter_21` and
`Converter_12`, respectively. The intertie current is not substituted for the
post-injection load measurement.

## Limited Thevenin source equations

Each source has an ideal EMF `E`, series resistance `RS`, bus capacitance `CB`,
and independent source/sink current limits:

```text
iS = sat((E - v)/RS, -ISinkMax, ISourceMax)
CB*dv/dt = iS - iF - iConv.
```

The converter input current is approximated by the averaged buck input
current:

```text
iConv12 = dB12*iB12
iConv21 = dB21*iB21.
```

`iS` is positive when the source supplies current to its bus and negative when
the source absorbs returned power. The v0.5 default is bidirectional with
`ISourceMax = ISinkMax = 125 A` per user specification.

## Converter interfaces

Each converter unit retains the v0.4 five-state averaged plant and local buck
and AFB controllers. The external interface is:

```text
Inputs:  vBRef, vInjRef, iLoad, VBus
Outputs: iB, vB, vDC, iA, vInj, vOut, dB
```

The converter powered from Bus 1 receives `VBus = v1` and `iLoad = iF2`.
The converter powered from Bus 2 receives `VBus = v2` and `iLoad = iF1`.

## Provisional v0.5 values

```text
E1 = E2 = 800 V
PSourceMax1 = PSourceMax2 = 100 kW
RS1 = RS2 = 0.08 ohm
CB1 = CB2 = 8 mF
ISourceMax = ISinkMax = 125 A
RT = 10 mOhm
LT = 1 mH (retained provisionally pending measurement)
iLoad1 = iLoad2 = 40.36 A nominally
vInjRef12 = vInjRef21 = 0 V by default; manual references within [-5 V, +5 V]
```

The 100 kW rating, bidirectional 125 A limits, and 10 mOhm busbar resistance
are user specified. Source ESR, capacitance, and tie inductance remain
provisional; the 1 mH tie inductance must not be interpreted as a measured
short-busbar transient parameter.

## Power and energy accounting

The model shall log, for both buses and both converters:

```text
Psource_internal = E*iS
Psource_terminal = v*iS
Psource_ESR_loss = RS*iS^2
Pconverter_input = VBus*iConv
Pload = VT*iLoad
Ptie_loss = RT*iT^2
Ptie_transfer = 0.5*(VT1 + VT2)*iT
source_loading_difference_pct = 100*(Psource_internal1/100 kW
                                     - Psource_internal2/100 kW)
```

`Ptie_transfer` is positive for power flow from post-injection node 1 toward
node 2. It is a signed user-facing transfer metric; `Ptie_loss` remains a
nonnegative loss metric.

The integrated residual shall compare source energy against local-load energy,
intertie loss, source ESR loss, converter losses represented by the averaged
plant, and the change in stored energy. The residual is a validation diagnostic,
not an additional plant state.

## Symmetric equilibrium

The nominal symmetric case uses equal load currents and equal injection
references. The required target is

```text
iT = 0
v1 approximately 800 V
v2 approximately 800 V
VT1 approximately 800 V
VT2 approximately 800 V
```

The converter internal initial conditions are calculated using the existing v0.4
equilibrium helper and are applied independently to both converter units.

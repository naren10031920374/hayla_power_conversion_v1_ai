# v0.6 Three-Bus Cross-Injection Ring

## Physical nodes and signs

Converters `AB`, `BC`, and `CA` draw their buck input power from the first
letter's pre-injection bus and apply their AFB series voltage to the second
letter's post-injection node. Each local load and both incident ties connect
at that bus's single post-injection node. No direct ideal injection-voltage
source is placed in the network.

```text
VT_A = vBus_A + vInj_CA
VT_B = vBus_B + vInj_AB
VT_C = vBus_C + vInj_BC
```

Canonical positive tie current and signed transfer power flow A to B, B to C,
and A to C. Converter `CA` direction is independent of tie `AC` sign.

```text
L_AB*diTie_AB/dt = VT_A - VT_B - R_AB*iTie_AB
L_BC*diTie_BC/dt = VT_B - VT_C - R_BC*iTie_BC
L_AC*diTie_AC/dt = VT_A - VT_C - R_AC*iTie_AC

iF_A = iLoad_A + iTie_AB + iTie_AC
iF_B = iLoad_B - iTie_AB + iTie_BC
iF_C = iLoad_C - iTie_BC - iTie_AC
```

`iF_A`, `iF_B`, and `iF_C` are the actual currents through the respective
post-injection series stages, including local load and both ties. They are
the `iLoad` plant and outer-controller inputs to converters `CA`, `AB`, and
`BC`, respectively. Converter input currents are `iConv_XY=dB_XY*iB_XY`.

```text
iSource_X = sat((E_X-vBus_X)/RS_X, -125 A, +125 A)
CB_X*dvBus_X/dt = iSource_X - iF_X - iConv_XY
```

The last term is the converter powered from bus X: `AB` for A, `BC` for B,
and `CA` for C. Each converter retains the five ODEs in `PLANT_ODE_SPEC.md`
and the unretuned v0.4 local controllers.

## Default and parameter provenance

Each source has 800 V EMF, 100 kW rating, and symmetric 125 A source/sink
limits. Each tie has 10 mOhm resistance (user specified) and 1 mH inductance
(provisional pending measurement). Source ESR 0.08 ohm and bus capacitance
8 mF remain provisional. Manual commands are bounded by the existing +/-5 V
injection reference envelope. The initial demonstration uses load commands
`[40.36,20.18,30.27] A` on A/B/C and references `[0.10,0,-0.05] V` on
AB/BC/CA. These are demonstration values, not measured ratings.

The parameter initializer solves all three source-bus voltages, all three
tie currents, and each converter's five-state plant equilibrium with the
chosen constant commands. It checks the source limits and converter duties
before generation. The inherited sampled controllers can cause a short
startup adjustment because their discrete internal memories are retained.

## Measurement definitions

```text
pTieTransfer_XY = (VT_X+VT_Y)*iTie_XY/2
pTieLoss_XY = R_XY*iTie_XY^2
pLoad_X = VT_X*iLoad_X
pSourceInternal_X = E_X*iSource_X
pSourceTerminal_X = vBus_X*iSource_X
sourceUtil_X = pSourceInternal_X/100000
pConvInput_XY = vBus_X*iConv_XY
pConvOutput_XY = vInj_XY*iF_Y
```

`pTieTransfer` is a signed midpoint metric; actual sending and receiving
terminal powers differ by `pTieLoss`. Source-terminal power, all load powers,
tie losses, retained converter resistive losses, and stored-energy change
form the system energy balance. Under current saturation, `(E-vBus)*iSource`
is the source-path power drop; `RS*iSource^2` alone does not equal that drop.

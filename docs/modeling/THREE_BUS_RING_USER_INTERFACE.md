# v0.6 Three-Bus Ring: interactive use and names

Open `models/hyala_three_bus_ring_v0_6.slx`. Double-click **User Inputs**
and edit the three Bus Load Current constants and three Converter Injection
Ref constants. Press the Simulink **Run** button; the model loads parameters
through its callbacks and opens **Main Results** at completion. The constants
retain their displayed values when Run is pressed.

**Main Results** contains ready-to-view Scope blocks for Bus Voltages
(`vBus_A/B/C` before injection and `VT_A/B/C` after injection), Tie Currents,
Source Loading (per-unit fractions), and Power Results. Power Results has
Tie Transfer Power (signed W), Source Power (internal and terminal W), and
Load Power (W). Advanced Diagnostics logs feeder currents, converter input
currents, injection voltages, and converter states. All logs cover the entire
simulation interval. Source utilization of 0.25 means 25% of the 100 kW
internal rating; multiply by 100 for percent.

`AB`, `BC`, `CA` on a **converter** mean source bus to injection bus. `AB`,
`BC`, `AC` on a **tie** are canonical endpoint pairs with positive current
and power A to B, B to C, and A to C. Thus `Converter CA` injects into Bus A,
while `iTie_AC` positive means Bus A exports toward Bus C.

The root has only User Inputs, Three-Bus Ring, and Main Results. In the ring,
Bus A/B/C Units hold their own source dynamics and their outgoing converters;
Post-Injection Ring holds the three tie ODEs and feeder KCL; Measurements
packages named results. The copied v0.4 converter dynamics and local controls
remain unchanged. The ring network contains no direct ideal voltage source:
each `VT` is the source-bus state plus its incoming converter's dynamic AFB
injection state.

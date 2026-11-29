# v0.5 Simulink interface and layout acceptance

The earlier generated root diagram is rejected. Its large set of local
Goto/From tags and numbered `v05_signal_*` labels do not form a readable
system diagram. A layout pass or automatic arrangement of those same blocks
does not meet this requirement.

## Root view

The root shall expose three functional areas, left to right:

1. **User Inputs**: four editable, unit-labeled Constant blocks for Bus 1 load
   current, Bus 2 load current, Converter 12 injection reference, and
   Converter 21 injection reference. Pressing Run uses these block values
   without an external command and without a callback resetting them.
2. **Two-Bus Electrical System**: a single navigable structural subsystem.
   Inside it, Bus 1 and Bus 2 occupy separate horizontal lanes and the
   intertie sits between their post-injection nodes. Source and converter
   dynamics live inside their respective bus lane. The two opposite feeder
   current paths and both series-injection directions remain visible.
3. **Main Results**: directly accessible full-run plots for bus voltages,
   post-injection voltages, tie current, signed tie-transfer power, tie loss,
   injection voltages, source currents, source power/utilization, and the
   source-loading difference. Debug-only plant/controller signals live in an
   Advanced Diagnostics child and remain logged.

The four user commands may enter the electrical-system subsystem as explicit
scalars. A named measurement bus may carry cohesive results into Main Results.
At the root, no local Goto/From blocks, auto-generated numbered signal labels,
source-parameter constants, or debug instrumentation may obscure the topology.

The generated network diagrams use explicit port-handle connections followed
by Simulink Auto Arrange at each completed diagram level. Generated lines shall
not be deleted and reconstructed from screen coordinates after arrangement.

## Leaf views and scaling

Source dynamics shall show the Thevenin voltage difference, resistance,
bidirectional current limiter, bus-capacitor KCL, and voltage integrator as a
left-to-right calculation. Parameter constants shall not be placed beneath a
large multi-input MATLAB Function block with diagonal crossings. Each bus lane
uses one shared construction helper so bus indices and cross-injection polarity
cannot silently diverge.

For more buses, replicate the bus-lane unit and connect it through explicit
named intertie interfaces. Main Results may select a bus and compare bus pairs;
the user does not acquire more MATLAB command-window setup work.

## Required acceptance

- Inspect root, both bus lanes, intertie, source leaves, inputs, and results at
  normal zoom. No overlapping tags, blocks, labels, or lines; no signal route
  through a subsystem; no unexplained diagonal or reversed connection.
- Four edited values survive pressing Run and produce the corresponding
  simulation, with the result groups available without choosing dozens of SDI
  signals manually.
- References reach the tie only through the corresponding AFB-controlled
  converter's dynamic `vInj` state. The two source-current paths and the
  source-power accounting use the matching bus and converter identifiers.
- Preserve the earlier rejected v0.5 artifact until the replacement model
  compiles, runs, passes the objective checker, and receives user visual review.

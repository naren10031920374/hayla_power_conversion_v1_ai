# Simulink Model Generation Standard

## Purpose and applicability

This standard defines mandatory rules for generated and manually maintained
Simulink models. It is architecture-neutral and applies to plants, controllers,
observers, estimators, test harnesses, and Stateflow-integrated designs.

Project-specific architecture profiles may refine this standard but must not
weaken its mandatory readability, traceability, or verification rules without a
documented deviation.

The rules are informed by the MathWorks Advisory Board guidance for functional
subsystems, signal flow, signal-line construction, block sizing, signal labels,
and local Goto/From scope.

## 1. Hierarchy and layer types

1. Every subsystem shall represent a coherent function, physical stage,
   equation group, interface, or instrumentation responsibility. A subsystem
   shall not exist only to hide clutter or save canvas space.
2. Structural layers shall contain functional subsystems, model ports, routing
   blocks, and concise annotations. Primitive mathematical blocks shall not be
   mixed into a structural layer.
3. Data-flow or leaf layers shall contain primitive implementation blocks and
   shall not mix unrelated functional subsystems into the same equation canvas.
4. Virtual subsystems shall be used for graphical decomposition unless atomic
   execution, scheduling, code generation, or reuse explicitly requires a
   nonvirtual boundary.
5. Normal hierarchy shall not exceed the root plus three implementation levels.
   Additional depth requires a documented reason.
6. A structural layer should contain no more than seven functional subsystems.
   A leaf should contain no more than approximately 20 primitive blocks.
   Exceeding either threshold produces a review warning and normally requires
   further functional decomposition.
7. Inports and Outports shall have stable port numbers and shall be ordered by
   signal role: commands, disturbances, states, primary outputs, diagnostics.

## 2. Layout grid and block placement

1. Generated diagrams shall use a consistent alignment rhythm. When Simulink
   Auto Arrange is the declared layout authority, its positions and block sizes
   are authoritative and are exempt from a fixed pixel-grid requirement.
2. Normal processing shall flow from left to right. Parallel calculations shall
   be arranged from top to bottom.
3. Feedback shall flow from right to left through a clearly reserved upper or
   lower routing corridor and shall not pass through the forward data path.
4. Blocks in the same processing row shall have aligned vertical centers.
   Related rows shall use consistent vertical spacing.
5. Maintain at least 80 pixels of horizontal space between processing blocks and
   at least 40 pixels of vertical space between parallel rows.
6. Inports shall form an aligned left column and Outports an aligned right
   column. Ports shall be positioned close to the row they serve.
7. Blocks shall use consistent sizes by block type. A block shall be enlarged
   only enough to keep its icon and parameter expression recognizable.
8. A subsystem shall not be made excessively wide merely to expose every port
   name. External signal labels shall provide interface readability.
9. A generated layer should fit within a 1600 by 900 pixel canvas at normal
   zoom. Exceeding this bound produces a decomposition warning.
10. Simulink Auto Arrange should be the final layout authority for generated
    diagrams unless a project profile documents a manually maintained layout.
    Generators shall arrange each completed diagram only after all blocks and
    port connections for that diagram exist.

## 3. Signal routing

1. A direct signal connection should be straight when its ports are aligned.
   Other direct connections shall use Simulink orthogonal autorouting. Bend
   count is a review concern rather than a connection-construction rule.
2. U-shaped routes, direction reversals, routes that wrap around a source or
   destination port, and unnecessary detours are prohibited.
3. Signal lines shall not pass through blocks, block names, signal labels,
   annotations, or ports unrelated to the connection.
4. A routed line shall retain at least one 20-pixel grid unit of clearance from
   unrelated ports, blocks, labels, and parallel signals.
5. Distinct signals shall not share overlapping line segments. Parallel routes
   shall retain at least one grid unit of visible separation.
6. Avoid signal-line crossings. If a crossing would be required, first revise
   block placement, hierarchy, routing corridors, or the interface structure.
7. One branching point shall create no more than two sub-branches. Additional
   destinations shall use successive branch points.
8. All signals crossing a subsystem boundary shall have explicit names.
9. Connections between structural subsystems shall remain visually apparent.
   Feedback-coupled subsystems shall show at least one visible connection in
   each direction.
10. Pass-through subsystems used only to route unused signals are prohibited.

If Auto Arrange cannot produce a readable direct route, first reduce fanout,
use a cohesive bus, use a local Goto/From route inside a leaf layer, or split
the diagram by function. Do not repair the route by deleting it and rebuilding
it from pixel coordinates.

## 4. Goto/From and buses

1. Direct signal lines are the default.
2. Goto/From may be used within one leaf layer when a signal feeds at least
   three nonadjacent consumer groups or a direct feedback route would cross
   multiple processing columns.
3. Goto visibility for ordinary signal flow shall be `local`. Global Goto/From
   is prohibited unless a separately approved control-flow architecture
   requires it.
4. A Goto/From tag shall not cross a subsystem boundary.
5. An Inport shall not connect exclusively to a Goto. A From shall not connect
   directly to an Outport.
6. Tags shall use the routed signal name with a `_local` suffix when needed to
   avoid ambiguity.
7. Explicit scalar interfaces are preferred for up to six related signals in
   one direction.
8. A named bus should be used when a cohesive interface exceeds six signals or
   when a group consists primarily of diagnostics or monitoring data.
9. Buses shall not combine unrelated signals or conceal physical coupling.

## 5. Naming, labels, and documentation

1. Names shall describe physical or algorithmic meaning, not block geometry.
2. State signals, commands, disturbances, algebraic quantities, and diagnostics
   shall follow the project naming convention consistently.
3. Every signal entering or leaving a subsystem shall display its name at the
   boundary.
4. Each functional subsystem shall include a concise description of its purpose,
   states, inputs, outputs, and governing equations.
5. Equation annotations belong at the relevant leaf layer. Structural levels
   shall contain only short architecture or usage notes.
6. Colors, shadows, and decorative formatting shall be minimal and consistent.
   Meaning shall not depend on color alone.

## 6. Interactive usability and data visibility

1. Opening and running a model from the Simulink editor shall not require the
   user to execute a separate setup script manually.
2. Required parameters shall load through a model callback or model workspace.
3. Primary states and required diagnostics shall be logged for the complete
   simulation interval.
4. Interactive runs shall provide an obvious result-viewing path, such as the
   Simulation Data Inspector or clearly named Scope blocks.
5. Headless generation, inspection, and simulation shall remain separate
   operations so failures can be located precisely.

## 7. Generator requirements

1. Model generators shall use reusable helpers for hierarchy, standard block
   roles, named interfaces, direct port connections, and layout finalization.
2. Generators shall connect explicit source and destination port handles. They
   shall not infer connectivity from screen coordinates, and shall not delete
   and reconstruct connected lines after moving blocks. Simulink autorouting
   and Auto Arrange shall operate on those existing port connections.
3. Auto Arrange shall be applied independently at each completed diagram level.
   Existing validated child models may be excluded when their internal layout
   is intentionally preserved.
4. Generators shall not overwrite a validated revision. A behaviorally changed
   or materially refactored model shall receive a new revision artifact.
5. The generated `.slx` and its generator source shall both be versioned.
6. Generated caches, compiled artifacts, and simulation results shall remain
   excluded from version control unless explicitly required as reference data.

## 8. Verification policy

Objective violations shall fail generation or inspection:

- overlapping blocks;
- dangling line leaves, missing intended destinations, or source-less root
  lines;
- signal lines passing through unrelated blocks;
- overlapping signal-line segments;
- signal routes through unrelated blocks or ports;
- prohibited or nonlocal Goto/From usage;
- unnamed subsystem-boundary signals;
- unconnected required ports or blocks;
- primitive blocks mixed into a declared structural layer;
- more than two sub-branches at one branch point;
- missing required callbacks or logging.

The following produce warnings and require review rather than automatic failure:

- excessive leaf block count;
- excessive structural subsystem count;
- excessive hierarchy depth;
- canvas bounds above the recommended size;
- subjective grouping or annotation concerns.

Every generated revision shall also pass:

1. model compilation;
2. state-count and sample-time inspection;
3. equation/sign inspection;
4. required simulation checks;
5. regression against the preceding validated revision when behavior is meant
   to remain unchanged;
6. exported-image visual review of every structural and leaf layer.

Any exception shall identify the rule, affected model path, technical reason,
and approving reviewer.

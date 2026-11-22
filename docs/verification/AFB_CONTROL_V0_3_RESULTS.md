# AFB Controller v0.3 Verification Results

## Configuration

The checks use the exact PSIM-derived controller values documented in
`docs/modeling/AFB_CONTROLLER_SPEC.md`. The plant remains the five-state v0.2
continuous-time model. Controller feedback is sampled at 50 us.

## Structural inspection

```text
Continuous plant states: 5
Controller ZOH blocks:   4
Controller sample time:  50 us
Style errors:            0
Style warnings:          0
```

The inspection confirms that the existing plant gains, signs, integrator
ownership, and AFB modulation relation remain unchanged.

## Near-nominal regulation case

The plant initial state is calculated from the five equilibrium relations for
the retained 40.36 A load and 5 V injection target. Controller persistent
states retain the zero/initial values from the supplied PSIM code.

```text
Mean vInj over final 5 ms:  5.00019143 V
Mean iA over final 5 ms:   40.3599991 A
Mean dA over final 5 ms:    0.729960761
Full-run dA range:          0.708333333 to 0.731279237
```

This case satisfies the tracking and unsaturated-duty acceptance limits.

## Zero-energy startup diagnostic

The second case retains the original zero-energy plant initial conditions and
applies the prescribed 40.36 A load immediately.

```text
Final vInj:          5 V
Final iA:           40.36 A
Full-run dA range:   0.05 to 0.95
```

The simulation completes with finite trajectories and bounded duty. Both duty
limits are reached during the severe startup transient, so this run is retained
as a stress diagnostic rather than a controller-tuning reference.

# Timetable updates

## Compile once and score multiple assignments

Two classes take one slot each. Both use the same room and must be
scheduled without a break. The second class can start at slot 2 or 3.

```@example timetable
using ConstraintModels
a = AcademicPlacement(1, 1, 1)
b = AcademicPlacement(1, 3, 1)
earlier = AcademicPlacement(1, 2, 1)
classes = [AcademicActivity(:first, 1, [a]), AcademicActivity(:second, 1, [b, earlier])]
rule = AcademicMaxBreaks([:first, :second], 0, 0)
score = TimetableConflictError(classes, [20]; distributions = (rule,), day_count = 1)
values = [a, b]
@assert score(values) == 1
@assert score([a, earlier]) == 0
score(values)
```

The cost object compiles room use and rule incidence during construction.
Keep the same object while changing the placement vector in activity order.
Rebuild it if the activity definitions, allowed rooms or rules change.
Global rules reuse internal interval storage. Concurrent calls on the
same object can allocate temporary storage when another call is using it.

## Evaluate a proposed move

The incremental interface in Constraints.jl maintains an independent copy of
the current assignment per trajectory. A candidate query leaves it unchanged.

```@example timetable
import Constraints as C
state = C.initialize_invariant(score, values)
move = (C.InvariantChange(2, b, earlier),)
@assert C.candidate_value(state, move) == 0
@assert C.invariant_value(state) == 1
@assert C.commit_changes!(state, move) == 0
@assert C.rollback_changes!(state, move) == 1
values[2] = earlier
@assert C.rebuild_invariant!(state, values) == score(values) == 0
C.invariant_value(state)
```

The old value in each move must agree with the state. Roll back only a
committed move. Use one invariant per concurrent search. Rebuilding an
invariant with another assignment reuses its placement and interval vectors.
The catalog in `perf/scenarios.toml` separates construction, full scoring,
candidate checks, rebuilding and commit with rollback.

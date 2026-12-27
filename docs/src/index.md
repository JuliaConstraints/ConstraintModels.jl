```@meta
CurrentModule = ConstraintModels
```

# ConstraintModels

Build mathematical models and evaluate academic timetables. Each constructor returns the representation selected by its modeling interface.

## Build a model

```@example queens
using ConstraintModels
model, queens = n_queens(8)
@assert length(queens) == 8
length(queens)
```

The model contains one decision per queen. Building it does not start a search.
For repeated scoring without running a solver, see [Timetable updates](timetables.md).

## API reference

```@index
```

```@autodocs
Modules = [ConstraintModels]
```

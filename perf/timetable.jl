module TimetableCases

using ConstraintModels
import Constraints as C

construct(ctx) = TimetableConflictError(ctx.activities, ctx.capacities;
    distributions = ctx.rules, day_count = 1)
evaluate(ctx) = ctx.cost(ctx.values)
rebuild(ctx) = C.rebuild_invariant!(ctx.state, ctx.values)
candidate(ctx) = C.candidate_value(ctx.state, ctx.changes)
function commit_rollback(ctx)
    moved = C.commit_changes!(ctx.state, ctx.changes)
    restored = C.rollback_changes!(ctx.state, ctx.changes)
    return (moved, restored)
end

function make_case(params)
    operation = getproperty(@__MODULE__, Symbol(params["operation"]))
    n = Int(params["size"])
    function prepare()
        values = [AcademicPlacement(1, 2i, 1) for i in 1:n]
        activities = [AcademicActivity(i, 1, [values[i], AcademicPlacement(1, 2i + 1, 1)])
                      for i in 1:n]
        rules = (AcademicMaxBreaks(1:n, 0, 0),)
        inputs = (; activities, capacities = [20], rules)
        cost = construct(inputs)
        state = C.initialize_invariant(cost, values)
        changes = (C.InvariantChange(1, values[1], activities[1].placements[2]),)
        return (; inputs..., cost, state, values, changes)
    end
    # The first move closes one of the gaps between consecutive activities.
    function verify(ctx, result)
        C.invariant_value(ctx.state) == n - 1 || return false
        ctx.state.placements == ctx.values || return false
        operation === construct && return result(ctx.values) == n - 1
        operation === candidate && return result == n - 2
        operation === commit_rollback && return result == (n - 2, n - 1)
        return result == n - 1
    end
    return (; prepare, operation, verify)
end

end

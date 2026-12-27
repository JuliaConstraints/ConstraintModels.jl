function _cut_parameters(graph, source, sink, interdiction)
    graph isa AbstractMatrix || throw(ArgumentError("capacities must form a matrix"))
    Base.require_one_based_indexing(graph)
    n = size(graph, 1)
    n == size(graph, 2) || throw(DimensionMismatch("capacity matrix must be square"))
    for vertex in (source, sink)
        vertex isa Integer && !(vertex isa Bool) && 1 <= vertex <= n ||
            throw(ArgumentError("source and sink must be vertex indices in 1:$n"))
    end
    source != sink || throw(ArgumentError("source and sink must be distinct"))
    interdiction isa Integer && !(interdiction isa Bool) && interdiction >= 0 ||
        throw(ArgumentError("interdiction must be a nonnegative integer"))
    all(c -> c isa Real && c >= 0 && isfinite(Float64(c)), graph) ||
        throw(ArgumentError("capacities must be finite and nonnegative"))
    # Cap before converting to Int, including for large unsigned budgets.
    return Int(source), Int(sink), Int(min(interdiction, length(graph)))
end

function mincut(graph, source, sink, interdiction, ::Val{:raw})
    source, sink, budget = _cut_parameters(graph, source, sink, interdiction)
    m = model(; kind = :cut)
    n = size(graph, 1)
    separator = n + 1
    d = domain(0:n)
    foreach(_ -> variable!(m, d), 1:separator)
    constraint!(m, Constraints.penalty_f(USUAL_CONSTRAINTS[:ordered]), [source, separator, sink])
    constraint!(m, Constraints.penalty_f(USUAL_CONSTRAINTS[:all_different]), 1:separator)
    objective!(m, ranks -> LS.o_mincut(graph, ranks; interdiction = budget))
    return m
end

function mincut(graph, source, sink, interdiction, ::Val{:JuMP})
    source, sink, budget = _cut_parameters(graph, source, sink, interdiction)
    m = JuMP.Model(CBLS.Optimizer)
    n = size(graph, 1)
    separator = n + 1
    @variable(m, 0 ≤ X[1:separator] ≤ n, Int)
    @constraint(m, [X[source], X[separator], X[sink]] in Ordered())
    @constraint(m, X in AllDifferent())
    obj(ranks) = LS.o_mincut(graph, ranks; interdiction = budget)
    @objective(m, Min, ScalarFunction(obj, X))
    return m, X
end

"""
    mincut(graph; source, sink, interdiction=0, modeler=:JuMP)

Build a minimum directed source–sink cut model. The square, one-based matrix
`graph` gives finite nonnegative capacities from row vertices to column vertices.
Use distinct vertex indices `source` and `sink`. A symmetric matrix represents
an undirected graph. Keep the matrix unchanged while solving.

For `n` vertices the first `n` variables rank the vertices and the last ranks
the separator. The ranks permute `0:n`. Vertices below the separator form the
source side, and vertices above it form the sink side. Only arcs from the
source side to the sink side contribute. For each cut, `interdiction=k`
discards up to `k` of its largest crossing capacities before summing the rest.

The default returns `(model, ranks)` for JuMP with CBLS. Use `modeler=:raw`
for a LocalSearchSolvers model. Both use heuristic search. Check for a feasible
result before reading its ranks, and do not assume optimality.
"""
function mincut(graph; source, sink, interdiction = 0, modeler = :JuMP)
    return mincut(graph, source, sink, interdiction, Val(modeler))
end

@testitem "mincut rank feasibility and directed capacities" default_imports=false begin
    using Test, JuMP
    import ConstraintModels: mincut
    import LocalSearchSolvers as LS

    graph = [0 2 3; 4 0 1; 8 9 0]
    for source in 1:3, sink in 1:3, budget in 0:2
        source == sink && continue
        third = 6 - source - sink
        raw = mincut(graph; source, sink, interdiction = budget, modeler = :raw)
        model, x = mincut(graph; source, sink, interdiction = budget)
        @test objective_sense(model) == JuMP.MOI.MIN_SENSE
        @test all(v -> is_integer(v) && lower_bound(v) == 0 && upper_bound(v) == 3, x)
        JuMP.MOI.Utilities.attach_optimizer(backend(model))
        translated = unsafe_backend(model).backend_model
        seen = Set{Bool}()
        for ranks in Iterators.product(0:3, 0:3, 0:3, 0:3)
            values = collect(ranks)
            valid = allunique(values) && values[source] < values[4] < values[sink]
            for m in (raw, translated)
                @test iszero(LS.compute_costs(m, values, nothing)) == valid
            end
            valid || continue
            # A three-vertex cut has two outgoing arcs. The direct arc always
            # crosses, and the third vertex determines which other arc crosses.
            left = values[third] < values[4]
            push!(seen, left)
            a = graph[source, sink]
            b = left ? graph[third, sink] : graph[source, third]
            expected = budget == 0 ? a + b : budget == 1 ? min(a, b) : 0
            @test LS.compute_objective(raw, values) == expected
            @test LS.compute_objective(translated, values) == expected
        end
        @test seen == Set([true, false])
    end
end

@testitem "mincut solves preserve directed ranks and ties" default_imports=false begin
    using Test, JuMP
    import ConstraintModels: mincut
    import LocalSearchSolvers as LS

    # Both arcs entering the sink have equal capacity. Interdicting one
    # removes exactly one occurrence. Reverse arcs must never contribute.
    graph = [0 30 40; 2.5 0 8; 2.5 1 0]
    expected = [3, 0, 1, 2]
    for (budget, score) in ((0, 5.0), (1, 2.5), (typemax(UInt), 0.0))
        raw = mincut(graph; source = 2, sink = 1, interdiction = budget, modeler = :raw)
        model, x = mincut(graph; source = 2, sink = 1, interdiction = budget)
        for (i, rank) in enumerate(expected)
            LS.update_domain!(raw, i, LS.domain(rank:rank))
            set_lower_bound(x[i], rank)
            set_upper_bound(x[i], rank)
        end
        options = LS.Options(iteration = 4, time_limit = Inf, print_level = :silent,
            log_mode = :silent, log_to_file = false, progress_mode = :none,
            process_threads_map = Dict(1 => 1))
        solver = LS.solver(raw; options)
        LS.solve!(solver)
        @test LS.has_solution(solver)
        @test collect(LS.best_values(solver)) == expected
        @test LS.best_value(solver) == score

        set_silent(model)
        set_optimizer_attribute(model, "iteration", 4)
        set_optimizer_attribute(model, "threads", 1)
        optimize!(model)
        @test primal_status(model) == JuMP.MOI.FEASIBLE_POINT
        @test value.(x) == expected
        @test objective_value(model) == score
    end
end

@testitem "mincut rejects malformed networks" default_imports=false begin
    using Test
    import ConstraintModels: mincut
    for modeler in (:raw, :JuMP)
        build(graph; source = 1, sink = 2, interdiction = 0) =
            mincut(graph; source, sink, interdiction, modeler)
        @test_throws DimensionMismatch build(zeros(2, 3))
        @test_throws ArgumentError build(zeros(2, 2); source = 0)
        @test_throws ArgumentError build(zeros(2, 2); source = 2)
        @test_throws ArgumentError build(zeros(2, 2); sink = 3)
        for budget in (-1, 1.5, true)
            @test_throws ArgumentError build(zeros(2, 2); interdiction = budget)
        end
        for invalid in (-1.0, Inf, NaN)
            @test_throws ArgumentError build([0 invalid; 0 0])
        end
    end
end

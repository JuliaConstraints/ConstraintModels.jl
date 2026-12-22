function golomb(n, L, ::Val{:raw})
    m = model(; kind=:golomb)

    # Add variables
    d = domain(0:L)
    foreach(_ -> variable!(m, d), 1:n)

    # Extract error function from usual_constraint
    e1 = (x; kargs...) -> Constraints.penalty_f(USUAL_CONSTRAINTS[:all_different])(x; kargs...)
    e2 = (x; kargs...) -> Constraints.penalty_f(USUAL_CONSTRAINTS[:all_equal])(x; kargs...)
    e3 = (x; kargs...) -> Constraints.penalty_f(USUAL_CONSTRAINTS[:dist_different])(x; kargs...)

    # # Add constraints
    constraint!(m, e1, 1:n)
    constraint!(m, e2, 1:1)
    for i in 1:(n-1), j in (i+1):n, k in i:(n-1), l in (k+1):n
        (i, j) < (k, l) || continue
        constraint!(m, e3, [i, j, k, l])
    end

    # Add objective
    objective!(m, o_dist_extrema)

    return m
end

function golomb(n, L, ::Val{:JuMP}; optimizer=CBLS.Optimizer)
    m = JuMP.Model(optimizer)

    @variable(m, 0 ≤ X[1:n] ≤ L, Int)

    @constraint(m, X in AllDifferent()) # different marks
    @constraint(m, X in Ordered()) # for output convenience, keep them ordered

    # No two pairs have the same length
    for i in 1:(n-1), j in (i+1):n, k in i:(n-1), l in (k+1):n
        (i, j) < (k, l) || continue
        @constraint(m, [X[i], X[j], X[k], X[l]] in DistDifferent())
    end

    # Add objective
    @objective(m, Min, ScalarFunction(maximum))

    return m, X
end

function _portable_golomb(n, L, optimizer)
    n isa Integer && !(n isa Bool) && 1 <= n <= typemax(Int) ||
        throw(ArgumentError("Golomb requires a positive integer number of marks"))
    L isa Integer && !(L isa Bool) && 0 <= L < maxintfloat(Float64) ||
        throw(ArgumentError("portable Golomb requires an exactly representable integer length bound"))
    n, L = Int(n), Int(L)
    m = isnothing(optimizer) ? JuMP.Model() : JuMP.Model(optimizer)
    @variable(m, 0 <= X[1:n] <= L, Int)
    @constraint(m, X[1] == 0)
    @constraint(m, [i in 1:(n - 1)], X[i] + 1 <= X[i + 1])

    distances = [X[j] - X[i] for i in 1:(n - 1) for j in (i + 1):n]
    bound = L + 1
    for i in eachindex(distances), j in (i + 1):length(distances)
        direction = @variable(m, binary=true)
        difference = distances[i] - distances[j]
        @constraint(m, difference >= 1 - bound * direction)
        @constraint(m, difference <= -1 + bound * (1 - direction))
    end
    @objective(m, Min, X[n])
    return m, X
end

"""
    golomb(n, L=n²; modeler=:JuMP, formulation=:native, optimizer=nothing)

Model the Golomb problem of `n` marks on the ruler `0:L`. The default JuMP
formulation uses CBLS constraint sets. Select `formulation=:portable` for a
JuMP model with affine integer constraints and binary distance comparisons.
The portable model can be built without an optimizer and fixes the first mark
at zero. Use `modeler=:raw` for the native LocalSearchSolvers model.
"""
function golomb(n, L=n^2; modeler=:JuMP, formulation=:native, optimizer=nothing)
    if modeler === :raw
        formulation === :native && isnothing(optimizer) ||
            throw(ArgumentError("the raw Golomb model uses the native formulation"))
        return golomb(n, L, Val(:raw))
    elseif modeler === :JuMP && formulation === :portable
        return _portable_golomb(n, L, optimizer)
    elseif modeler === :JuMP && formulation === :native
        return golomb(n, L, Val(:JuMP); optimizer=something(optimizer, CBLS.Optimizer))
    end
    throw(ArgumentError("unknown Golomb modeler or formulation"))
end

# JuMP reports integer decisions as floating-point values. Require an exact
# conversion so a fractional assignment never silently selects a facility.
function _assignment_cost(p, W, D)
    return sum(W[Int(p[i]), Int(p[j])] * D[i, j] for i in axes(D, 1), j in axes(D, 2))
end

function _assignment_cost(p, W::AbstractMatrix{<:Integer}, D::AbstractMatrix{<:Integer})
    # Two machine integers fit in a widened product, but their sum may not.
    if eltype(W) <: Union{Int8, Int16, Int32, Int64} &&
       eltype(D) <: Union{Int8, Int16, Int32, Int64}
        total = zero(Int128)
        for j in axes(D, 2), i in axes(D, 1)
            term = Int128(W[Int(p[i]), Int(p[j])]) * D[i, j]
            total, overflow = Base.add_with_overflow(total, term)
            overflow && return _exact_assignment_cost(p, W, D)
        end
        return total
    end
    return _exact_assignment_cost(p, W, D)
end

function _exact_assignment_cost(p, W, D)
    return sum(big(W[Int(p[i]), Int(p[j])]) * D[i, j] for i in axes(D, 1), j in axes(D, 2))
end

function qap(n, W, D, ::Val{:JuMP})
    n isa Integer && n > 0 || throw(ArgumentError("n must be a positive integer"))
    size(W) == size(D) == (n, n) ||
        throw(DimensionMismatch("weights and distances must both be n × n matrices"))
    model = JuMP.Model(CBLS.Optimizer)
    @variable(model, 1 ≤ X[1:n] ≤ n, Int)
    @constraint(model, X in AllDifferent())
    cost = p -> _assignment_cost(p, W, D)
    @objective(model, Min, ScalarFunction(cost))
    return model, X
end

"""
    qap(n, weights, distances; modeler = :JuMP)

Return a JuMP model backed by CBLS and a vector of integer decisions `X`.
The permutation `X` assigns facility `X[i]` to location `i`. Both matrices
must have size `(n, n)`, with facilities indexing `weights` and locations
indexing `distances`.

Minimize the sum of `weights[X[i], X[j]] * distances[i, j]` over every
ordered pair of locations, including the diagonal. Neither matrix needs
to be symmetric. The objective retains both matrices by reference.
"""
qap(n, weights, distances; modeler = :JuMP) = qap(n, weights, distances, Val(modeler))

@testitem "Quadratic assignment evaluates a location-to-facility permutation" begin
    using JuMP

    weights = [1 2 3; 4 5 6; 7 8 9]
    distances = [2 3 5; 7 11 13; 17 19 23]
    model, x = qap(3, weights, distances)
    permutation = [2, 3, 1]
    set_lower_bound.(x, permutation)
    set_upper_bound.(x, permutation)
    set_optimizer_attribute(model, "iteration", 5)
    optimize!(model)
    @test has_values(model)
    @test value.(x) == permutation
    @test objective_sense(model) == JuMP.MOI.MIN_SENSE
    @test objective_value(model) == 408
    @test objective_function(model).f(value.(x)) == 408
    @test_throws InexactError objective_function(model).f([1.5, 2, 3])

    large = fill(typemax(Int64), 2, 2)
    wide, _ = qap(2, large, large)
    @test objective_function(wide).f([1, 2]) == 4 * big(typemax(Int64))^2
    @test_throws DimensionMismatch qap(2, weights, distances)
    @test_throws ArgumentError qap(0, zeros(0, 0), zeros(0, 0))
end

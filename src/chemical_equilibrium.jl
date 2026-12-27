function chemical_equilibrium(A, B, C, ::Val{:JuMP})
    model = JuMP.Model(CBLS.Optimizer)

    n = length(C)
    m = length(B)
    size(A) == (n, m) || throw(DimensionMismatch(
        "expected one row per compound and one column per element"))
    n > 0 && m > 0 || throw(ArgumentError("at least one compound and element are required"))

    # Add the number of moles per compound (continuous interval)
    @variable(model, 0 ≤ X[1:n] ≤ maximum(B))

    # mass_conservation function
    conserve = i -> (x ->
        begin
            δ = abs(sum(A[j, i] * x[j] for j in 1:n) - B[i])
            return δ ≤ 1.e-6 ? 0. : δ
        end
    )

    for i in 1:m
        @constraint(model, X in CBLS.Penalty(conserve(i)))
    end

    # computes the total energy freed by the reaction
    function free_energy(x)
        total = sum(x)
        # The limiting contribution of a species with zero moles is zero.
        return sum(1:n) do j
            amount = x[j]
            iszero(amount) && return 0.0
            fraction = amount / total
            # A positive subnormal amount can round to zero after division.
            log_fraction = iszero(fraction) ? log(amount) - log(total) : log(fraction)
            return amount * (C[j] + log_fraction)
        end
    end

    @objective(model, Min, ScalarFunction(free_energy))

    return model, X
end

"""
    chemical_equilibrium(atoms_compounds, elements_weights, standard_free_energy; modeler = :JuMP)

Return a JuMP model backed by CBLS and the vector of nonnegative compound
amounts `X`. Row `j` of `atoms_compounds` lists the atom counts of compound
`j`. Column `i` corresponds to the available amount `elements_weights[i]`.
Each elemental balance must hold within an absolute tolerance of `1e-6`.
The upper bound `maximum(elements_weights)` assumes each compound contains
at least one atom.

The model minimizes the ideal-mixture free energy, summing
`X[j] * (standard_free_energy[j] + log(X[j] / sum(X)))`. Zero amounts
contribute zero, including when all amounts vanish.

CBLS uses a heuristic search. Finding a feasible continuous assignment
can be difficult, so check `JuMP.has_values(model)` before reading results.
"""
function chemical_equilibrium(
    atoms_compounds,
    elements_weights,
    standard_free_energy;
    modeler = :JuMP,
)
    return chemical_equilibrium(
        atoms_compounds,
        elements_weights,
        standard_free_energy,
        Val(modeler)
    )
end

@testitem "Chemical equilibrium balances and mixture free energy" begin
    using JuMP

    function witness(A, B, C, amounts)
        model, x = chemical_equilibrium(A, B, C)
        set_lower_bound.(x, amounts)
        set_upper_bound.(x, amounts)
        set_optimizer_attribute(model, "iteration", 5)
        optimize!(model)
        return model, x
    end

    A = [1 0; 0 1; 1 1]
    model, x = witness(A, [2 3], [-1.0, 2.0, 4.0], [1.0, 2.0, 1.0])
    @test has_values(model)
    @test transpose(A) * value.(x) == [2.0, 3.0]
    @test objective_sense(model) == JuMP.MOI.MIN_SENSE
    @test objective_value(model) ≈ 7 - 6log(2)
    invalid, _ = witness(A, [2, 3], [-1.0, 2.0, 4.0], [1.0, 1.0, 1.0])
    @test !has_values(invalid)

    identity = [1 0; 0 1]
    empty_mix, _ = witness(identity, [0, 0], [1.0, 2.0], [0.0, 0.0])
    @test has_values(empty_mix)
    @test objective_value(empty_mix) == 0.0
    tiny, _ = chemical_equilibrium(identity, [2, 2], [0.0, 0.0])
    @test isfinite(objective_function(tiny).f([nextfloat(0.0), 2.0]))
    @test_throws DimensionMismatch chemical_equilibrium(A, [2, 3], [0.0, 1.0])
end

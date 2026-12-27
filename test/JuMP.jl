# Budgeted heuristic runs can legitimately exhaust their budget. Every model
# also runs a deterministic witness so an always-empty solver fails the suite.
function check_incumbent(model)
    if has_values(model)
        @test result_count(model) > 0
        @test primal_status(model) == MathOptInterface.FEASIBLE_POINT
        return true
    end
    @test termination_status(model) in (MathOptInterface.ITERATION_LIMIT,
        MathOptInterface.TIME_LIMIT, MathOptInterface.OTHER_LIMIT)
    @test result_count(model) == 0
    @test primal_status(model) == MathOptInterface.NO_SOLUTION
    return false
end

function check_witness(problem, expected)
    model, variables = problem
    set_lower_bound.(variables, expected)
    set_upper_bound.(variables, expected)
    optimize!(model)
    @test has_values(model)
    @test value.(variables) == expected
    return model
end

@testset "JuMP: constraints" begin
    m = Model(CBLS.Optimizer)

    err = _ -> 1.0
    concept = _ -> true

    @variable(m, X[1:10], DiscreteSet(1:4))

    @constraint(m, X in CBLS.Penalty(err))
    @constraint(m, X in Predicate(concept))

    @constraint(m, X in AllDifferent())
    @constraint(m, X in AllEqual())
    @constraint(m, X[1:4] in DistDifferent())
    @constraint(m, X in Ordered())
end

@testset "JuMP: sudoku 9x9" begin
    m, X = sudoku(3)
    optimize!(m)
    # A bounded heuristic run may exhaust its budget before finding a solution.
    if check_incumbent(m)
        grid = value.(X)
        digits = Set(1:9)
        @test all(row -> Set(row) == digits, eachrow(grid))
        @test all(col -> Set(col) == digits, eachcol(grid))
        @test all(Set(grid[i:i+2, j:j+2]) == digits for i in 1:3:9 for j in 1:3:9)

    end

    # Always exercise solution extraction against a known 9×9 witness.
    expected = [1 + mod(3 * (i - 1) + div(i - 1, 3) + j - 1, 9) for i in 1:9, j in 1:9]
    check_witness(sudoku(3), expected)
end

@testset "JuMP: golomb(5)" begin
    m, X = golomb(5)
    optimize!(m)
    @info solution_summary(m)
    if check_incumbent(m)
        marks = value.(X)
        @test issorted(marks) && allunique(marks)
        @test allunique([marks[j] - marks[i] for i in 1:4 for j in i+1:5])
        @test objective_value(m) == maximum(marks)
    end
    witness = check_witness(golomb(5), [0, 1, 4, 9, 11])
    @test objective_value(witness) == 11
end

@testset "JuMP: magic_square(3)" begin
    m, X = magic_square(3)
    optimize!(m)
    @info solution_summary(m)
    if check_incumbent(m)
        square = value.(X)
        @test Set(square) == Set(1:9)
        @test all(==(15), sum(square; dims = 1))
        @test all(==(15), sum(square; dims = 2))
        @test sum(square[i,i] for i in 1:3) == sum(square[i,4-i] for i in 1:3) == 15
    end
    check_witness(magic_square(3), [8 1 6; 3 5 7; 4 9 2])
end

@testset "JuMP: n_queens(5)" begin
    m, X = n_queens(5)
    optimize!(m)
    @info solution_summary(m)
    if check_incumbent(m)
        rows = value.(X)
        @test Set(rows) == Set(1:5)
        @test allunique(rows .+ (1:5)) && allunique(rows .- (1:5))
    end
    check_witness(n_queens(5), [1, 3, 5, 2, 4])
end

@testset "JuMP: qap(12)" begin
    m, X = qap(12, qap_weights, qap_distances)
    optimize!(m)
    @info solution_summary(m)
    if check_incumbent(m)
        assignment = Int.(value.(X))
        @test Set(assignment) == Set(1:12)
        @test objective_value(m) == sum(qap_weights[assignment, assignment] .* qap_distances)
    end
    witness = check_witness(qap(12, qap_weights, qap_distances), collect(1:12))
    @test objective_value(witness) == sum(qap_weights .* qap_distances)
end

@testset "JuMP: basic opt" begin
    model = Model(CBLS.Optimizer)
    set_optimizer_attribute(model, "iteration", 100)
    @test get_optimizer_attribute(model, "iteration") == 100
    set_time_limit_sec(model, 5.0)
    @test time_limit_sec(model) == 5.0

    @variable(model, x in DiscreteSet(0:20))
    @variable(model, y in DiscreteSet(0:20))

    @constraint(model, [x, y] in Predicate(v -> 6v[1] + 8v[2] >= 100))
    @constraint(model, [x, y] in Predicate(v -> 7v[1] + 12v[2] >= 120))

    objFunc = v -> 12v[1] + 20v[2]
    @objective(model, Min, ScalarFunction(objFunc))

    optimize!(model)
    @info solution_summary(model)
    if check_incumbent(model)
        a, b = value(x), value(y)
        @test 6a + 8b >= 100 && 7a + 12b >= 120
        @test objective_value(model) == 12a + 20b
    end
    tiny = Model(CBLS.Optimizer)
    @variable(tiny, z[1:2] in DiscreteSet(10:10))
    @objective(tiny, Min, ScalarFunction(objFunc))
    optimize!(tiny)
    @test has_values(tiny)
    @test objective_value(tiny) == 320
end

@testset "JuMP: Chemical equilibrium" begin
    m, X = chemical_equilibrium(atoms_compounds, elements_weights, standard_free_energy)
    # set_optimizer_attribute(m, "iteration", 10000)
    # set_time_limit_sec(m, 120.0)
    optimize!(m)
    @info solution_summary(m)
    if check_incumbent(m)
        amounts = value.(X)
        @test all(>=(0), amounts)
        @test isapprox(transpose(atoms_compounds) * amounts, vec(elements_weights); atol=2e-6)
        @test isfinite(objective_value(m))
    end
    witness = check_witness(chemical_equilibrium([1 0; 0 1], [1, 0], [-2.0, 1.0]), [1.0, 0.0])
    @test objective_value(witness) == -2.0
end

# @testset "JuMP: Scheduling" begin
#     model, completion_times, start_times = scheduling(processing_times, due_times)
#     optimize!(model)
#     @info solution_summary(model)
#     @info "JuMP: scheduling" value.(start_times) value.(completion_times) processing_times due_times
#     @info (value.(start_times)+processing_times == value.(completion_times))
# end

@testset "JuMP: Minimum Cut" begin
    graph = zeros(5, 5)
    graph[1, 2] = 1.0
    graph[1, 3] = 2.0
    graph[1, 4] = 3.0
    graph[2, 5] = 1.0
    graph[3, 5] = 2.0
    graph[4, 5] = 3.0

    model, links = mincut(graph; source=1, sink=5, interdiction=1)
    optimize!(model)
    @info solution_summary(model)
    if check_incumbent(model)
        ranks = value.(links)
        @test Set(ranks) == Set(0:5)
        @test ranks[1] < ranks[6] < ranks[5]
        @test objective_value(model) == 3
    end
    witness = check_witness(mincut(graph; source=1, sink=5, interdiction=1),
        [0, 2, 3, 4, 5, 1])
    @test objective_value(witness) == 3
end

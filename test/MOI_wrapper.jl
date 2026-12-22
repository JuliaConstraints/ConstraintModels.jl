const MOI = MathOptInterface
const VI = MOI.VariableIndex

@testset "MOI: examples" begin
    m1 = CBLS.Optimizer()
    MOI.add_variable(m1)
    MOI.add_constraint(m1, VI(1), CBLS.DiscreteSet([1, 2, 3]))

    m2 = CBLS.Optimizer()
    MOI.add_constrained_variable(m2, CBLS.DiscreteSet([1, 2, 3]))
end

@testset "Native Sudoku models preserve the same 4×4 givens" begin
    start = [1 0 3 4; 3 4 0 2; 2 1 4 0; 0 3 2 1]
    expected = [1 2 3 4; 3 4 1 2; 2 1 4 3; 4 3 2 1]
    function check_grid(grid)
        @test grid == expected
        @test all(iszero(start[i]) || start[i] == grid[i] for i in eachindex(start))
        digits = Set(1:4)
        @test all(row -> Set(row) == digits, eachrow(grid))
        @test all(col -> Set(col) == digits, eachcol(grid))
        @test all(Set(grid[i:i+1, j:j+1]) == digits for i in (1, 3), j in (1, 3))
    end

    for modeler in (:raw, :MOI, :JuMP)
        @test_throws DimensionMismatch sudoku(2; start=zeros(Int, 2, 8), modeler)
        @test_throws ArgumentError sudoku(2; start=fill(1.5, 4, 4), modeler)
    end

    # Bound iterations rather than wall time so cold compilation cannot end the search.
    options = Options(; iteration=10_000, time_limit=Inf, progress_mode=:none,
        use_progress_meter=false, log_to_file=false)
    raw = solver(sudoku(2; start, modeler=:raw); options)
    solve!(raw)
    @test best_value(raw) == 0
    check_grid(ConstraintModels.SudokuInstance(solution(raw)))

    opt = sudoku(2; start, modeler=:MOI)
    @test opt isa CBLS.Optimizer
    vars = MOI.get(opt, MOI.ListOfVariableIndices())
    @test length(vars) == 16
    @test MOI.get(opt, MOI.NumberOfConstraints{MOI.VectorOfVariables, CBLS.MOIAllDifferent{Int}}()) == 12
    for (i, var) in enumerate(vars)
        ci = MOI.ConstraintIndex{VI, CBLS.DiscreteSet{Int}}(var.value)
        domain = MOI.get(opt, MOI.ConstraintSet(), ci).values
        @test Set(domain) == (iszero(start[i]) ? Set(1:4) : Set([start[i]]))
    end
    MOI.set(opt, MOI.Silent(), true)
    MOI.set(opt, MOI.TimeLimitSec(), nothing)
    MOI.set(opt, MOI.RawOptimizerAttribute("iteration"), 10_000)
    MOI.optimize!(opt)
    @test MOI.get(opt, MOI.PrimalStatus()) == MOI.FEASIBLE_POINT
    check_grid(reshape(MOI.get(opt, MOI.VariablePrimal(), vars), 4, 4))

    model, grid = sudoku(2; start, modeler=:JuMP)
    set_silent(model)
    set_optimizer_attribute(model, "iteration", 10_000)
    set_time_limit_sec(model, Inf)
    optimize!(model)
    @test primal_status(model) == MOI.FEASIBLE_POINT
    check_grid(value.(grid))
end

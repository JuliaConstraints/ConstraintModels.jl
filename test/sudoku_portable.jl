@testitem "Portable Sudoku checks givens, rows, columns, and boxes" begin
    using Test
    using ConstraintModels, JuMP
    import HiGHS
    import MathOptInterface as MOI

    givens = [
        1 0 0 4
        0 4 1 0
        0 1 4 0
        4 0 0 1
    ]
    function valid_grid(grid, givens)
        digits = Set(1:4)
        rows_valid = all(row -> Set(row) == digits, eachrow(grid))
        columns_valid = all(column -> Set(column) == digits, eachcol(grid))
        boxes_valid = all(Set(grid[i:i+1, j:j+1]) == digits for i in (1, 3) for j in (1, 3))
        givens_valid = all(iszero(givens[i]) || givens[i] == grid[i] for i in eachindex(grid, givens))
        return rows_valid && columns_valid && boxes_valid && givens_valid
    end

    model, grid = sudoku(2; start=givens, formulation=:portable, optimizer=HiGHS.Optimizer)
    set_silent(model)
    optimize!(model)
    @test termination_status(model) == MOI.OPTIMAL
    values = value.(grid)
    @test all(isinteger, values)
    @test valid_grid(round.(Int, values), givens)

    conflict = zeros(Int, 4, 4)
    conflict[1, 1] = conflict[2, 2] = 1
    impossible, _ = sudoku(2; start=conflict, formulation=:portable, optimizer=HiGHS.Optimizer)
    set_silent(impossible)
    optimize!(impossible)
    @test termination_status(impossible) == MOI.INFEASIBLE

    unattached, grid = sudoku(1; formulation=:portable)
    @test num_variables(unattached) == 1 && size(grid) == (1, 1)
    native, native_grid = sudoku(2; start=givens)
    @test num_variables(native) == 16 && eltype(native_grid) == VariableRef
    @test_throws DimensionMismatch sudoku(2; start=zeros(Int, 3, 3), formulation=:portable)
    @test_throws ArgumentError sudoku(0; formulation=:portable)
end

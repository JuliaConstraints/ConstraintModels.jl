function sudoku(n, start, ::Val{:raw})
    N = n^2
    d = domain(1:N)

    m = model(; kind=:sudoku)

    # Add variables
    if isnothing(start)
        foreach(_ -> variable!(m, d), 1:(N^2))
    else
        foreach(((x, v),) -> variable!(m, 1 ≤ v ≤ N ? domain(Int(v)) : d), pairs(start))
    end


    e = (x; kargs...) -> Constraints.penalty_f(USUAL_CONSTRAINTS[:all_different])(x; kargs...)

    # Add constraints: line, columns; blocks
    foreach(i -> constraint!(m, e, (i*N+1):((i+1)*N)), 0:(N-1))
    foreach(i -> constraint!(m, e, [j * N + i for j in 0:(N-1)]), 1:N)

    for i in 0:(n-1)
        for j in 0:(n-1)
            vars = Vector{Int}()
            for k in 1:n
                for l in 0:(n-1)
                    push!(vars, (j * n + l) * N + i * n + k)
                end
            end
            constraint!(m, e, vars)
        end
    end

    return m
end

function sudoku(n, start, ::Val{:MOI})
    N = n^2
    m = CBLS.Optimizer()
    grid = reshape(MOI.add_variables(m, N^2), N, N)
    for k in eachindex(grid)
        digit = isnothing(start) ? 0 : start[k]
        set = 1 <= digit <= N ? CBLS.DiscreteSet([Int(digit)]) : CBLS.DiscreteSet(1:N)
        MOI.add_constraint(m, grid[k], set)
    end

    distinct(cells) = MOI.add_constraint(m, MOI.VectorOfVariables(vec(cells)),
        CBLS.MOIAllDifferent(Int[], N))
    for i in 1:N
        distinct(grid[i, :])
        distinct(grid[:, i])
    end
    for i in 1:n:N, j in 1:n:N
        distinct(grid[i:i+n-1, j:j+n-1])
    end
    return m
end

function sudoku(n, start, ::Val{:JuMP}; optimizer=CBLS.Optimizer)
    N = n^2
    m = JuMP.Model(optimizer)

    @variable(m, 1 ≤ X[1:N, 1:N] ≤ N, Int)
    if !isnothing(start)
        for i in 1:N, j in 1:N
            v_ij = start[i, j]
            if 1 ≤ v_ij ≤ N
                @constraint(m, X[i, j] == v_ij)
            end
        end
    end

    for i in 1:N
        @constraint(m, X[i, :] in AllDifferent()) # rows
        @constraint(m, X[:, i] in AllDifferent()) # columns
    end
    for i in 0:(n-1), j in 0:(n-1)
        @constraint(m, vec(X[(i*n+1):(n*(i+1)), (j*n+1):(n*(j+1))]) in AllDifferent()) # blocks
    end
    return m, X
end

function _sudoku_width(n, start, modeler)
    n isa Integer && !(n isa Bool) && 1 <= n <= isqrt(typemax(Int)) ||
        throw(ArgumentError("Sudoku requires a positive integer block width"))
    n = Int(n)
    N = n^2
    if start !== nothing
        # The raw API also accepts a vector in variable order.
        flat = modeler === :raw && start isa AbstractVector && length(start) == N^2
        flat || (start isa AbstractMatrix && size(start) == (N, N)) ||
            throw(DimensionMismatch("Sudoku givens must be an $(N)×$(N) matrix"))
        Base.require_one_based_indexing(start)
        for digit in start
            1 <= digit <= N && !isinteger(digit) &&
                throw(ArgumentError("Sudoku givens in range must be integers"))
        end
    end
    return n
end

function _portable_sudoku(n, start, optimizer)
    N = n^2
    m = isnothing(optimizer) ? JuMP.Model() : JuMP.Model(optimizer)
    @variable(m, assigned[1:N, 1:N, 1:N], Bin)
    @constraint(m, [i in 1:N, j in 1:N], sum(assigned[i, j, digit] for digit in 1:N) == 1)
    @constraint(m, [i in 1:N, digit in 1:N], sum(assigned[i, j, digit] for j in 1:N) == 1)
    @constraint(m, [j in 1:N, digit in 1:N], sum(assigned[i, j, digit] for i in 1:N) == 1)
    @constraint(m, [a in 0:(n - 1), b in 0:(n - 1), digit in 1:N],
        sum(assigned[a * n + i, b * n + j, digit] for i in 1:n for j in 1:n) == 1)
    if start !== nothing
        for i in 1:N, j in 1:N
            digit = start[i, j]
            1 <= digit <= N || continue
            @constraint(m, assigned[i, j, Int(digit)] == 1)
        end
    end
    @expression(m, X[i in 1:N, j in 1:N], sum(digit * assigned[i, j, digit] for digit in 1:N))
    return m, X
end

"""
    sudoku(n; start=nothing, modeler=:JuMP, formulation=:native, optimizer=nothing)

Create a Sudoku with digits `1:n²` and optional givens. The default JuMP
formulation uses CBLS constraint sets. Select `formulation=:portable` for a
JuMP model with binary assignments and affine constraints. Its returned grid
contains expressions for the chosen digits and can be read with `value.(grid)`.
The portable model can be built without an optimizer. The `modeler` argument
also accepts `:raw` for a LocalSearchSolvers model and `:MOI` for a CBLS optimizer.
Both return only the model. Variables follow Julia's column-major order, so
reshape their values to `(n^2, n^2)` to recover the grid. A given in `1:n²`
fixes that cell. Zero and other out-of-range values denote empty cells.

```julia
# Construct a JuMP model `m` and its associated matrix `grid` for sudoku 9×9
m, grid = sudoku(3)

# Same with a starting instance
instance = [
    9  3  0  0  0  0  0  4  0
    0  0  0  0  4  2  0  9  0
    8  0  0  1  9  6  7  0  0
    0  0  0  4  7  0  0  0  0
    0  2  0  0  0  0  0  6  0
    0  0  0  0  2  3  0  0  0
    0  0  8  5  3  1  0  0  2
    0  9  0  2  8  0  0  0  0
    0  7  0  0  0  0  0  5  3
]
m, grid = sudoku(3, start = instance)

# Run the solver
optimize!(m)

# Retrieve and display the values
solution = value.(grid)
display_sudoku(solution, Val(:sudoku))
```
"""
function sudoku(n; start=nothing, modeler=:JuMP, formulation=:native, optimizer=nothing)
    n = _sudoku_width(n, start, modeler)
    if modeler === :JuMP && formulation === :portable
        return _portable_sudoku(n, start, optimizer)
    elseif modeler === :JuMP && formulation === :native
        return sudoku(n, start, Val(:JuMP); optimizer=something(optimizer, CBLS.Optimizer))
    elseif modeler in (:raw, :MOI) && formulation === :native && isnothing(optimizer)
        return sudoku(n, start, Val(modeler))
    end
    throw(ArgumentError("unknown or incompatible Sudoku modeler, formulation, or optimizer"))
end

@doc raw"""
```julia
mutable struct SudokuInstance{T <: Integer} <: AbstractMatrix{T}
```
A `struct` for SudokuInstances, which is a subtype of `AbstractMatrix`.
---
```julia
SudokuInstance(A::AbstractMatrix{T})
SudokuInstance(::Type{T}, n::Int) # fill in blank sudoku of type T
SudokuInstance(n::Int) # fill in blank sudoku of type Int
SudokuInstance(::Type{T}) # fill in "standard" 9×9 sudoku of type T
SudokuInstance() # fill in "standard" 9×9 sudoku of type Int
SudokuInstance(n::Int, P::Pair{Tuple{Int, Int}, T}...) where {T <: Integer} # construct a sudoku given pairs of coordinates and values
SudokuInstance(P::Pair{Tuple{Int, Int}, T}...) # again, default to 9×9 sudoku, constructing given pairs
```
Constructor functions for the `SudokuInstance` `struct`.
"""
mutable struct SudokuInstance{T<:Integer} <: AbstractMatrix{T}
    A::AbstractMatrix{T} where {T<:Integer}

    function SudokuInstance(A::AbstractMatrix{T}) where {T<:Integer}
        size(A, 1) == size(A, 2) || throw(error("Sodokus must be square; received matrix of size $(size(A, 1))×$(size(A, 2))."))
        isequal(sqrt(size(A, 1)), isqrt(size(A, 1))) || throw(error("SudokuInstances must be able to split into equal boxes (e.g., a 9×9 SudokuInstance has three 3×3 squares).  Size given is $(size(A, 1))×$(size(A, 2))."))
        new{T}(A)
    end
    # # fill in blank sudoku if needed
    # SudokuInstance(::Type{T}, n::Int) where {T <: Integer} = new{T}(fill(zero(T), n, n))
    # SudokuInstance(n::Int) = new{Int}(SudokuInstance(Int, n))
    # # Use "standard" 9×9 if no size provided
    # SudokuInstance(::Type{T}) where {T <: Integer} = new{T}(SudokuInstance(T, 9))
    # SudokuInstance() = new{Int}(SudokuInstance(9))
    # # Construct a sudoku given coordinates and values
    # function SudokuInstance(n::Int, P::Pair{Tuple{Int,Int},T}...) where {T <: Integer}
    #     A = zeros(T, n, n)
    #     for (i, v) in P
    #         A[i...] = v
    #     end
    #     new{T}(A)
    # end
    # # again, default to 9×9
    # SudokuInstance(P::Pair{Tuple{Int,Int},T}...) where {T <: Integer} = new{T}(SudokuInstance(9, P...))
end

"""
    SudokuInstance(X::Dictionary)

Construct a `SudokuInstance` with the values `X` of a solver as input.
"""
function SudokuInstance(X::Dictionary)
    n = isqrt(length(X))
    A = zeros(Int, n, n)
    for k in eachindex(A)
        A[k] = X[k]
    end
    return SudokuInstance(A)
end

SudokuInstance(X::Matrix{Float64}) = SudokuInstance(map(Int, X))
# # abstract array interface for SudokuInstance struct
"""
    Base.size(S::SudokuInstance)

Extends `Base.size` for `SudokuInstance`.
"""
Base.size(S::SudokuInstance) = size(S.A)

"""
    Base.getindex(S::SudokuInstance, i::Int)
    Base.getindex(S::SudokuInstance, I::Vararg{Int,N}) where {N}

Extends `Base.getindex` for `SudokuInstance`.
"""
# Base.getindex(S::SudokuInstance, i::Int) = getindex(S.A, i)
Base.getindex(S::SudokuInstance, I::Vararg{Int,N}) where {N} = getindex(S.A, I...)

"""
    Base.setindex!(S::SudokuInstance, v, i::Int)
    Base.setindex!(S::SudokuInstance, v, I::Vararg{Int,N})

Extends `Base.setindex!` for `SudokuInstance`.
"""
# Base.setindex!(S::SudokuInstance, v, i) = setindex!(S.A, v, i)
# Base.setindex!(S::SudokuInstance, v, I::Vararg) = setindex!(S.A, v, I...)

const _rules = Dict(
    :up_right_corner => '┐',
    :up_left_corner => '┌',
    :bottom_left_corner => '└',
    :bottom_right_corner => '┘',
    :up_intersection => '┬',
    :left_intersection => '├',
    :right_intersection => '┤',
    :middle_intersection => '┼',
    :bottom_intersection => '┴',
    :column => '│',
    :row => '─',
    :blank => '⋅',  # this is the character used for 0s in a SudokuInstance puzzle
)

"""
    _format_val(a)

Format an integer `a` into a string for SudokuInstance.
"""
_format_val(a) = iszero(a) ? _rules[:blank] : string(a)

"""
    _format_line_segment(r, col_pos, M)

Format line segment of a sudoku grid.
"""
function _format_line_segment(r, col_pos, M)
    sep_length = length(r)

    line = string()
    for k in axes(r, 1)
        n_spaces = 1
        Δ = maximum((ndigits(i) for i in M[:, (col_pos*sep_length)+k])) - ndigits(r[k])
        if Δ ≥ 0
            n_spaces = Δ + 1
        end
        line *= repeat(' ', n_spaces) * _format_val(r[k])
    end

    return line * ' ' * _rules[:column]
end

"""
    _format_line(r, M)

Format line of a sudoku grid.
"""
function _format_line(r, M)
    sep_length = isqrt(length(r))

    line = _rules[:column]
    for i in 1:sep_length
        abs_sep_pos = sep_length * i
        line *= _format_line_segment(r[(abs_sep_pos-sep_length+1):abs_sep_pos], i - 1, M)
    end

    return line
end

"""
    _get_sep_line(s, pos_row, M)

Return a line separator.
"""
function _get_sep_line(s, pos_row, M)
    sep_length = isqrt(s)

    # deal with left-most edges
    sep_line = string()
    if pos_row == 1
        sep_line *= _rules[:up_left_corner]
    elseif mod(pos_row, sep_length) == 0
        if pos_row == s
            sep_line *= _rules[:bottom_left_corner]
        else
            sep_line *= _rules[:left_intersection]
        end
    end

    # rest of row seperator; TODO: make less convoluted.  ATM it works, but I think it can be simplified.
    for pos_col in 1:s
        sep_line *= repeat(_rules[:row], maximum((ndigits(i) for i in M[:, pos_col])) + 1)
        if mod(pos_col, sep_length) == 0
            sep_line *= _rules[:row]
            if pos_col == s
                if pos_row == 1
                    sep_line *= _rules[:up_right_corner]
                elseif pos_row == s
                    sep_line *= _rules[:bottom_right_corner]
                else
                    sep_line *= _rules[:right_intersection]
                end
            elseif pos_row == 1
                sep_line *= _rules[:up_intersection]
            elseif pos_row == s
                sep_line *= _rules[:bottom_intersection]
            else
                sep_line *= _rules[:middle_intersection]
            end
        end
    end

    return sep_line
end

@doc raw"""
```julia
display_sudoku(io::IO, S::SudokuInstance)
display_sudoku(S::SudokuInstance) # default to stdout
```
Displays an ``n\times n`` SudokuInstance.
"""
function display_sudoku(io::IO, S::SudokuInstance)
    sep_length = isqrt(size(S, 1))
    max_n_digits = maximum((ndigits(i) for i in S))

    println(io, _get_sep_line(size(S, 1), 1, S))
    for (i, r) in enumerate(eachrow(S))
        println(io, _format_line(r, S))
        if iszero(mod(i, sep_length))
            println(io, _get_sep_line(size(S, 1), i, S))
        end
    end

    return nothing
end

"""
    display_sudoku(S::SudokuInstance)

Display a `SudokuInstance` to `stdout`.
"""
display_sudoku(S::SudokuInstance) = display_sudoku(stdout, S)

"""
    display_sudoku(X::Dictionary)

Display a sudoku configuration from a `Dictionary` of solver values.
"""
display_sudoku(X::Dictionary) = display_sudoku(SudokuInstance(X))

"""
    display_sudoku(X, Val(:sudoku))

Display a sudoku configuration given as a matrix or a `Dictionary` of solver
values. `Val(:sudoku)` selects the Sudoku rendering.
"""
display_sudoku(X::Union{AbstractMatrix,Dictionary}, ::Val{:sudoku}) = display_sudoku(SudokuInstance(X))

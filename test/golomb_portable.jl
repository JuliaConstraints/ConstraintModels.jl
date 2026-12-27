@testitem "Portable Golomb ruler agrees with exhaustive distances" begin
    using Test
    using ConstraintModels, JuMP
    import HiGHS
    import MathOptInterface as MOI

    function valid_ruler(marks)
        first(marks) == 0 && all(>(0), diff(collect(marks))) || return false
        distances = [marks[j] - marks[i] for i in eachindex(marks) for j in i+1:length(marks)]
        return allunique(distances)
    end
    rulers = [(0, a, b, c) for a in 1:6 for b in a+1:6 for c in b+1:6]
    optimum = minimum(last, filter(valid_ruler, rulers))
    @test optimum == 6

    model, marks = golomb(4, 6; formulation=:portable, optimizer=HiGHS.Optimizer)
    set_silent(model)
    optimize!(model)
    @test termination_status(model) == MOI.OPTIMAL
    @test objective_value(model) == optimum
    @test valid_ruler(round.(Int, value.(marks)))

    infeasible, _ = golomb(4, optimum - 1; formulation=:portable, optimizer=HiGHS.Optimizer)
    set_silent(infeasible)
    optimize!(infeasible)
    @test termination_status(infeasible) == MOI.INFEASIBLE

    unattached, _ = golomb(1, 0; formulation=:portable)
    @test num_variables(unattached) == 1
    @test_throws ArgumentError golomb(0, 0; formulation=:portable)

    native, native_marks = golomb(3, 3)
    set_silent(native)
    set_optimizer_attribute(native, "threads", 1)
    set_optimizer_attribute(native, "iteration", 2048)
    set_time_limit_sec(native, 10.0)
    optimize!(native)
    @test has_values(native)
    returned = value.(native_marks)
    @test all(isinteger, returned) && all(mark -> 0 <= mark <= 3, returned)
    witness = round.(Int, returned)
    @test valid_ruler(witness .- first(witness))
end

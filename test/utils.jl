
CO2 = ResourceEmit("CO2", 1.0)
Power = ResourceCarrier("Power", 0.0)

TEST_ATOL = 1e-6
OPTIMIZER = optimizer_with_attributes(HiGHS.Optimizer, MOI.Silent() => true)

⪆(x, y) = x > y || isapprox(x, y; atol = TEST_ATOL)
⪅(x, y) = x < y || isapprox(x, y; atol = TEST_ATOL)

"""
    element_optimize(el_mod_fun::Function, el_test_fun::Function; kwargs...)

Create the model through `el_mod_fun`, optimize it, test the optimization status and run
the standard tests from `el_test_fun`.

The `kwargs` are directly forwarded to `el_mod_fun`.
"""
function element_optimize(el_mod_fun::Function, el_test_fun::Function; kwargs...)
    m, case, modeltype = el_mod_fun(; kwargs...)
    set_optimizer(m, OPTIMIZER)
    optimize!(m)

    @test termination_status(m) == MOI.OPTIMAL
    el_test_fun(m, case)
    return m, case, modeltype
end

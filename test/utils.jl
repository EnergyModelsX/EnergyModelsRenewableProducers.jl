
CO2 = ResourceEmit("CO2", 1.0)
Power = ResourceCarrier("Power", 0.0)

TEST_ATOL = 1e-6
ROUND_DIGITS = 8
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

# Dedicated subtype of `AbstractNonDisRES` for the check tests, as it only uses the default
# checks of the abstract type
struct TestNonDisRES <: EMRP.AbstractNonDisRES
    id::Any
    cap::TimeProfile
    profile::TimeProfile
    opex_var::TimeProfile
    opex_fixed::TimeProfile
    output::Dict{<:Resource,<:Real}
    data::Vector{<:ExtensionData}
end

function small_graph(; source = nothing, sink = nothing, ops = SimpleTimes(24, 2))

    products = [Power, CO2]
    # Creation of the source and sink module as well as the arrays used for nodes and links
    if isnothing(source)
        source = RefSource(
            2,
            FixedProfile(20),
            FixedProfile(30),
            FixedProfile(10),
            Dict(Power => 1),
        )
    end
    if isnothing(sink)
        sink = RefSink(
            3,
            FixedProfile(20),
            Dict(:surplus => FixedProfile(0), :deficit => FixedProfile(1e6)),
            Dict(Power => 1),
        )
    end

    nodes = [GenAvailability(1, products), source, sink]
    links = [
        Direct(21, nodes[2], nodes[1], Linear())
        Direct(13, nodes[1], nodes[3], Linear())
    ]

    # Creation of the time structure and the used global data
    T = TwoLevel(4, 1, ops)
    modeltype = OperationalModel(
        Dict(CO2 => StrategicProfile([450, 400, 350, 300])),
        Dict(CO2 => FixedProfile(0)),
        CO2,
    )

    # Input data structure
    case = Case(T, products, [nodes, links], [[get_nodes, get_links]])
    return case, modeltype
end

function general_tests(m)
    # Check if the solution is optimal.
    @testset "optimal solution" begin
        @test termination_status(m) == MOI.OPTIMAL

        if termination_status(m) != MOI.OPTIMAL
            @show termination_status(m)
        end
    end
end

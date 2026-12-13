# Declare all resources of the case
power = ResourceCarrier("Power", 0.0)
co2 = ResourceEmit("CO₂", 1.0)

# Dedicated subtype of `AbstractNonDisRES` that only uses its default checks
struct TestNonDisRES <: EMRP.AbstractNonDisRES
    id::Any
    cap::TimeProfile
    profile::TimeProfile
    opex_var::TimeProfile
    opex_fixed::TimeProfile
    output::Dict{<:Resource,<:Real}
    data::Vector{<:ExtensionData}
end

# Declare the tested types of `AbstractNonDisRES`
ndr_types = [NonDisRES, TestNonDisRES]

"""
    ndr_case(; kwargs...)

Create the `Case` and `modeltype` for the `AbstractNonDisRES` tests.

The non-dispatchable source and a backup source with limited capacity supply a demand
that varies in the operational periods and between the strategic periods. The profile
exceeds the demand in some periods, in which the source curtails, and is below it in
others, in which the source runs at the profile. The remaining demand is supplied by the
more expensive backup source and, above its capacity, by the deficit of the sink.
"""
function ndr_case(;
    ndr_type = NonDisRES,
    𝒯 = TwoLevel([2, 3], SimpleTimes([1, 2, 1]); op_per_strat = 4),
    cap = FixedProfile(10),
    profile = StrategicProfile([
        OperationalProfile([0.9, 0.4, 0.6]),
        OperationalProfile([0.3, 0.8, 0.5]),
    ]),
    opex_fixed = FixedProfile(2),
    output = Dict(power => 1),
    data = ExtensionData[],
    modeltype = OperationalModel(
        Dict(co2 => FixedProfile(100)),
        Dict(co2 => FixedProfile(0)),
        co2,
    ),
)
    𝒫 = [power, co2]
    demand = StrategicProfile([
        OperationalProfile([6, 6, 3]),
        OperationalProfile([6, 5, 4]),
    ])
    𝒩 = [
        ndr_type("wind", cap, profile, FixedProfile(10), opex_fixed, output, data),
        RefSource(
            "backup",
            FixedProfile(2),
            FixedProfile(25),
            FixedProfile(0),
            Dict(power => 1),
        ),
        RefSink(
            "demand",
            demand,
            Dict(:surplus => FixedProfile(0), :deficit => FixedProfile(40)),
            Dict(power => 1),
        ),
    ]
    ℒ = [
        Direct("wind-demand", 𝒩[1], 𝒩[3]),
        Direct("backup-demand", 𝒩[2], 𝒩[3]),
    ]
    return Case(𝒯, 𝒫, [𝒩, ℒ]), modeltype
end

function ndr_model(; kwargs...)
    case, modeltype = ndr_case(; kwargs...)
    m = create_model(case, modeltype)
    return m, case, modeltype
end

# Test that the fields of an `AbstractNonDisRES` are correctly checked
# - EMB.check_node_default(n::AbstractNonDisRES, 𝒯::TimeStructure, modeltype::EnergyModel, check_timeprofiles::Bool)
@testset "Check functions" begin
    # Set the global to true to suppress the error message
    EMB.TEST_ENV = true

    # Test that the output is checked for every type (own copy of the default check of a
    # `Source`)
    output = Dict(power => -0.9)
    for ndr_type ∈ ndr_types
        @test_throws AssertionError ndr_model(; ndr_type, output)
    end

    # Test that the capacity is checked, also in a later strategic period
    @test_throws AssertionError ndr_model(; cap = StrategicProfile([10, -8]))

    # Test that the fixed OPEX is checked (own copy of the default check of a `Source`)
    @test_throws AssertionError ndr_model(; opex_fixed = FixedProfile(-5))

    # Test that the profile is checked at both ends of its range, also in a later
    # strategic period
    profile = StrategicProfile([0.5, -0.5])
    @test_throws AssertionError ndr_model(; profile)
    profile = StrategicProfile([0.5, 1.5])
    @test_throws AssertionError ndr_model(; profile)

    # Set the global to false to allow for error messages again
    EMB.TEST_ENV = false
end

# Test that the utility functions of an `AbstractNonDisRES` return the correct values
@testset "Utility functions" begin
    𝒯 = TwoLevel(2, 1, SimpleTimes(3, 1))
    𝒯ᴵⁿᵛ = strategic_periods(𝒯)
    cap = FixedProfile(10)
    profile = StrategicProfile([
        OperationalProfile([0.2, 0.5, 0.8]),
        OperationalProfile([0.6, 0.4, 0.1]),
    ])
    op_var = OperationalProfile([4, 5, 6])
    op_fix = StrategicProfile([2, 3])
    output = Dict(power => 0.9)
    data = ExtensionData[SingleInvData(
        FixedProfile(75),
        FixedProfile(20),
        ContinuousInvestment(FixedProfile(0), FixedProfile(20)),
    )]

    @testset "Identification functions" begin
        nodes = [
            ndr_type("wind", cap, profile, op_var, op_fix, output, data) for
            ndr_type ∈ ndr_types
        ]

        # Functions of EnergyModelsBase
        @test all(has_output(n) for n ∈ nodes)
        @test all(!has_input(n) for n ∈ nodes)
        @test all(has_capacity(n) for n ∈ nodes)
        @test all(has_opex(n) for n ∈ nodes)
        @test all(!has_emissions(n) for n ∈ nodes)
    end

    @testset "Extraction functions" begin
        nodes = [NonDisRES("wind", cap, profile, op_var, op_fix, output, data)]

        @testset "$(nameof(typeof(n)))" for n ∈ nodes
            # Functions of EnergyModelsBase
            @test capacity(n) == cap
            @test all(capacity(n, t) == cap[t] for t ∈ 𝒯)
            @test opex_var(n) == op_var
            @test all(opex_var(n, t) == op_var[t] for t ∈ 𝒯)
            @test opex_fixed(n) == op_fix
            @test all(opex_fixed(n, t_inv) == op_fix[t_inv] for t_inv ∈ 𝒯ᴵⁿᵛ)
            @test isempty(inputs(n))
            @test outputs(n) == [power]
            @test outputs(n, power) == 0.9
            @test node_data(n) == data

            # New functions of the package
            @test EMRP.profile(n) == profile
            @test all(EMRP.profile(n, t) == profile[t] for t ∈ 𝒯)
        end
    end
end

# Test that the constructor of a `NonDisRES` without `data` results in the same node
@testset "Constructor methods" begin
    args = (
        "wind",
        FixedProfile(10),
        FixedProfile(0.5),
        FixedProfile(4),
        FixedProfile(2),
        Dict(power => 0.9),
    )
    fnames = fieldnames(NonDisRES)

    n_ref = NonDisRES(args..., ExtensionData[])
    n_def = NonDisRES(args...)
    @test all(getproperty(n_def, field) == getproperty(n_ref, field) for field ∈ fnames)
end

# Test that the constraints of an `AbstractNonDisRES` are correctly implemented
@testset "Constraint implementation" begin
    function ndr_standard_test(m, case)
        n = get_nodes(case)[1]
        𝒯 = get_time_struct(case)

        # Reassign the values of the variables
        var_use = value.(m[:cap_use][n, :])
        var_inst = value.(m[:cap_inst][n, :])
        var_curt = value.(m[:curtailment][n, :])

        # Test that the curtailment exists for the source only and is non-negative
        # - EMB.variables_node(m, 𝒩ⁿᵈʳ::Vector{<:AbstractNonDisRES}, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test collect(axes(m[:curtailment], 1)) == [n]
        @test length(var_curt) == length(𝒯)
        @test all(lower_bound(m[:curtailment][n, t]) == 0 for t ∈ 𝒯)

        # Test that usage and curtailment sum up to the profile times the installed capacity
        # - EMB.constraints_capacity(m, n::AbstractNonDisRES, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test all(var_use[t] ⪅ var_inst[t] for t ∈ 𝒯)
        @test all(
            isapprox(
                var_use[t] + var_curt[t],
                EMRP.profile(n, t) * var_inst[t];
                atol = TEST_ATOL,
            )
        for t ∈ 𝒯)
    end

    # Create, optimize, and test the model through the standard tests
    ndr_optimize =
        (; kwargs...) -> element_optimize(ndr_model, ndr_standard_test; kwargs...)

    @testset "Base case" begin
        m, case, modeltype = ndr_optimize()
        n = get_nodes(case)[1]
        𝒯 = get_time_struct(case)

        # Test the capacity usage and the curtailment
        # Sp1: profile times capacity [9, 4, 6] exceeds the demand [6, 6, 3] in periods 1
        #      and 3 (curtailment), usage at the profile in period 2
        # Sp2: profile times capacity [3, 8, 5] exceeds the demand [6, 5, 4] in periods 2
        #      and 3 (curtailment), usage at the profile in period 1
        # - EMB.constraints_capacity(m, n::AbstractNonDisRES, 𝒯::TimeStructure, modeltype::EnergyModel)
        exp_use = StrategicProfile([
            OperationalProfile([6, 4, 3]),
            OperationalProfile([3, 5, 4]),
        ])
        exp_curt = StrategicProfile([
            OperationalProfile([3, 0, 3]),
            OperationalProfile([0, 3, 1]),
        ])
        @test all(
            isapprox(value(m[:cap_use][n, t]), exp_use[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)
        @test all(
            isapprox(value(m[:curtailment][n, t]), exp_curt[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test that the installed capacity is fixed to the capacity of the node
        # - EMB.constraints_capacity(m, n::AbstractNonDisRES, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test all(is_fixed(m[:cap_inst][n, t]) for t ∈ 𝒯)
        @test all(value(m[:cap_inst][n, t]) == 10 for t ∈ 𝒯)

        # Test the objective
        # Sp1: wind 10 * (6 + 2 * 4 + 3) = 170, backup 25 * 2 * 2 = 100, fixed OPEX 20
        # Sp2: wind 10 * (3 + 2 * 5 + 4) = 170, backup 25 * 2 = 50, deficit 40,
        #      fixed OPEX 20
        @test objective_value(m) ≈ -(2 * 290 + 3 * 280)
    end

    @testset "Investments" begin
        # Start from a capacity of 4, as a unit added in Sp1 also serves Sp2
        # Saving per unit weighted by the durations 2 and 3, up to the capacity of 8
        # Sp1: 0.4 * 2 * (40 - 10) - 2 = 22 (deficit replaced in period 2)
        # Sp2: 0.3 * (40 - 10) + 0.5 * (25 - 10) - 2 = 14.5 (deficit and backup replaced)
        # 2 * 22 + 3 * 14.5 = 87.5 exceeds the capex of 75 up to 8, where Sp2 period 3
        # saturates, and drops to 65 beyond
        inv_modeltype = InvestmentModel(
            Dict(co2 => FixedProfile(100)),
            Dict(co2 => FixedProfile(0)),
            co2,
            0.0,
        )
        inv_data = SingleInvData(
            FixedProfile(75),
            FixedProfile(20),
            ContinuousInvestment(FixedProfile(0), FixedProfile(20)),
        )
        data = ExtensionData[inv_data]
        m, case, modeltype = ndr_optimize(;
            cap = FixedProfile(4),
            data,
            modeltype = inv_modeltype,
        )
        n = get_nodes(case)[1]
        𝒯 = get_time_struct(case)
        𝒯ᴵⁿᵛ = strategic_periods(𝒯)

        # Test the investment of 4 units in Sp1 and none in Sp2
        # - EMB.constraints_capacity(m, n::AbstractNonDisRES, 𝒯::TimeStructure, modeltype::EnergyModel)
        exp_add = StrategicProfile([4, 0])
        @test all(
            isapprox(value(m[:cap_add][n, t_inv]), exp_add[t_inv]; atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)
        @test all(isapprox(value(m[:cap_inst][n, t]), 8; atol = TEST_ATOL) for t ∈ 𝒯)
        exp_capex = StrategicProfile([75 * 4, 0])
        @test all(
            isapprox(value(m[:cap_capex][n, t_inv]), exp_capex[t_inv]; atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)

        # Test the objective at the capacity of 8, capex 75 * 4
        # Sp1: usage [6, 3.2, 3] (demand caps periods 1 and 3), wind 10 * 15.4 = 154,
        #      backup 100, deficit 40 * 2 * 0.8 = 64, fixed OPEX 16
        # Sp2: usage [2.4, 5, 4] (demand caps periods 2 and 3), wind 10 * 16.4 = 164,
        #      backup 50, deficit 40 * 1.6 = 64, fixed OPEX 16
        @test objective_value(m) ≈ -(2 * 334 + 3 * 294 + 300)
    end
end

# Test that an `AbstractNonDisRES` can be read from and written to input files
@testset "Input processing" begin
    # Register the test type in the map and remove it after the tests
    EMInp.NODE_MAP["TestNonDisRES"] = TestNonDisRES
    try
        @testset "Reading - $(nameof(ndr_type))" for ndr_type ∈ ndr_types
            case, modeltype = ndr_case(; ndr_type, profile = StrategicProfile([0.6, 0.5]))
            𝒯 = get_time_struct(case)
            case_data = EMInp.CaseData(𝒯, get_products(case), modeltype)

            # Test that the node is created from the input data, with a warning for a
            # subtype of `AbstractNonDisRES` with the fields of a `NonDisRES`
            # - EMInp.create_single_node(node_type::Type{<:AbstractNonDisRES}, id, node_data::Dict, case_data::AbstractCaseData, storyline::AbstractStoryline, modeltype::EnergyModel)
            node_data = Dict(
                "type" => string(nameof(ndr_type)),
                "capacity" => 10,
                "profile" => [0.6, 0.5],
                "OPEX_variable" => 10,
                "OPEX_fixed" => 2,
                "output" => Dict("Power" => 1),
            )
            node_type = EMInp.NODE_MAP[node_data["type"]]
            args = (node_data, case_data, BaseStoryline(), modeltype)
            n = if ndr_type == NonDisRES
                @test_logs EMInp.create_single_node(node_type, "wind", args...)
            else
                msg = r"`TestNonDisRES`.*`NonDisRES`"
                @test_logs (:warn, msg) EMInp.create_single_node(node_type, "wind", args...)
            end
            n_ref = get_nodes(case)[1]
            @test typeof(n) == typeof(n_ref)
            @test all(
                getproperty(n, f) == getproperty(n_ref, f)
            for f ∈ fieldnames(typeof(n)) if f ≠ :profile)
            @test all(EMRP.profile(n, t) == EMRP.profile(n_ref, t) for t ∈ 𝒯)
        end
    finally
        delete!(EMInp.NODE_MAP, "TestNonDisRES")
    end

    @testset "Writing" begin
        # Test that the node is written to input files and read again
        # - EMInp.add_additional_fields!(map::OrderedDict{String,Any}, ::AbstractNonDisRES)
        case, modeltype = ndr_case()
        𝒯 = get_time_struct(case)
        dir = mktempdir()
        create_input_files(case, modeltype, dir; casename = "case_ndr")
        case_inp, _ = setup_case(dir, OperationalModel, 𝒯, BaseCase("case_ndr"))
        n = only(filter(n -> n.id == "wind", get_nodes(case_inp)))
        n_ref = get_nodes(case)[1]
        @test typeof(n) == typeof(n_ref)
        @test capacity(n) == capacity(n_ref)
        @test all(EMRP.profile(n, t) == EMRP.profile(n_ref, t) for t ∈ 𝒯)
        @test opex_var(n) == opex_var(n_ref)
        @test opex_fixed(n) == opex_fixed(n_ref)
        @test outputs(n) == [power]
        @test outputs(n, power) == 1
        @test isempty(EMB.node_data(n))
    end
end

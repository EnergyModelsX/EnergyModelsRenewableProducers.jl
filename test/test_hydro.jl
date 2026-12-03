# Declare all resources of the case
power = ResourceCarrier("Power", 0.0)
co2 = ResourceEmit("CO₂", 1.0)

# Declare the tested types of `HydroStorage`
hstor_types = [HydroStor{CyclicStrategic}, PumpedHydroStor{CyclicStrategic}]

# Declare a test type of `ExtensionData` that limits the discharge of a `HydroStorage`
struct HStorTestData <: ExtensionData
    limit::Float64
end
function EMB.constraints_data(
    m,
    n::EMRP.HydroStorage,
    𝒯,
    𝒫,
    modeltype::EnergyModel,
    data::HStorTestData,
)
    @constraint(m, [t ∈ 𝒯], m[:stor_discharge_use][n, t] ≤ data.limit)
end

"""
    hstor_node(hstor_type, charge, level, discharge, args...)

Create a node of `hstor_type` with the identifier `"hydro"`. The parameter `charge` is only
used for a `PumpedHydroStor`. All remaining arguments are forwarded to the constructor.
"""
function hstor_node(hstor_type, charge, level, discharge, args...)
    return if hstor_type <: PumpedHydroStor
        hstor_type("hydro", charge, level, discharge, args...)
    else
        hstor_type("hydro", level, discharge, args...)
    end
end

"""
    hstor_case(; kwargs...)

Create the `Case` and `modeltype` for the `HydroStorage` tests. A `RefSource` (the grid)
and the `HydroStorage` supply a demand of 6. The grid price differs between all operational
periods, so that the storage shifts its discharge to the periods with the highest price.
The inflow of 2 per unit time has to be discharged within each strategic period, as the
storage is cyclic, and the level is bounded from below by `level_min` and from above by
the capacity. The discharge costs 1 per unit and the output efficiency is 0.9. A
`PumpedHydroStor` can in addition buy power from the grid with an input efficiency of 0.8
for a variable OPEX of 0.5 and a charge capacity of 3.

The default case has two strategic periods of different lengths, in which the initial level
and `level_min` differ. The level is small in the first strategic period, so that the
discharge is limited by the level, and `level_min` is large in the second one, so that it
limits the discharge.
"""
function hstor_case(;
    hstor_type = HydroStor{CyclicStrategic},
    𝒯 = TwoLevel([2, 3], SimpleTimes([1, 2, 1]); op_per_strat = 4),
    charge_cap = FixedProfile(3),
    level_cap = FixedProfile(20),
    level_init = StrategicProfile([3, 10]),
    level_inflow = FixedProfile(2),
    level_min = StrategicProfile([0.1, 0.45]),
    input = Dict(power => 0.8),
    output = Dict(power => 0.9),
    price = StrategicProfile([
        OperationalProfile([3, 9, 6]),
        OperationalProfile([8, 4, 12]),
    ]),
    data = ExtensionData[],
    modeltype = OperationalModel(
        Dict(co2 => FixedProfile(100)),
        Dict(co2 => FixedProfile(0)),
        co2,
    ),
)
    # Define the different resources
    𝒫 = [power, co2]

    # Create the nodes
    𝒩 = [
        RefSource("grid", FixedProfile(12), price, FixedProfile(0), Dict(power => 1)),
        hstor_node(
            hstor_type,
            StorCapOpexVar(charge_cap, FixedProfile(0.5)),
            StorCapOpexFixed(level_cap, FixedProfile(0.5)),
            StorCapOpexVar(FixedProfile(4), FixedProfile(1)),
            level_init,
            level_inflow,
            level_min,
            power,
            input,
            output,
            data,
        ),
        RefSink(
            "demand",
            FixedProfile(6),
            Dict(:surplus => FixedProfile(0), :deficit => FixedProfile(1000)),
            Dict(power => 1),
        ),
    ]

    # Connect the nodes
    ℒ = [
        Direct("grid-demand", 𝒩[1], 𝒩[3]),
        Direct("grid-hydro", 𝒩[1], 𝒩[2]),
        Direct("hydro-demand", 𝒩[2], 𝒩[3]),
    ]

    # Input data structure
    case = Case(𝒯, 𝒫, [𝒩, ℒ])

    return case, modeltype
end

function hstor_model(; kwargs...)
    case, modeltype = hstor_case(; kwargs...)
    m = create_model(case, modeltype)
    return m, case, modeltype
end

# Test that the fields of a `HydroStorage` are correctly checked
# - EMB.check_node(n::HydroStorage, 𝒯::TimeStructure, modeltype::EnergyModel, check_timeprofiles::Bool)
@testset "Check functions" begin
    # Set the global to true to suppress the error message
    EMB.TEST_ENV = true

    # Test that the output efficiency cannot exceed 1 for every type
    output = Dict(power => 1.9)
    for hstor_type ∈ hstor_types
        @test_throws AssertionError hstor_model(; hstor_type, output)
    end

    # Test that the default checks are called through a negative capacity
    @test_throws AssertionError hstor_model(; level_cap = FixedProfile(-4))

    # Test that only a single resource can be stored and flow out
    @test_throws AssertionError hstor_model(; output = Dict(power => 0.9, co2 => 0.5))

    # Test that the efficiency of the input cannot exceed 1
    @test_throws AssertionError hstor_model(; input = Dict(power => 1.9))

    # Test that the initial level cannot exceed the level capacity, also in the second
    # strategic period
    @test_throws AssertionError hstor_model(; level_init = StrategicProfile([3, 25]))

    # Test that the initial level plus the inflow in the first period of each strategic
    # period is not below the minimum level, also in the second one (10 + 2 < 14)
    level_min = StrategicProfile([0.1, 0.7])
    @test_throws AssertionError hstor_model(; level_min)

    # Test that the initial level cannot be negative, also in the second strategic
    # period (level_min of 0 avoids the previous check)
    level_init = StrategicProfile([3, -1])
    level_min = FixedProfile(0)
    @test_throws AssertionError hstor_model(; level_init, level_min)

    # Test that the minimum level is in [0, 1] (large inflow avoids the check of the
    # initial level for a value above 1)
    @test_throws AssertionError hstor_model(; level_min = FixedProfile(-0.5))
    level_min = FixedProfile(1.5)
    level_inflow = FixedProfile(40)
    @test_throws AssertionError hstor_model(; level_min, level_inflow)

    # Set the global to false to allow for error messages again
    EMB.TEST_ENV = false
end

# Test that the utility functions of a `HydroStorage` return the correct values
@testset "Utility functions" begin
    # Create the nodes and a time structure for the indexed extraction functions
    𝒯 = TwoLevel(2, 1, SimpleTimes(3, 1); op_per_strat = 3)
    𝒯ᴵⁿᵛ = strategic_periods(𝒯)
    nodes = [
        hstor_node(
            hstor_type,
            StorCapOpexVar(FixedProfile(5), FixedProfile(2)),
            StorCapOpexFixed(FixedProfile(50), FixedProfile(1)),
            StorCapOpexVar(FixedProfile(20), FixedProfile(3)),
            FixedProfile(10),
            FixedProfile(4),
            FixedProfile(0.2),
            power,
            Dict(power => 0.8),
            Dict(power => 0.9),
            ExtensionData[],
        ) for hstor_type ∈ hstor_types
    ]
    pump = last(nodes)

    @testset "Identification functions" begin
        # Functions of EnergyModelsBase
        @test all(has_input(n) for n ∈ nodes)
        @test all(has_output(n) for n ∈ nodes)
        @test all(!has_capacity(n) for n ∈ nodes)
        @test all(has_opex(n) for n ∈ nodes)
        @test all(!has_emissions(n) for n ∈ nodes)
        @test all(has_discharge(n) for n ∈ nodes)
        @test all(EMB.has_discharge_cap(n) for n ∈ nodes)
        @test all(has_charge(n) == isa(n, PumpedHydroStor) for n ∈ nodes)
        @test all(EMB.has_charge_cap(n) == isa(n, PumpedHydroStor) for n ∈ nodes)
        @test all(!EMB.has_charge_OPEX_fixed(n) for n ∈ nodes)
        @test all(EMB.has_charge_OPEX_var(n) == isa(n, PumpedHydroStor) for n ∈ nodes)
        @test all(!EMB.has_discharge_OPEX_fixed(n) for n ∈ nodes)
        @test all(EMB.has_discharge_OPEX_var(n) for n ∈ nodes)
        @test all(EMB.has_level_OPEX_fixed(n) for n ∈ nodes)
        @test all(!EMB.has_level_OPEX_var(n) for n ∈ nodes)
    end

    @testset "Extraction functions" begin
        @testset "$(nameof(typeof(n)))" for n ∈ nodes
            # Functions of EnergyModelsBase
            @test isa(level(n), StorCapOpexFixed)
            @test capacity(level(n)) == FixedProfile(50)
            @test all(capacity(level(n), t) == 50 for t ∈ 𝒯)
            @test opex_fixed(level(n)) == FixedProfile(1)
            @test all(opex_fixed(level(n), t_inv) == 1 for t_inv ∈ 𝒯ᴵⁿᵛ)
            @test isa(discharge(n), StorCapOpexVar)
            @test capacity(discharge(n)) == FixedProfile(20)
            @test all(capacity(discharge(n), t) == 20 for t ∈ 𝒯)
            @test opex_var(discharge(n)) == FixedProfile(3)
            @test all(opex_var(discharge(n), t) == 3 for t ∈ 𝒯)
            @test storage_resource(n) == power
            @test issetequal(inputs(n), [power])
            @test inputs(n, power) == 0.8
            @test issetequal(outputs(n), [power])
            @test outputs(n, power) == 0.9
            @test isempty(node_data(n))

            # New functions of the package
            @test EMRP.level_init(n) == FixedProfile(10)
            @test all(EMRP.level_init(n, t) == 10 for t ∈ 𝒯)
            @test EMRP.level_inflow(n) == FixedProfile(4)
            @test all(EMRP.level_inflow(n, t) == 4 for t ∈ 𝒯)
            @test EMRP.level_min(n) == FixedProfile(0.2)
            @test all(EMRP.level_min(n, t) == 0.2 for t ∈ 𝒯)
        end

        # Functions of EnergyModelsBase for a `PumpedHydroStor`
        @test isa(charge(pump), StorCapOpexVar)
        @test capacity(charge(pump)) == FixedProfile(5)
        @test all(capacity(charge(pump), t) == 5 for t ∈ 𝒯)
        @test opex_var(charge(pump)) == FixedProfile(2)
        @test all(opex_var(charge(pump), t) == 2 for t ∈ 𝒯)
    end

    @testset "Extension with test data" begin
        # Test that the data is returned and that its constraints are added with the node,
        # one limit per operational period, as the node uses `constraints_data`
        # - EMB.create_node(m, n::HydroStorage, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel)
        data = ExtensionData[HStorTestData(2)]
        @testset "$(nameof(hstor_type))" for hstor_type ∈ hstor_types
            m_ref, case_ref, modeltype = hstor_model(; hstor_type)
            m, case, modeltype = hstor_model(; hstor_type, data)
            𝒯 = get_time_struct(case)
            @test node_data(get_nodes(case)[2]) == data
            @test num_constraints(m, AffExpr, MOI.LessThan{Float64}) -
                  num_constraints(m_ref, AffExpr, MOI.LessThan{Float64}) == length(𝒯)
        end
    end
end

# Test that all constructors of a `HydroStorage` result in the same node
@testset "Constructor methods" begin
    # Declare the parameters of the nodes
    chg = StorCapOpexVar(FixedProfile(20), FixedProfile(2))
    lvl = StorCapOpexFixed(FixedProfile(50), FixedProfile(1))
    dch = StorCapOpexVar(FixedProfile(20), FixedProfile(3))
    pars = (FixedProfile(10), FixedProfile(4), FixedProfile(0.2), power)
    input = Dict(power => 0.8)
    output = Dict(power => 0.9)
    data = ExtensionData[EmptyData()]
    ref_args = (chg, lvl, dch, pars..., input, output)

    # Test the outer constructor without `data` against the inner constructor
    @testset "$(nameof(hstor_type))" for hstor_type ∈ hstor_types
        fnames = fieldnames(hstor_type)
        n_ref = hstor_node(hstor_type, ref_args..., ExtensionData[])
        n_def = hstor_node(hstor_type, ref_args...)
        @test all(
            getproperty(n_def, field) == getproperty(n_ref, field)
        for field ∈ fnames)
    end

    # Test the constructors of a `HydroStor` without `input` (set to the stored resource)
    @testset "HydroStor without input" begin
        hstor_type = hstor_types[1]
        fnames = fieldnames(hstor_type)
        input_def = Dict{Resource,Real}(power => 1)

        n_ref = hstor_type("hydro", lvl, dch, pars..., input_def, output, ExtensionData[])
        n_def = hstor_type("hydro", lvl, dch, pars..., output)
        @test all(
            getproperty(n_def, field) == getproperty(n_ref, field)
        for field ∈ fnames)

        n_ref = hstor_type("hydro", lvl, dch, pars..., input_def, output, data)
        n_def = hstor_type("hydro", lvl, dch, pars..., output, data)
        @test all(
            getproperty(n_def, field) == getproperty(n_ref, field)
        for field ∈ fnames)
    end

    # Test the legacy constructors, which select the behavior `CyclicStrategic`
    @testset "Legacy constructors" begin
        leg_pre = ("hydro", FixedProfile(20), FixedProfile(50), pars[1:3]...)

        @testset "HydroStor" begin
            hstor_type = hstor_types[1]
            fnames = fieldnames(hstor_type)
            leg_args = (leg_pre..., FixedProfile(3), FixedProfile(1), power, input, output)
            msg = r"The used implementation of a `HydroStor`"

            n_ref = hstor_node(hstor_type, ref_args..., ExtensionData[])
            n_leg = @test_logs (:warn, msg) HydroStor(leg_args...)
            @test typeof(n_leg) == typeof(n_ref)
            @test all(
                getproperty(n_leg, field) == getproperty(n_ref, field)
            for field ∈ fnames)

            n_ref = hstor_node(hstor_type, ref_args..., data)
            n_leg = @test_logs (:warn, msg) HydroStor(leg_args..., data)
            @test typeof(n_leg) == typeof(n_ref)
            @test all(
                getproperty(n_leg, field) == getproperty(n_ref, field)
            for field ∈ fnames)
        end

        @testset "PumpedHydroStor" begin
            hstor_type = hstor_types[2]
            fnames = fieldnames(hstor_type)
            leg_args = (
                leg_pre...,
                FixedProfile(3),
                FixedProfile(2),
                FixedProfile(1),
                power,
                input,
                output,
            )
            msg = r"The used implementation of a `PumpedHydroStor`"

            n_ref = hstor_node(hstor_type, ref_args..., ExtensionData[])
            n_leg = @test_logs (:warn, msg) PumpedHydroStor(leg_args...)
            @test typeof(n_leg) == typeof(n_ref)
            @test all(
                getproperty(n_leg, field) == getproperty(n_ref, field)
            for field ∈ fnames)

            n_ref = hstor_node(hstor_type, ref_args..., data)
            n_leg = @test_logs (:warn, msg) PumpedHydroStor(leg_args..., data)
            @test typeof(n_leg) == typeof(n_ref)
            @test all(
                getproperty(n_leg, field) == getproperty(n_ref, field)
            for field ∈ fnames)
        end
    end
end

# Test that the constraints of a `HydroStorage` are correctly implemented
@testset "Constraint implementation" begin
    function hstor_standard_test(m, case)
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)
        p_stor = storage_resource(n)

        # Reassign the values of the variables
        var_discharge = value.(m[:stor_discharge_use][n, :])
        var_level = value.(m[:stor_level][n, :])
        var_charge = value.(m[:stor_charge_use][n, :])
        var_in = value.(m[:flow_in][n, :, :])
        var_Δ_op = value.(m[:stor_level_Δ_op][n, :])

        # Test that the spill is declared for the node and non-negative
        # - EMB.variables_node(m, 𝒩::Vector{<:HydroStorage}, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test length(m[:hydro_spill]) == length(𝒯)
        @test all(lower_bound(m[:hydro_spill][n, t]) == 0 for t ∈ 𝒯)

        # Test that the outflow is the discharge times the output efficiency and that the
        # discharge does not exceed the level
        # - EMB.create_node(m, n::HydroStorage, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel)
        @test all(
            isapprox(
                value(m[:flow_out][n, t, p_stor]),
                var_discharge[t] * outputs(n, p_stor);
                atol = TEST_ATOL,
            )
        for t ∈ 𝒯)
        @test all(var_discharge[t] ⪅ var_level[t] for t ∈ 𝒯)

        # Test that charge usage and inflow are fixed to 0 for a `HydroStor`
        # - EMB.constraints_flow_in(m, n::HydroStor, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test all(is_fixed(m[:stor_charge_use][n, t]) == isa(n, HydroStor) for t ∈ 𝒯)
        @test all(is_fixed(m[:flow_in][n, t, p_stor]) == isa(n, HydroStor) for t ∈ 𝒯)
        if isa(n, HydroStor)
            @test all(var_charge[t] == 0 for t ∈ 𝒯)
            @test all(var_in[t, p_stor] == 0 for t ∈ 𝒯)
        end

        # Test that the charge usage is the inflow times the input efficiency for a
        # `PumpedHydroStor`
        # - EMB.constraints_flow_in(m, n::PumpedHydroStor, 𝒯::TimeStructure, modeltype::EnergyModel)
        if isa(n, PumpedHydroStor)
            @test all(
                isapprox(
                    var_in[t, p_stor] * inputs(n, p_stor),
                    var_charge[t];
                    atol = TEST_ATOL,
                )
            for t ∈ 𝒯)
        end

        # Test the change of the level
        # - EMB.constraints_level_aux(m, n::HydroStorage, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel)
        @test all(
            isapprox(
                var_Δ_op[t],
                EMRP.level_inflow(n, t) + var_charge[t] - var_discharge[t] -
                value(m[:hydro_spill][n, t]);
                atol = TEST_ATOL,
            )
        for t ∈ 𝒯)

        # Test that the level stays above the minimum level
        # - EMB.constraints_level_aux(m, n::HydroStorage, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel)
        @test all(
            var_level[t] ⪆ EMRP.level_min(n, t) * value(m[:stor_level_inst][n, t])
        for t ∈ 𝒯)
    end

    # Create, optimize, and test the model through the standard tests
    hstor_optimize =
        (; kwargs...) -> element_optimize(hstor_model, hstor_standard_test; kwargs...)

    # Declare the expected values of the base case per type, as only a `PumpedHydroStor` can
    # buy power from the grid; Sp2 is the same for both types
    # HydroStor, Sp1: level after period 2 (3 + 6 - 2 * d2 = d2) limits d2 to 3, rest 2 in
    #      period 3
    # PumpedHydroStor, Sp1: charging in the cheapest period 1 at the capacity of 3 pays off
    #      (net 7.1 and 4.4 per unit discharged in periods 2 and 3 against 3 / 0.8 + 0.5),
    #      charge raises the energy to 11, d2 at the capacity of 4, level of 3 after
    #      period 3 limits d3 to 3
    # Sp2: charging costs more than the discharge is worth, minimum level of 9 after
    #      period 1 limits d1 to 3, d3 at the capacity of 4, rest 1 in period 2
    chg_sp2 = OperationalProfile([0, 0, 0])
    dis_sp2 = OperationalProfile([3, 0.5, 4])
    lev_sp2 = OperationalProfile([9, 12, 10])
    obj_sp2 = 117.6
    hstor_cases = [
        (
            hstor_types[1],
            StrategicProfile([OperationalProfile([0, 0, 0]), chg_sp2]),
            StrategicProfile([OperationalProfile([0, 3, 2]), dis_sp2]),
            StrategicProfile([OperationalProfile([5, 3, 3]), lev_sp2]),
            StrategicProfile([8, 8]),
            -(2 * 120.6 + 3 * obj_sp2),
        ),
        (
            hstor_types[2],
            StrategicProfile([OperationalProfile([3, 0, 0]), chg_sp2]),
            StrategicProfile([OperationalProfile([0, 4, 3]), dis_sp2]),
            StrategicProfile([OperationalProfile([8, 4, 3]), lev_sp2]),
            StrategicProfile([12.5, 8]),
            -(2 * 114.75 + 3 * obj_sp2),
        ),
    ]

    @testset "Base case - $(nameof(hstor_type))" for (
        hstor_type, exp_chg, exp_dis, exp_lev, exp_opex, exp_obj
    ) ∈ hstor_cases
        m, case, modeltype = hstor_optimize(; hstor_type)
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)
        𝒯ᴵⁿᵛ = strategic_periods(𝒯)

        # Test the charge usage
        # - EMB.constraints_flow_in(m, n::HydroStor, 𝒯::TimeStructure, modeltype::EnergyModel)
        # - EMB.constraints_flow_in(m, n::PumpedHydroStor, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test all(
            isapprox(value(m[:stor_charge_use][n, t]), exp_chg[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the discharge usage
        # - EMB.create_node(m, n::HydroStorage, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel)
        @test all(
            isapprox(value(m[:stor_discharge_use][n, t]), exp_dis[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the level, which starts from the initial level in each strategic period
        # Sp1: starts at 3 plus the inflow and the charge of period 1, ends at 3 (cyclic)
        # Sp2: starts at 10, period 1 at the minimum level of 9
        # - EMB.constraints_level_aux(m, n::HydroStorage, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel)
        @test all(
            isapprox(value(m[:stor_level][n, t]), exp_lev[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test that nothing is spilled
        # - EMB.create_node(m, n::HydroStorage, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel)
        @test all(isapprox(value(m[:hydro_spill][n, t]), 0; atol = TEST_ATOL) for t ∈ 𝒯)

        # Test that the installed capacities are fixed to the capacities of the node
        # - EMB.constraints_capacity(m, n::Storage, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test all(is_fixed(m[:stor_level_inst][n, t]) for t ∈ 𝒯)
        @test all(value(m[:stor_level_inst][n, t]) == 20 for t ∈ 𝒯)
        @test all(is_fixed(m[:stor_discharge_inst][n, t]) for t ∈ 𝒯)
        @test all(value(m[:stor_discharge_inst][n, t]) == 4 for t ∈ 𝒯)
        if isa(n, PumpedHydroStor)
            @test all(is_fixed(m[:stor_charge_inst][n, t]) for t ∈ 𝒯)
            @test all(value(m[:stor_charge_inst][n, t]) == 3 for t ∈ 𝒯)
        end

        # Test the fixed OPEX (installed level capacity times the fixed OPEX of 0.5)
        # - EMB.constraints_opex_fixed(m, n::Storage, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        @test all(
            isapprox(value(m[:opex_fixed][n, t_inv]), 10; atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)

        # Test the variable OPEX (discharge usage times 1 plus charge usage times 0.5,
        # weighted by the duration of the operational periods [1, 2, 1])
        # HydroStor, Sp1: 3 * 2 + 2 * 1 = 8
        # PumpedHydroStor, Sp1: 4 * 2 + 3 * 1 + 0.5 * 3 * 1 = 12.5
        # Sp2: 3 * 1 + 0.5 * 2 + 4 * 1 = 8
        # - EMB.constraints_opex_var(m, n::Storage, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        @test all(
            isapprox(value(m[:opex_var][n, t_inv]), exp_opex[t_inv]; atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)

        # Test the objective (grid price * (6 - 0.9 * d), discharge 1 * d, level 0.5 * 20)
        # HydroStor, Sp1: 3 * 6 + 2 * 9 * 3.3 + 6 * 4.2 + 8 + 10 = 120.6
        # PumpedHydroStor, Sp1: grid supplies the inflow of 3.75, charge 0.5 * 3,
        #      3 * 9.75 + 2 * 9 * 2.4 + 6 * 3.3 + 11 + 1.5 + 10 = 114.75
        # Sp2: 8 * 3.3 + 2 * 4 * 5.55 + 12 * 2.4 + 8 + 10 = 117.6
        @test objective_value(m) ≈ exp_obj atol = TEST_ATOL
    end

    # Level capacity of 3 and an inflow above the discharge limit, no charge capacity for a
    # `PumpedHydroStor`
    @testset "Spill - $(nameof(hstor_type))" for hstor_type ∈ hstor_types
        m, case, modeltype = hstor_optimize(;
            hstor_type,
            charge_cap = FixedProfile(0),
            level_cap = FixedProfile(3),
            level_init = FixedProfile(3),
            level_inflow = StrategicProfile([5, 4]),
        )
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)

        # Test the spill, the inflow that cannot be discharged
        # Sp1: 5 - 3
        # Sp2: 4 - 3
        # - EMB.constraints_level_aux(m, n::HydroStorage, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel)
        exp_val = StrategicProfile([2, 1])
        @test all(
            isapprox(value(m[:hydro_spill][n, t]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)
    end

    @testset "Receding horizon" begin
        # One strategic period, the first level follows from the initial data, as the
        # `RecHorOperationalModel` does not bind the level to the initial level of the node
        rh_modeltype = RecHorOperationalModel(
            Dict(co2 => FixedProfile(100)),
            Dict(co2 => FixedProfile(0)),
            co2,
        )
        rh_kwargs = (;
            𝒯 = TwoLevel(1, 1, SimpleTimes([1, 2, 1]); op_per_strat = 4),
            level_init = FixedProfile(3),
            level_min = FixedProfile(0.1),
            price = OperationalProfile([3, 9, 6]),
            data = ExtensionData[StorageInitData(3)],
            modeltype = rh_modeltype,
        )

        @testset "HydroStor" begin
            hstor_type = HydroStor{RecedingAccumulating}
            m, case, modeltype = hstor_optimize(; hstor_type, rh_kwargs...)
            n = get_nodes(case)[2]
            𝒯 = get_time_struct(case)

            # Test the discharge usage
            # t1: lowest price, the energy is kept for the later periods
            # t2: level after the period limits the discharge (9 - 2 * d2 = d2)
            # t3: level after the period limits the discharge (5 - d3 = d3)
            # - EMB.constraints_level_aux(m, n::HydroStorage, 𝒯::TimeStructure, 𝒫, modeltype::EMRH.RecHorEnergyModel)
            exp_dis = OperationalProfile([0, 3, 2.5])
            @test all(
                isapprox(value(m[:stor_discharge_use][n, t]), exp_dis[t]; atol = TEST_ATOL)
            for t ∈ 𝒯)

            # Test the level, which starts from the initial level
            # t1: initial level of 3 plus inflow, no discharge
            # t2, t3: discharge equal to the level after the period
            # - EMB.constraints_level_aux(m, n::HydroStorage, 𝒯::TimeStructure, 𝒫, modeltype::EMRH.RecHorEnergyModel)
            exp_lev = OperationalProfile([5, 3, 2.5])
            @test all(
                isapprox(value(m[:stor_level][n, t]), exp_lev[t]; atol = TEST_ATOL)
            for t ∈ 𝒯)
        end

        @testset "PumpedHydroStor" begin
            hstor_type = PumpedHydroStor{RecedingAccumulating}
            m, case, modeltype = hstor_optimize(; hstor_type, rh_kwargs...)
            n = get_nodes(case)[2]
            𝒯 = get_time_struct(case)

            # Test the discharge usage
            # t1: no discharge, the energy is kept for t2
            # t2: discharge at the capacity of 4, possible due to the charge in t1
            # t3: level after the period limits the discharge
            # - EMB.constraints_level_aux(m, n::HydroStorage, 𝒯::TimeStructure, 𝒫, modeltype::EMRH.RecHorEnergyModel)
            exp_dis = OperationalProfile([0, 4, 3])
            @test all(
                isapprox(value(m[:stor_discharge_use][n, t]), exp_dis[t]; atol = TEST_ATOL)
            for t ∈ 𝒯)

            # Test the charge usage
            # t1: lowest price, at the charge capacity of 3
            # t2, t3: prices above the value of the stored energy
            # - EMB.constraints_level_aux(m, n::HydroStorage, 𝒯::TimeStructure, 𝒫, modeltype::EMRH.RecHorEnergyModel)
            exp_chg = OperationalProfile([3, 0, 0])
            @test all(
                isapprox(value(m[:stor_charge_use][n, t]), exp_chg[t]; atol = TEST_ATOL)
            for t ∈ 𝒯)

            # Test the level, which starts from the initial level
            # t1: initial level of 3 plus inflow and charge
            # t2: discharge at the capacity of 4 and inflow over a duration of 2
            # t3: discharge limited by the level after the period
            # - EMB.constraints_level_aux(m, n::HydroStorage, 𝒯::TimeStructure, 𝒫, modeltype::EMRH.RecHorEnergyModel)
            exp_lev = OperationalProfile([8, 4, 3])
            @test all(
                isapprox(value(m[:stor_level][n, t]), exp_lev[t]; atol = TEST_ATOL)
            for t ∈ 𝒯)
        end
    end
end

# Test that a `HydroStorage` can be read from and written to input files
@testset "Input processing" begin
    # Fields of a `HydroStorage` with profiles that are compared per period
    prof_fields = (:level_init, :level_min)

    @testset "Reading - $(nameof(hstor_type))" for hstor_type ∈ hstor_types
        case, modeltype = hstor_case(; hstor_type)
        𝒯 = get_time_struct(case)
        case_data = EMInp.CaseData(𝒯, get_products(case), modeltype)

        # Test that the node is created from the input data
        # - EMInp.create_single_node(node_type::Type{HydroStor}, id, node_data::Dict, case_data::AbstractCaseData, storyline::AbstractStoryline, modeltype::EnergyModel)
        # - EMInp.create_single_node(node_type::Type{PumpedHydroStor}, id, node_data::Dict, case_data::AbstractCaseData, storyline::AbstractStoryline, modeltype::EnergyModel)
        node_data = Dict(
            "type" => string(nameof(hstor_type)),
            "storage_behavior" => "CyclicStrategic",
            "charge_parameters_type" => "StorCapOpexVar",
            "charge_capacity" => 3,
            "charge_OPEX_variable" => 0.5,
            "level_parameters_type" => "StorCapOpexFixed",
            "level_capacity" => 20,
            "level_OPEX_fixed" => 0.5,
            "discharge_parameters_type" => "StorCapOpexVar",
            "discharge_capacity" => 4,
            "discharge_OPEX_variable" => 1,
            "level_initial" => [3, 10],
            "level_inflow" => 2,
            "level_min" => [0.1, 0.45],
            "resource_stored" => "Power",
            "input" => Dict("Power" => 0.8),
            "output" => Dict("Power" => 0.9),
        )
        node_type = EMInp.NODE_MAP[node_data["type"]]
        args = (node_data, case_data, BaseStoryline(), modeltype)
        n = EMInp.create_single_node(node_type, "hydro", args...)
        n_ref = get_nodes(case)[2]
        @test typeof(n) == typeof(n_ref)
        @test all(
            getproperty(n, f) == getproperty(n_ref, f)
        for f ∈ fieldnames(typeof(n)) if f ∉ prof_fields)
        @test all(
            getproperty(n, f)[t] == getproperty(n_ref, f)[t]
        for f ∈ prof_fields for t ∈ 𝒯)
    end

    @testset "Writing - $(nameof(hstor_type))" for hstor_type ∈ hstor_types
        # Test that the node is written to input files and read again
        # - EMInp.add_additional_fields!(map::OrderedDict{String,Any}, ::HydroStorage)
        case, modeltype = hstor_case(; hstor_type)
        𝒯 = get_time_struct(case)
        dir = mktempdir()
        create_input_files(case, modeltype, dir; casename = "case_hstor")
        case_inp, _ = setup_case(dir, OperationalModel, 𝒯, BaseCase("case_hstor"))
        n = only(filter(n -> n.id == "hydro", get_nodes(case_inp)))
        n_ref = get_nodes(case)[2]
        @test typeof(n) == typeof(n_ref)
        @test has_charge(n) == has_charge(n_ref)
        has_charge(n) && @test charge(n) == charge(n_ref)
        @test level(n) == level(n_ref)
        @test discharge(n) == discharge(n_ref)
        @test all(EMRP.level_init(n, t) == EMRP.level_init(n_ref, t) for t ∈ 𝒯)
        @test EMRP.level_inflow(n) == EMRP.level_inflow(n_ref)
        @test all(EMRP.level_min(n, t) == EMRP.level_min(n_ref, t) for t ∈ 𝒯)
        @test storage_resource(n) == power
        @test inputs(n, power) == 0.8
        @test outputs(n, power) == 0.9
        @test isempty(EMB.node_data(n))
    end
end

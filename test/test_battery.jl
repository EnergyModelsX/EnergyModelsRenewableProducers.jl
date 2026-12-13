# Declare all resources of the case
power = ResourceCarrier("Power", 0.0)
co2 = ResourceEmit("CO₂", 1.0)
res_up = ResourceCarrier("reserve up", 0.0)
res_down = ResourceCarrier("reserve down", 0.0)
res_up_2 = ResourceCarrier("reserve up 2", 0.0)
res_down_2 = ResourceCarrier("reserve down 2", 0.0)

# Declare the tested types of `AbstractBattery`
bat_types = [Battery, ReserveBattery]

"""
    bat_node(bat_type, behavior, args, data...; reserve_up, reserve_down)

Create a node of type `bat_type` with the storage behavior `behavior` from the arguments
`args` up to and including the battery life. The reserve resources are added for a
`ReserveBattery`, and `data` is the optional field `data`.
"""
function bat_node(
    bat_type,
    behavior,
    args,
    data...;
    reserve_up = [res_up],
    reserve_down = [res_down],
)
    reserves = bat_type == ReserveBattery ? (reserve_up, reserve_down) : ()
    return bat_type{behavior}(args..., reserves..., data...)
end

"""
    bat_case(; kwargs...)

Create the `Case` and `modeltype` for the `AbstractBattery` tests. A source with a power
price that differs between the three operational periods supplies a fixed demand and the
battery. The battery has an efficiency of 0.8 for charging and 0.5 for discharging, i.e.,
one unit of charge adds 0.8 and one unit of discharge removes 2 units of level. It
therefore charges in the cheap period 1 and discharges in the expensive periods 2 and 3,
if the price in the period of discharging times 0.5 exceeds the price in the period of
charging divided by 0.8. The discharge capacity of 1.5 limits the discharge in both periods
and the charge and level capacities are not binding.

A `ReserveBattery` is connected to two sinks for the reserves with the demands `up_demand`
and `down_demand`. The deficit penalties of the reserves are small compared to the profit of
the arbitrage, so that the reserves do not change the operation of the battery, and the
surplus penalty prevents an oversupply.
"""
function bat_case(;
    bat_type = Battery,
    behavior = CyclicStrategic,
    𝒯 = TwoLevel([2, 3], SimpleTimes([1, 2, 1]); op_per_strat = 4),
    charge = StorCapOpexFixed(FixedProfile(20), FixedProfile(0.5)),
    level = StorCapOpexFixed(FixedProfile(10), StrategicProfile([1, 2])),
    discharge = StorCapOpexFixed(FixedProfile(1.5), FixedProfile(4)),
    input = Dict(power => 0.8),
    output = Dict(power => 0.5),
    bat_life = InfLife(),
    reserve_up = [res_up],
    reserve_down = [res_down],
    price = StrategicProfile([
        OperationalProfile([20, 120, 60]),
        OperationalProfile([30, 90, 70]),
    ]),
    up_demand = FixedProfile(0),
    down_demand = FixedProfile(0),
    data = ExtensionData[],
    modeltype = OperationalModel(
        Dict(co2 => FixedProfile(100)),
        Dict(co2 => FixedProfile(0)),
        co2,
    ),
)
    # Define the different resources
    𝒫 = [power, co2]
    bat_type == ReserveBattery && append!(𝒫, [res_up, res_down, res_up_2, res_down_2])

    # Create the nodes
    args = ("battery", charge, level, discharge, power, input, output, bat_life)
    bat = bat_node(bat_type, behavior, args, data; reserve_up, reserve_down)
    sink_pen = Dict(:surplus => FixedProfile(0), :deficit => FixedProfile(1000))
    𝒩 = [
        RefSource("source", FixedProfile(20), price, FixedProfile(0), Dict(power => 1)),
        bat,
        RefSink("demand", OperationalProfile([4, 8, 6]), sink_pen, Dict(power => 1)),
    ]

    # Connect the nodes
    ℒ = [
        Direct("source-demand", 𝒩[1], 𝒩[3]),
        Direct("source-battery", 𝒩[1], 𝒩[2]),
        Direct("battery-demand", 𝒩[2], 𝒩[3]),
    ]

    # Add the sinks for the reserves of a `ReserveBattery`
    if bat_type == ReserveBattery
        up_pen = Dict(:surplus => FixedProfile(5), :deficit => FixedProfile(0.2))
        down_pen = Dict(:surplus => FixedProfile(5), :deficit => FixedProfile(0.5))
        push!(𝒩, RefSink("up reserve", up_demand, up_pen, Dict(res_up => 1)))
        push!(𝒩, RefSink("down reserve", down_demand, down_pen, Dict(res_down => 1)))
        push!(ℒ, Direct("battery-up reserve", 𝒩[2], 𝒩[4]))
        push!(ℒ, Direct("battery-down reserve", 𝒩[2], 𝒩[5]))
    end

    # Input data structure
    case = Case(𝒯, 𝒫, [𝒩, ℒ])

    return case, modeltype
end

function bat_model(; kwargs...)
    case, modeltype = bat_case(; kwargs...)
    m = create_model(case, modeltype)
    return m, case, modeltype
end

"""
    bat_prev_before(m, n::AbstractBattery, 𝒯)

Return the pairs of each operational period `t` of `𝒯` and the previous usage of the
battery `n` before the charge in `t`.

The previous usage is the one of the previous operational period of the same scenario or
representative period. In the first operational period, it is the previous usage of the
strategic period or, in the second and following representative periods, the previous usage
of the previous representative period without the charge of its first period plus its usage.
"""
function bat_prev_before(m, n::AbstractBattery, 𝒯)
    η_in = inputs(n, storage_resource(n))
    var_prev = value.(m[:bat_prev_use][n, :])
    var_prev_sp = value.(m[:bat_prev_use_sp][n, :])
    var_charge = value.(m[:stor_charge_use][n, :])
    prevs = []
    for t_inv ∈ strategic_periods(𝒯)
        𝒯ʳᵖ = [(nothing, t_inv)]
        has_repr_periods(𝒯) && (𝒯ʳᵖ = collect(withprev(repr_periods(t_inv))))
        for (t_rp_prev, t_rp) ∈ 𝒯ʳᵖ
            𝒯ˢᶜ = [t_rp]
            operational_type(t_rp) <: OperationalScenarios && (𝒯ˢᶜ = opscenarios(t_rp))
            for t_sc ∈ 𝒯ˢᶜ, (t_prev, t) ∈ withprev(t_sc)
                if !isnothing(t_prev)
                    prev = var_prev[t_prev]
                elseif isnothing(t_rp_prev)
                    prev = var_prev_sp[t_inv]
                else
                    t_first = first(t_rp_prev)
                    prev =
                        var_prev[t_first] - η_in * var_charge[t_first] * duration(t_first) +
                        value(m[:bat_use_rp][n, t_rp_prev])
                end
                push!(prevs, t => prev)
            end
        end
    end
    return prevs
end

# Test that the fields of the `AbstractBattery` nodes are correctly checked
@testset "Check functions" begin
    # Set the global to true to suppress the error message
    EMB.TEST_ENV = true

    # Test the method for an `AbstractBattery`
    # - EMB.check_node(n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel, check_timeprofiles::Bool)
    @testset "AbstractBattery" begin
        # Test that the default checks are called through a negative capacity
        level = StorCapOpexFixed(FixedProfile(-10), FixedProfile(1))
        @test_throws AssertionError bat_model(; level)

        # Test that the values of the input efficiencies must be in the range (0, 1]
        for val ∈ [0, 1.2]
            @test_throws AssertionError bat_model(; input = Dict(power => val))
        end

        # Test that the values of the output efficiencies must be in the range (0, 1]
        for val ∈ [0, 1.2]
            @test_throws AssertionError bat_model(; output = Dict(power => val))
        end

        # Test that the battery life is checked
        bat_life = CycleLife(0, 0.75, FixedProfile(5))
        @test_throws AssertionError bat_model(; bat_life)
    end

    # Test the method for a `ReserveBattery`
    # - EMB.check_node(n::ReserveBattery, 𝒯::TimeStructure, modeltype::EnergyModel, check_timeprofiles::Bool)
    @testset "ReserveBattery" begin
        bat_type = ReserveBattery

        # Test that the default checks are called through a negative capacity
        level = StorCapOpexFixed(FixedProfile(-10), FixedProfile(1))
        @test_throws AssertionError bat_model(; bat_type, level)

        # Test that the values of the input efficiencies must be in the range (0, 1]
        for val ∈ [0, 1.2]
            @test_throws AssertionError bat_model(; bat_type, input = Dict(power => val))
        end

        # Test that the values of the output efficiencies must be in the range (0, 1]
        for val ∈ [0, 1.2]
            @test_throws AssertionError bat_model(; bat_type, output = Dict(power => val))
        end

        # Test that the battery life is checked
        bat_life = CycleLife(0, 0.75, FixedProfile(5))
        @test_throws AssertionError bat_model(; bat_type, bat_life)

        # Test that the reserve resources cannot be part of the inputs and outputs, with
        # the second reserve resource violating
        reserve_up = [res_up, res_up_2]
        input = Dict(power => 0.8, res_up_2 => 1)
        @test_throws AssertionError bat_model(; bat_type, reserve_up, input)
        output = Dict(power => 0.5, res_up_2 => 1)
        @test_throws AssertionError bat_model(; bat_type, reserve_up, output)
        reserve_down = [res_down, res_down_2]
        input = Dict(power => 0.8, res_down_2 => 1)
        @test_throws AssertionError bat_model(; bat_type, reserve_down, input)
        output = Dict(power => 0.5, res_down_2 => 1)
        @test_throws AssertionError bat_model(; bat_type, reserve_down, output)
    end

    # Test the function shared by both methods
    # - EMRP.check_battery_life(n::AbstractBattery, bat_life::CycleLife, 𝒯::TimeStructure, modeltype::EnergyModel, check_timeprofiles::Bool)
    @testset "check_battery_life" begin
        # Test that the number of cycles must be positive
        bat_life = CycleLife(0, 0.75, FixedProfile(5))
        @test_throws AssertionError bat_model(; bat_life)

        # Test that the degradation must be in the range (0, 1]
        for degradation ∈ [0, 1.2]
            bat_life = CycleLife(3, degradation, FixedProfile(5))
            @test_throws AssertionError bat_model(; bat_life)
        end

        # Test that the initial usage must not be negative
        bat_life = CycleLife(3, 0.75, FixedProfile(5), -1)
        @test_throws AssertionError bat_model(; bat_life)

        # Test that the initial usage in equivalent full cycles must not exceed the number
        # of cycles
        bat_life = CycleLife(3, 0.75, FixedProfile(5), 4)
        @test_throws AssertionError bat_model(; bat_life)

        # Test that the stack cost must be positive, also in a later strategic period
        bat_life = CycleLife(3, 0.75, StrategicProfile([5, 0]))
        @test_throws AssertionError bat_model(; bat_life)

        # Test that the stack cost is checked for the strategic periods of the time
        # structure
        bat_life = CycleLife(3, 0.75, StrategicProfile([5]))
        @test_throws AssertionError bat_model(; bat_life)

        # Test that the stack cost must be accessible through a strategic period
        bat_life = CycleLife(3, 0.75, OperationalProfile([5, 5, 5]))
        @test_throws AssertionError bat_model(; bat_life)
    end

    # Set the global to false to allow for error messages again
    EMB.TEST_ENV = false
end

# Test that the utility functions of the `AbstractBattery` nodes return the correct values
@testset "Utility functions" begin
    # Create the nodes with and without a limited lifetime and a time structure for the
    # indexed extraction functions
    𝒯 = TwoLevel(2, 1, SimpleTimes(3, 2); op_per_strat = 6)
    𝒯ᴵⁿᵛ = strategic_periods(𝒯)
    stack = StrategicProfile([4, 5])
    life = CycleLife(3, 0.75, stack)
    opex_level = StrategicProfile([1, 2])
    bat_charge = StorCapOpexFixed(FixedProfile(20), FixedProfile(0.5))
    bat_level = StorCapOpexFixed(FixedProfile(10), opex_level)
    bat_discharge = StorCapOpexFixed(FixedProfile(1.5), FixedProfile(4))
    input = Dict(power => 0.8)
    output = Dict(power => 0.5)
    args = ("battery", bat_charge, bat_level, bat_discharge, power, input, output)
    nodes = [
        bat_node(bat_type, CyclicStrategic, (args..., life))
    for bat_type ∈ bat_types]
    nodes_inf = [
        bat_node(bat_type, CyclicStrategic, (args..., InfLife()))
    for bat_type ∈ bat_types]

    @testset "Identification functions" begin
        # Functions of EnergyModelsBase
        @test all(EMB.has_input(n) for n ∈ nodes)
        @test all(EMB.has_output(n) for n ∈ nodes)
        @test all(!EMB.has_capacity(n) for n ∈ nodes)
        @test all(EMB.has_opex(n) for n ∈ nodes)
        @test all(EMB.has_charge(n) for n ∈ nodes)
        @test all(EMB.has_charge_cap(n) for n ∈ nodes)
        @test all(EMB.has_charge_OPEX_fixed(n) for n ∈ nodes)
        @test all(!EMB.has_charge_OPEX_var(n) for n ∈ nodes)
        @test all(EMB.has_discharge(n) for n ∈ nodes)
        @test all(EMB.has_discharge_cap(n) for n ∈ nodes)
        @test all(EMB.has_discharge_OPEX_fixed(n) for n ∈ nodes)
        @test all(!EMB.has_discharge_OPEX_var(n) for n ∈ nodes)
        @test all(EMB.has_level_OPEX_fixed(n) for n ∈ nodes)
        @test all(!EMB.has_level_OPEX_var(n) for n ∈ nodes)
        @test all(!EMB.has_emissions(n) for n ∈ nodes)

        # New functions of the package
        @test all(EMRP.has_degradation(n) for n ∈ nodes)
        @test all(!EMRP.has_degradation(n) for n ∈ nodes_inf)
    end

    @testset "Extraction functions" begin
        @testset "$(nameof(typeof(n)))" for n ∈ nodes
            # Functions of EnergyModelsBase
            @test isa(charge(n), StorCapOpexFixed)
            @test capacity(charge(n)) == FixedProfile(20)
            @test all(capacity(charge(n), t) == 20 for t ∈ 𝒯)
            @test opex_fixed(charge(n)) == FixedProfile(0.5)
            @test all(opex_fixed(charge(n), t_inv) == 0.5 for t_inv ∈ 𝒯ᴵⁿᵛ)
            @test isa(level(n), StorCapOpexFixed)
            @test capacity(level(n)) == FixedProfile(10)
            @test all(capacity(level(n), t) == 10 for t ∈ 𝒯)
            @test opex_fixed(level(n)) == opex_level
            @test all(opex_fixed(level(n), t_inv) == opex_level[t_inv] for t_inv ∈ 𝒯ᴵⁿᵛ)
            @test isa(discharge(n), StorCapOpexFixed)
            @test capacity(discharge(n)) == FixedProfile(1.5)
            @test all(capacity(discharge(n), t) == 1.5 for t ∈ 𝒯)
            @test opex_fixed(discharge(n)) == FixedProfile(4)
            @test all(opex_fixed(discharge(n), t_inv) == 4 for t_inv ∈ 𝒯ᴵⁿᵛ)
            @test inputs(n) == [power]
            @test inputs(n, power) == 0.8
            @test storage_resource(n) == power
            @test isempty(node_data(n))

            # New functions of the package
            @test EMRP.battery_life(n) == life
            @test EMRP.cycles(n) == 3
            @test EMRP.degradation(n) == 0.75
            @test EMRP.stack_cost(n) == stack
            @test all(EMRP.stack_cost(n, t_inv) == stack[t_inv] for t_inv ∈ 𝒯ᴵⁿᵛ)
            @test EMRP.usage_init(n) == 0
        end

        @testset "$(nameof(typeof(n))) - InfLife" for n ∈ nodes_inf
            # New functions of the package
            @test isa(EMRP.battery_life(n), InfLife)
            @test isnothing(EMRP.cycles(n))
            @test isnothing(EMRP.degradation(n))
            @test isnothing(EMRP.stack_cost(n))
            @test all(isnothing(EMRP.stack_cost(n, t_inv)) for t_inv ∈ 𝒯ᴵⁿᵛ)
            @test EMRP.usage_init(n) == 0
        end

        # Functions of EnergyModelsBase for a `Battery`
        @test outputs(nodes[1]) == [power]
        @test outputs(nodes[1], power) == 0.5

        # New methods of the package for functions of EnergyModelsBase (reserve resources
        # are outputs of a `ReserveBattery` with value 0)
        @test issetequal(outputs(nodes[2]), [power, res_up, res_down])
        @test outputs(nodes[2], power) == 0.5
        @test all(outputs(nodes[2], p) == 0 for p ∈ [res_up, res_down])

        # New functions of the package
        @test EMRP.cycles(life) == 3
        @test EMRP.degradation(life) == 0.75
        @test EMRP.stack_cost(life) == stack
        @test all(EMRP.stack_cost(life, t_inv) == stack[t_inv] for t_inv ∈ 𝒯ᴵⁿᵛ)
        @test isnothing(EMRP.cycles(InfLife()))
        @test isnothing(EMRP.degradation(InfLife()))
        @test isnothing(EMRP.stack_cost(InfLife()))
        @test all(isnothing(EMRP.stack_cost(InfLife(), t_inv)) for t_inv ∈ 𝒯ᴵⁿᵛ)
        @test EMRP.usage_init(life) == 0
        @test EMRP.usage_init(InfLife()) == 0

        # The initial usage of a `CycleLife` with the field `init`
        life_init = CycleLife(3, 0.75, stack, 2.5)
        @test EMRP.usage_init(life_init) == 2.5
        @test EMRP.usage_init(bat_node(Battery, CyclicStrategic, (args..., life_init))) == 2.5
        @test EMRP.reserve_up(nodes[2]) == [res_up]
        @test EMRP.reserve_down(nodes[2]) == [res_down]
    end
end

# Test that all constructors of the `AbstractBattery` nodes result in the same node
@testset "Constructor methods" begin
    args = (
        "battery",
        StorCapOpexFixed(FixedProfile(20), FixedProfile(0.5)),
        StorCapOpexFixed(FixedProfile(10), StrategicProfile([1, 2])),
        StorCapOpexFixed(FixedProfile(1.5), FixedProfile(4)),
        power,
        Dict(power => 0.8),
        Dict(power => 0.5),
        CycleLife(3, 0.75, FixedProfile(5)),
    )
    data = ExtensionData[]

    @testset "CycleLife" begin
        # Test that the constructor without `init` sets an initial usage of 0
        life_def = CycleLife(3, 0.75, FixedProfile(5))
        life_ref = CycleLife(3, 0.75, FixedProfile(5), 0)
        @test all(
            getproperty(life_def, field) == getproperty(life_ref, field)
        for field ∈ fieldnames(CycleLife))
        @test life_def.init == 0

        # Test that the constructor without `init` converts its arguments
        life_conv = CycleLife(3.0, 1, FixedProfile(5))
        @test isa(life_conv.cycles, Int) && life_conv.cycles == 3
        @test isa(life_conv.degradation, Float64) && life_conv.degradation == 1
        @test isa(life_conv.init, Float64) && life_conv.init == 0
    end

    @testset "$(nameof(bat_type))" for bat_type ∈ bat_types
        fnames = fieldnames(bat_type)

        # Test the constructor without `data` against the inner constructor
        n_ref = bat_node(bat_type, CyclicStrategic, args, data)
        n_def = bat_node(bat_type, CyclicStrategic, args)
        @test all(
            getproperty(n_def, field) == getproperty(n_ref, field)
        for field ∈ fnames)
    end
end

# Test that the constraints of the `AbstractBattery` nodes are correctly implemented
@testset "Constraint implementation" begin
    function bat_standard_test(m, case)
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)
        𝒯ᴵⁿᵛ = strategic_periods(𝒯)
        has_life = isa(EMRP.battery_life(n), CycleLife)
        # The relative reduction of the level capacity per unit of previous usage
        red = has_life ? EMRP.degradation(n) / EMRP.cycles(n) : 0

        # Reassign the values of the variables
        var_charge = value.(m[:stor_charge_use][n, :])
        var_discharge = value.(m[:stor_discharge_use][n, :])
        var_level = value.(m[:stor_level][n, :])
        var_level_inst = value.(m[:stor_level_inst][n, :])
        var_charge_inst = value.(m[:stor_charge_inst][n, :])
        var_discharge_inst = value.(m[:stor_discharge_inst][n, :])
        var_prev = value.(m[:bat_prev_use][n, :])
        var_use_sp = value.(m[:bat_use_sp][n, :])
        var_prev_sp = value.(m[:bat_prev_use_sp][n, :])

        # Efficiencies of the charge and the discharge
        η_in = inputs(n, power)
        η_out = outputs(n, power)

        # Test that the usage variables exist for all periods, that the usage in
        # representative periods only exists with representative periods, and that the
        # binary stack replacement only exists with a limited lifetime
        # - EMB.variables_node(m, 𝒩::Vector{<:AbstractBattery}, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test length(m[:bat_prev_use]) == length(𝒯)
        @test length(m[:bat_prev_use_sp]) == length(𝒯ᴵⁿᵛ)
        @test length(m[:bat_use_sp]) == length(𝒯ᴵⁿᵛ)
        @test haskey(object_dictionary(m), :bat_use_rp) == has_repr_periods(𝒯)
        has_repr_periods(𝒯) && @test length(m[:bat_use_rp]) == length(repr_periods(𝒯))
        @test length(m[:bat_stack_replace_b]) == (has_life ? length(𝒯ᴵⁿᵛ) : 0)
        if has_life
            @test all(
                is_binary(m[:bat_stack_replace_b][n, t_inv])
            for t_inv ∈ 𝒯ᴵⁿᵛ)
        end

        # Test that the change of the level is the charge times the input efficiency minus
        # the discharge divided by the output efficiency
        # - EMB.constraints_level_aux(m, n::AbstractBattery, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel)
        @test all(
            isapprox(
                value(m[:stor_level_Δ_op][n, t]),
                η_in * var_charge[t] - var_discharge[t] / η_out;
                atol = TEST_ATOL,
            )
        for t ∈ 𝒯)

        # Test that the level is reduced by the degradation and that charge and discharge
        # stay below their installed capacity
        # - EMB.constraints_capacity(m, n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test all(var_level[t] ⪅ var_level_inst[t] - red * var_prev[t] for t ∈ 𝒯)
        @test all(var_charge[t] ⪅ var_charge_inst[t] for t ∈ 𝒯)
        @test all(var_discharge[t] ⪅ var_discharge_inst[t] for t ∈ 𝒯)

        # Test that the usage in a strategic period is the charge weighted with the input
        # efficiency and the scaling to the strategic period
        # - EMRP.constraints_usage(m, n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test all(
            isapprox(
                var_use_sp[t_inv],
                sum(
                    η_in * var_charge[t] * EMB.scale_op_sp(t_inv, t)
                for t ∈ t_inv);
                atol = TEST_ATOL,
            )
        for t_inv ∈ 𝒯ᴵⁿᵛ)

        # Test that the previous usage is fixed to the initial usage (`init` times the level
        # capacity for a `CycleLife` and 0 otherwise) in the first strategic period and the
        # previous usage plus the usage over the previous strategic period in the following
        # ones, unless the stack is replaced
        # - EMRP.constraints_usage_sp(m, n::AbstractBattery, prev_pers::PreviousPeriods{Nothing, Nothing, Nothing}, t_inv::TS.AbstractStrategicPeriod, modeltype::EnergyModel)
        # - EMRP.constraints_usage_sp(m, n::AbstractBattery, prev_pers::PreviousPeriods{<:TS.AbstractStrategicPeriod, Nothing, Nothing}, t_inv::TS.AbstractStrategicPeriod, modeltype::EnergyModel)
        # - EMRP.replace_disjunct(m, n::AbstractBattery, bat_life::AbstractBatteryLife, prev_pers::PreviousPeriods, t_inv::TS.AbstractStrategicPeriod, modeltype::EnergyModel)
        @test is_fixed(m[:bat_prev_use_sp][n, first(𝒯ᴵⁿᵛ)])
        @test isapprox(
            var_prev_sp[first(𝒯ᴵⁿᵛ)],
            EMRP.usage_init(n) * capacity(level(n), first(𝒯ᴵⁿᵛ));
            atol = TEST_ATOL,
        )
        @test all(
            isapprox(
                var_prev_sp[t_inv],
                (1 - (has_life ? value(m[:bat_stack_replace_b][n, t_inv]) : 0)) * (
                    var_prev_sp[t_inv_prev] +
                    var_use_sp[t_inv_prev] * duration_strat(t_inv_prev)
                );
                atol = TEST_ATOL,
            )
        for (t_inv_prev, t_inv) ∈ withprev(𝒯ᴵⁿᵛ) if !isnothing(t_inv_prev))

        # Test that the cycles limit the usage over the lifetime of the stack
        # - EMRP.constraints_usage(m, n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
        if has_life
            @test all(
                EMRP.cycles(n) * var_level_inst[last(t_inv)] ⪆
                    var_prev_sp[t_inv] + var_use_sp[t_inv] * duration_strat(t_inv)
            for t_inv ∈ 𝒯ᴵⁿᵛ)
        end

        # Test that the usage in a representative period is the charge weighted with the
        # input efficiency and the scaling to the strategic period
        # - EMRP.constraints_usage_iterate(m, n::AbstractBattery, prev_pers::PreviousPeriods, cyclic_pers::CyclicPeriods, t_inv::TS.AbstractStrategicPeriod, per, ::Type{<:RepresentativePeriods}, modeltype::EnergyModel)
        if has_repr_periods(𝒯)
            var_use_rp = value.(m[:bat_use_rp][n, :])
            @test all(
                isapprox(
                    var_use_rp[t_rp],
                    sum(
                        η_in * var_charge[t] * EMB.scale_op_sp(t_inv, t)
                    for t ∈ t_rp);
                    atol = TEST_ATOL,
                )
            for t_inv ∈ 𝒯ᴵⁿᵛ for t_rp ∈ repr_periods(t_inv))
        end

        # Test that the previous usage in each operational period is the previous usage
        # before the period plus the charge in the period, where the previous usage before
        # the first period follows from the strategic period or the previous
        # representative period
        # - EMRP.constraints_usage_iterate(m, n::AbstractBattery, prev_pers::PreviousPeriods, cyclic_pers::CyclicPeriods, t_inv::TS.AbstractStrategicPeriod, per, ::Type{<:SimpleTimes}, modeltype::EnergyModel)
        # - EMRP.previous_usage(m, n::AbstractBattery, t_inv::TS.AbstractStrategicPeriod, prev_pers::PreviousPeriods, modeltype::EnergyModel)
        @test all(
            isapprox(
                var_prev[t],
                prev_before + η_in * var_charge[t] * duration(t);
                atol = TEST_ATOL,
            )
        for (t, prev_before) ∈ bat_prev_before(m, n, 𝒯))

        # Test that the fixed OPEX are the fixed OPEX of the installed capacities plus the
        # stack cost of a replacement per unit of level capacity, spread over the duration
        # - EMB.constraints_opex_fixed(m, n::AbstractBattery, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        function opex_fix(t_inv)
            t = first(t_inv)
            opex = 0.0
            if EMB.has_level_OPEX_fixed(n)
                opex += var_level_inst[t] * opex_fixed(level(n), t_inv)
            end
            if EMB.has_charge_OPEX_fixed(n)
                opex += var_charge_inst[t] * opex_fixed(charge(n), t_inv)
            end
            if EMB.has_discharge_OPEX_fixed(n)
                opex += var_discharge_inst[t] * opex_fixed(discharge(n), t_inv)
            end
            if has_life
                cap = if EMI.has_investment(n, :level)
                    value(m[:stor_level_current][n, t_inv])
                else
                    capacity(level(n), t_inv)
                end
                opex +=
                    cap * value(m[:bat_stack_replace_b][n, t_inv]) *
                    EMRP.stack_cost(n, t_inv) / duration_strat(t_inv)
            end
            return opex
        end
        @test all(
            isapprox(value(m[:opex_fixed][n, t_inv]), opex_fix(t_inv); atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)

        if isa(n, ReserveBattery)

            # Reassign the values of the variables
            var_res_up = value.(m[:bat_res_up][n, :])
            var_res_down = value.(m[:bat_res_down][n, :])
            var_out = value.(m[:flow_out][n, :, :])

            # Test that the reserves are declared for all periods
            # - EMB.variables_node(m, 𝒩::Vector{<:ReserveBattery}, 𝒯::TimeStructure, modeltype::EnergyModel)
            @test length(m[:bat_res_up]) == length(𝒯)
            @test length(m[:bat_res_down]) == length(𝒯)

            # Test that the reserves can be delivered through the discharge and charge
            # capacity and the level
            # - EMRP.constraints_reserve(m, n::ReserveBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
            @test all(
                var_discharge[t] - var_charge[t] + var_res_up[t] ⪅ var_discharge_inst[t]
            for t ∈ 𝒯)
            @test all(
                var_charge[t] - var_discharge[t] + var_res_down[t] ⪅ var_charge_inst[t]
            for t ∈ 𝒯)
            @test all(
                var_level[t] + var_res_down[t] ⪅ var_level_inst[t] - red * var_prev[t]
            for t ∈ 𝒯)
            @test all(var_level[t] ⪆ var_res_up[t] for t ∈ 𝒯)

            # Test that the outlet flows of the reserves are the reserves and that the
            # outlet flow of the stored resource is the discharge
            # - EMB.constraints_flow_out(m, n::ReserveBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
            @test all(
                isapprox(var_out[t, res_up], var_res_up[t]; atol = TEST_ATOL)
            for t ∈ 𝒯)
            @test all(
                isapprox(var_out[t, res_down], var_res_down[t]; atol = TEST_ATOL)
            for t ∈ 𝒯)
            @test all(
                isapprox(var_out[t, power], var_discharge[t]; atol = TEST_ATOL)
            for t ∈ 𝒯)
        else
            # Test that the reserves are not declared for a `Battery`
            # - EMB.variables_node(m, 𝒩::Vector{<:ReserveBattery}, 𝒯::TimeStructure, modeltype::EnergyModel)
            @test !haskey(object_dictionary(m), :bat_res_up)
            @test !haskey(object_dictionary(m), :bat_res_down)
        end
    end

    # Create, optimize, and test the model through the standard tests
    bat_optimize =
        (; kwargs...) -> element_optimize(bat_model, bat_standard_test; kwargs...)

    # Declare the battery lives and the investment model of the cases (stack cost of 5 per
    # unit of level capacity without and 1.5 with a replacement)
    life_keep = CycleLife(3, 0.75, FixedProfile(5))
    life_replace = CycleLife(3, 0.75, FixedProfile(1.5))
    inv_modeltype = InvestmentModel(
        Dict(co2 => FixedProfile(100)),
        Dict(co2 => FixedProfile(0)),
        co2,
        0.0,
    )

    @testset "Base case - $(nameof(bat_type))" for bat_type ∈ bat_types
        m, case, modeltype = bat_optimize(; bat_type)
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)
        𝒯ᴵⁿᵛ = strategic_periods(𝒯)

        # Test the charge (the discharge capacity is fully used)
        # Sp1: charging costs 20 / 0.8 = 25 per unit of level in period 1, below the
        #      savings of 120 * 0.5 = 60 in period 2 and 60 * 0.5 = 30 in period 3, so the
        #      6 and 3 units of level dischargeable at 1.5 are charged at 9 / 0.8
        # Sp2: charging costs 30 / 0.8 = 37.5, below the saving of 45 in period 2, above
        #      the saving of 35 in period 3
        # - EMB.constraints_level_aux(m, n::AbstractBattery, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel)
        exp_charge = StrategicProfile([
            OperationalProfile([11.25, 0, 0]),
            OperationalProfile([7.5, 0, 0]),
        ])
        @test all(
            isapprox(value(m[:stor_charge_use][n, t]), exp_charge[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test that the inflow is the charge
        # - EMB.constraints_flow_in(m, n::Storage, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test all(
            isapprox(value(m[:flow_in][n, t, power]), exp_charge[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the discharge
        # Sp1: 1.5 in periods 2 and 3 (level charged for the discharge capacity only)
        # Sp2: 1.5 in period 2
        # - EMB.constraints_capacity(m, n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
        exp_discharge = StrategicProfile([
            OperationalProfile([0, 1.5, 1.5]),
            OperationalProfile([0, 1.5, 0]),
        ])
        @test all(
            isapprox(
                value(m[:stor_discharge_use][n, t]),
                exp_discharge[t];
                atol = TEST_ATOL,
            )
        for t ∈ 𝒯)

        # Test that the outflow of a `Battery` is the discharge
        # - EMB.constraints_flow_out(m, n::Storage, 𝒯::TimeStructure, modeltype::EnergyModel)
        if isa(n, Battery)
            @test all(
                isapprox(
                    value(m[:flow_out][n, t, power]),
                    exp_discharge[t];
                    atol = TEST_ATOL,
                )
            for t ∈ 𝒯)
        end

        # Test the change of the level (the level is only fixed up to an offset in a cyclic
        # strategic period)
        # Sp1: 0.8 * 11.25 = 9 in period 1, -2 * 1.5 = -3 in periods 2 and 3
        # Sp2: 0.8 * 7.5 = 6 in period 1, -3 in period 2
        # - EMB.constraints_level_aux(m, n::AbstractBattery, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel)
        exp_val = StrategicProfile([
            OperationalProfile([9, -3, -3]),
            OperationalProfile([6, -3, 0]),
        ])
        @test all(
            isapprox(value(m[:stor_level_Δ_op][n, t]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the usage in the strategic periods
        # Sp1: charge of 11.25 * 0.8 = 9 in period 1, no previous usage
        # Sp2: charge of 7.5 * 0.8 = 6 in period 1, previous usage of 9 repeated for the 2
        #      years of Sp1
        # - EMRP.constraints_usage(m, n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
        exp_val = StrategicProfile([9, 6])
        @test all(
            isapprox(value(m[:bat_use_sp][n, t_inv]), exp_val[t_inv]; atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)
        exp_val = StrategicProfile([0, 18])
        @test all(
            isapprox(
                value(m[:bat_prev_use_sp][n, t_inv]),
                exp_val[t_inv];
                atol = TEST_ATOL,
            )
        for t_inv ∈ 𝒯ᴵⁿᵛ)

        # Test the previous usage in the operational periods (constant after the charge in
        # period 1)
        # Sp1: usage of 9 in period 1
        # Sp2: previous usage of 18 plus usage of 6 in period 1
        # - EMRP.previous_usage(m, n::AbstractBattery, t_inv::TS.AbstractStrategicPeriod, prev_pers::PreviousPeriods, modeltype::EnergyModel)
        # - EMRP.constraints_usage_iterate(m, n::AbstractBattery, prev_pers::PreviousPeriods, cyclic_pers::CyclicPeriods, t_inv::TS.AbstractStrategicPeriod, per, ::Type{<:SimpleTimes}, modeltype::EnergyModel)
        exp_val = StrategicProfile([
            OperationalProfile([9, 9, 9]),
            OperationalProfile([24, 24, 24]),
        ])
        @test all(
            isapprox(value(m[:bat_prev_use][n, t]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the fixed OPEX (installed capacities times the fixed OPEX of each)
        # Sp1: 10 * 1 + 20 * 0.5 + 1.5 * 4
        # Sp2: 10 * 2 + 20 * 0.5 + 1.5 * 4
        # - EMB.constraints_opex_fixed(m, n::AbstractBattery, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        exp_val = StrategicProfile([26, 36])
        @test all(
            isapprox(value(m[:opex_fixed][n, t_inv]), exp_val[t_inv]; atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)

        # Test that the variable OPEX is 0, as the battery has no variable OPEX
        # - EMB.constraints_opex_var(m, n::Storage, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        @test all(
            isapprox(value(m[:opex_var][n, t_inv]), 0; atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)

        # Test that the installed capacities are fixed to the capacities of the node
        # - EMB.constraints_capacity(m, n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test all(is_fixed(m[:stor_level_inst][n, t]) for t ∈ 𝒯)
        @test all(value(m[:stor_level_inst][n, t]) == 10 for t ∈ 𝒯)
        @test all(is_fixed(m[:stor_charge_inst][n, t]) for t ∈ 𝒯)
        @test all(value(m[:stor_charge_inst][n, t]) == 20 for t ∈ 𝒯)
        @test all(is_fixed(m[:stor_discharge_inst][n, t]) for t ∈ 𝒯)
        @test all(value(m[:stor_discharge_inst][n, t]) == 1.5 for t ∈ 𝒯)

        # Test the objective
        # Sp1: source 20 * 15.25 + 120 * 2 * 6.5 + 60 * 4.5 = 2135, fixed OPEX 26
        # Sp2: source 30 * 11.5 + 90 * 2 * 6.5 + 70 * 6 = 1935, fixed OPEX 36
        @test objective_value(m) ≈ -(2 * 2161 + 3 * 1971)
    end

    @testset "CycleLife without stack replacement" begin
        # Battery life of 3 cycles with a capacity reduction of 0.75, i.e., 0.25 per unit of
        # previous usage, and a stack cost of 5 that is not paid
        m, case, modeltype = bat_optimize(; bat_life = life_keep)
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)
        𝒯ᴵⁿᵛ = strategic_periods(𝒯)

        # Test the charge
        # The usage u1 in Sp1 and u2 in Sp2 is limited by the level capacity in Sp2, 10 -
        # 0.25 * (2 * u1 + u2) >= u2, and by the cycles, 3 * 10 >= 2 * u1 + 3 * u2; both
        # bind at the profit maximum 70 * 6 + 10 * a3 + 22.5 * u2 with u1 = 6 + a3 (savings
        # per unit of level times the duration of the strategic period): a3 = 1.5, u2 = 5
        # Sp1: 7.5 units of level charged, 6 for period 2 and 1.5 for period 3
        # Sp2: 5 units of level charged
        # - EMB.constraints_capacity(m, n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
        exp_val = StrategicProfile([
            OperationalProfile([9.375, 0, 0]),
            OperationalProfile([6.25, 0, 0]),
        ])
        @test all(
            isapprox(value(m[:stor_charge_use][n, t]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the change of the level and the level in Sp2
        # Sp1: 0.8 * 9.375 = 7.5, discharge of 1.5 in period 2 and 0.75 in period 3 give
        #      -3 and -1.5
        # Sp2: 0.8 * 6.25 = 5 and discharge of 1.25 gives -2.5; the level of 5 after
        #      charging is pinned by 10 - 0.25 * (2 * 7.5 + 5) = 5, and the cycles are used
        #      completely, 3 * 10 = 2 * 7.5 + 3 * 5
        # - EMRP.capacity_reduction(m, n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
        # - EMRP.capacity_reduction(m, n::AbstractBattery, bat_life::CycleLife, 𝒯::TimeStructure, modeltype::EnergyModel)
        # - EMRP.constraints_usage(m, n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
        exp_val = StrategicProfile([
            OperationalProfile([7.5, -3, -1.5]),
            OperationalProfile([5, -2.5, 0]),
        ])
        @test all(
            isapprox(value(m[:stor_level_Δ_op][n, t]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)
        t_inv_last = last(𝒯ᴵⁿᵛ)
        exp_val = OperationalProfile([5, 0, 0])
        @test all(
            isapprox(value(m[:stor_level][n, t]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ t_inv_last)

        # Test the usage and the previous usage
        # Sp1: charge of 7.5 in period 1
        # Sp2: previous usage of 2 * 7.5 = 15 plus usage of 5
        # - EMRP.constraints_usage(m, n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
        exp_val = StrategicProfile([7.5, 5])
        @test all(
            isapprox(value(m[:bat_use_sp][n, t_inv]), exp_val[t_inv]; atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)
        exp_val = StrategicProfile([
            OperationalProfile([7.5, 7.5, 7.5]),
            OperationalProfile([20, 20, 20]),
        ])
        @test all(
            isapprox(value(m[:bat_prev_use][n, t]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test that the battery stack is not replaced
        # - EMRP.constraints_usage_sp(m, n::AbstractBattery, prev_pers::PreviousPeriods{<:TS.AbstractStrategicPeriod, Nothing, Nothing}, t_inv::TS.AbstractStrategicPeriod, modeltype::EnergyModel)
        @test all(
            isapprox(value(m[:bat_stack_replace_b][n, t_inv]), 0; atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)
    end

    @testset "CycleLife with initial usage" begin
        # Same battery life as `life_keep` after 0.3 equivalent full cycles, e.g., the usage
        # of earlier years, which is an initial usage of 0.3 * 10 = 3 for the level capacity
        # of 10
        life_init = CycleLife(3, 0.75, FixedProfile(5), 0.3)
        m, case, modeltype = bat_optimize(; bat_life = life_init)
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)
        𝒯ᴵⁿᵛ = strategic_periods(𝒯)

        # Test the charge
        # The constraints of `life_keep` change by the initial usage: the level capacity in
        # Sp2, 10 - 0.25 * (3 + 2 * u1 + u2) >= u2, and the cycles, 3 * 10 >= 3 + 2 * u1 +
        # 3 * u2. Both bind at the profit maximum, u1 = 6 and u2 = 5, so that Sp1 only
        # charges the 6 units of level that are discharged in period 2 (a unit more in Sp1
        # gains 10 but costs 15 in Sp2)
        # Sp1: 6 units of level charged
        # Sp2: 5 units of level charged
        # - EMRP.constraints_usage_sp(m, n::AbstractBattery, prev_pers::PreviousPeriods{Nothing, Nothing, Nothing}, t_inv::TS.AbstractStrategicPeriod, modeltype::EnergyModel)
        exp_val = StrategicProfile([
            OperationalProfile([7.5, 0, 0]),
            OperationalProfile([6.25, 0, 0]),
        ])
        @test all(
            isapprox(value(m[:stor_charge_use][n, t]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the change of the level and the level in Sp2
        # Sp1: 0.8 * 7.5 = 6, discharge of 1.5 in period 2 gives -3 (the level capacity of
        #      10 - 0.25 * (3 + 6) = 7.75 is not binding)
        # Sp2: 0.8 * 6.25 = 5 and discharge of 1.25 gives -2.5; the level of 5 after
        #      charging is pinned by the degraded capacity 10 - 0.25 * (3 + 2 * 6 + 5) = 5
        # - EMRP.capacity_reduction(m, n::AbstractBattery, bat_life::CycleLife, 𝒯::TimeStructure, modeltype::EnergyModel)
        exp_val = StrategicProfile([
            OperationalProfile([6, -3, 0]),
            OperationalProfile([5, -2.5, 0]),
        ])
        @test all(
            isapprox(value(m[:stor_level_Δ_op][n, t]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)
        t_inv_last = last(𝒯ᴵⁿᵛ)
        exp_val = OperationalProfile([5, 0, 0])
        @test all(
            isapprox(value(m[:stor_level][n, t]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ t_inv_last)

        # Test the usage and the previous usage
        # Sp1: charge of 6 in period 1, previous usage of 0.3 * 10 = 3 from the initial usage
        # Sp2: previous usage of 3 + 2 * 6 = 15 plus usage of 5
        # - EMRP.constraints_usage_sp(m, n::AbstractBattery, prev_pers::PreviousPeriods{Nothing, Nothing, Nothing}, t_inv::TS.AbstractStrategicPeriod, modeltype::EnergyModel)
        exp_val = StrategicProfile([6, 5])
        @test all(
            isapprox(value(m[:bat_use_sp][n, t_inv]), exp_val[t_inv]; atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)
        exp_val = StrategicProfile([3, 15])
        @test all(
            isapprox(value(m[:bat_prev_use_sp][n, t_inv]), exp_val[t_inv]; atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)
        exp_val = StrategicProfile([
            OperationalProfile([9, 9, 9]),
            OperationalProfile([20, 20, 20]),
        ])
        @test all(
            isapprox(value(m[:bat_prev_use][n, t]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test that the cycles are used completely in Sp2, 3 * 10 = 15 + 3 * 5, while the
        # bound in Sp1 is not binding, 3 * 10 > 3 + 2 * 6
        # - EMRP.constraints_usage(m, n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test isapprox(
            EMRP.cycles(n) * value(m[:stor_level_inst][n, last(t_inv_last)]),
            value(m[:bat_prev_use_sp][n, t_inv_last]) +
            value(m[:bat_use_sp][n, t_inv_last]) * duration_strat(t_inv_last);
            atol = TEST_ATOL,
        )

        # Test that the battery stack is not replaced
        @test all(
            isapprox(value(m[:bat_stack_replace_b][n, t_inv]), 0; atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)

        # Test the objective
        # Sp1: source 2360 without the battery + 150 for charging - 360 for discharging
        #      = 2150, fixed OPEX 26
        # Sp2: source 1980 + 187.5 - 225 = 1942.5, fixed OPEX 36
        @test objective_value(m) ≈ -(2 * 2176 + 3 * 1978.5)
    end

    @testset "CycleLife with stack replacement" begin
        # Stack cost of 1.5 per unit of level capacity, i.e., 15, below the additional
        # profit of 27.5 of resetting the usage in Sp2
        m, case, modeltype = bat_optimize(; bat_life = life_replace)
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)
        𝒯ᴵⁿᵛ = strategic_periods(𝒯)

        # Test the charge
        # Sp1: the level in period 1 is limited by the degradation, 10 - 0.25 * u1 >= u1,
        #      to 8 (level pinned at 8, change of the level 8, -3, -2), of which 6 are
        #      discharged in period 2 and 2 in period 3
        # Sp2: the stack is replaced, so the usage is not limited by the usage in Sp1 and
        #      the level of 6 is only limited by the discharge capacity in period 2
        # - EMB.constraints_capacity(m, n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
        exp_val = StrategicProfile([
            OperationalProfile([10, 0, 0]),
            OperationalProfile([7.5, 0, 0]),
        ])
        @test all(
            isapprox(value(m[:stor_charge_use][n, t]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the replacement of the stack in Sp2 and that it resets the previous usage
        # Sp2: the previous usage is the usage of 6 in period 1
        # - EMRP.constraints_usage_sp(m, n::AbstractBattery, prev_pers::PreviousPeriods{<:TS.AbstractStrategicPeriod, Nothing, Nothing}, t_inv::TS.AbstractStrategicPeriod, modeltype::EnergyModel)
        # - EMRP.replace_disjunct(m, n::AbstractBattery, bat_life::CycleLife, prev_pers::PreviousPeriods, t_inv::TS.AbstractStrategicPeriod, modeltype::EnergyModel)
        exp_val = StrategicProfile([0, 1])
        @test all(
            isapprox(
                value(m[:bat_stack_replace_b][n, t_inv]),
                exp_val[t_inv];
                atol = TEST_ATOL,
            )
        for t_inv ∈ 𝒯ᴵⁿᵛ)
        @test all(
            isapprox(value(m[:bat_prev_use_sp][n, t_inv]), 0; atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)
        exp_val = StrategicProfile([
            OperationalProfile([8, 8, 8]),
            OperationalProfile([6, 6, 6]),
        ])
        @test all(
            isapprox(value(m[:bat_prev_use][n, t]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the fixed OPEX (includes the replacement of the stack in Sp2)
        # Sp1: 10 * 1 + 20 * 0.5 + 1.5 * 4
        # Sp2: 10 * 2 + 20 * 0.5 + 1.5 * 4 and the stack cost of 1.5 * 10 divided by the
        #      duration of 3
        # - EMB.constraints_opex_fixed(m, n::AbstractBattery, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        # - EMRP.multiplication_variables(m, n::AbstractBattery, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        # - EMRP.capacity_max(n::AbstractBattery, t_inv, modeltype::EnergyModel)
        exp_val = StrategicProfile([26, 36 + 1.5 * 10 / 3])
        @test all(
            isapprox(value(m[:opex_fixed][n, t_inv]), exp_val[t_inv]; atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)
    end

    @testset "ReserveBattery" begin
        @testset "Without degradation" begin
            # Reserve demands above all bounds and a charge capacity of 12, so the reserves
            # are delivered up to the bounds (positive penalty) and the battery operates as
            # in the base case; the downward reserves of periods 2 and 3 outweigh the upward
            # reserves and pin the level offset of the cyclic periods
            up_demand = FixedProfile(10)
            down_demand = FixedProfile(8)
            charge = StorCapOpexFixed(FixedProfile(12), FixedProfile(0.5))
            m, case, modeltype = bat_optimize(;
                bat_type = ReserveBattery,
                charge,
                up_demand,
                down_demand,
            )
            n = get_nodes(case)[2]
            𝒯 = get_time_struct(case)

            # Test the upward reserve
            # Sp1: limited by the level of 9 in period 1 and the discharge capacity of 1.5
            #      (fully used) in periods 2 and 3
            # Sp2: limited by the level of 6 in period 1 and the discharge capacity (fully
            #      used) in period 2, no level left for period 3
            # - EMRP.constraints_reserve(m, n::ReserveBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
            exp_val = StrategicProfile([
                OperationalProfile([9, 0, 0]),
                OperationalProfile([6, 0, 0]),
            ])
            @test all(
                isapprox(value(m[:bat_res_up][n, t]), exp_val[t]; atol = TEST_ATOL)
            for t ∈ 𝒯)

            # Test the downward reserve
            # Sp1: limited by the charge capacity in period 1 (12 - 11.25), by the level
            #      capacity in period 2 (10 - 3), and by the demand of 8 in period 3
            # Sp2: limited by the level capacity in period 1 (10 - 6, below the charge
            #      capacity 12 - 7.5), and by the demand in periods 2 and 3
            # - EMRP.constraints_reserve(m, n::ReserveBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
            exp_val = StrategicProfile([
                OperationalProfile([0.75, 7, 8]),
                OperationalProfile([4, 8, 8]),
            ])
            @test all(
                isapprox(value(m[:bat_res_down][n, t]), exp_val[t]; atol = TEST_ATOL)
            for t ∈ 𝒯)
        end

        @testset "With degradation" begin
            # Stack replacement of the case above, level capacity reduced by the usage
            up_demand = FixedProfile(10)
            down_demand = FixedProfile(8)
            charge = StorCapOpexFixed(FixedProfile(12), FixedProfile(0.5))
            m, case, modeltype = bat_optimize(;
                bat_type = ReserveBattery,
                bat_life = life_replace,
                charge,
                up_demand,
                down_demand,
            )
            n = get_nodes(case)[2]
            𝒯 = get_time_struct(case)

            # Test the upward reserve (limited as without degradation)
            # Sp1: level of 8 in period 1 and discharge capacity in periods 2 and 3
            # Sp2: level of 6 in period 1 and discharge capacity in period 2
            # - EMRP.constraints_reserve(m, n::ReserveBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
            exp_val = StrategicProfile([
                OperationalProfile([8, 0, 0]),
                OperationalProfile([6, 0, 0]),
            ])
            @test all(
                isapprox(value(m[:bat_res_up][n, t]), exp_val[t]; atol = TEST_ATOL)
            for t ∈ 𝒯)

            # Test the downward reserve (level capacity reduced by the degradation of
            # 0.25 * 8 = 2 in Sp1 and 0.25 * 6 = 1.5 in Sp2)
            # Sp1: 10 - 2 - 8 = 0 in period 1, 10 - 2 - 2 = 6 in period 2, and 10 - 2 = 8 in
            #      period 3 (the demand)
            # Sp2: 10 - 1.5 - 6 = 2.5 in period 1 and the demand of 8 in periods 2 and 3
            # - EMRP.constraints_reserve(m, n::ReserveBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
            exp_val = StrategicProfile([
                OperationalProfile([0, 6, 8]),
                OperationalProfile([2.5, 8, 8]),
            ])
            @test all(
                isapprox(value(m[:bat_res_down][n, t]), exp_val[t]; atol = TEST_ATOL)
            for t ∈ 𝒯)
        end
    end

    @testset "Operational scenarios and representative periods" begin
        # Two operational scenarios or representative periods of 3 operational periods, the
        # prices of Sp1 and Sp2 swapped between them, so the battery operates as in the base
        # case with the prices A in Sp1 (charge 11.25) or B in Sp2 (charge 7.5) in the
        # respective period (cyclic in each of them)
        price_a = OperationalProfile([20, 120, 60])
        price_b = OperationalProfile([30, 90, 70])
        ops = SimpleTimes([1, 2, 1])
        oscs = OperationalScenarios(2, [ops, ops], [0.3, 0.7])
        reps = RepresentativePeriods(2, 1, [0.5, 0.5], [ops, ops])
        bat_ts_cases = [
            (
                "OperationalScenarios",
                TwoLevel([2, 3], oscs; op_per_strat = 4),
                StrategicProfile([
                    ScenarioProfile([price_a, price_b]),
                    ScenarioProfile([price_b, price_a]),
                ]),
                # Both scenarios start at the previous usage of the strategic period, 0 in
                # Sp1 and 2 * 6.9 in Sp2
                # Sp1: usage of 9 in sc1 and of 6 in sc2 in period 1
                # Sp2: usage of 6 in sc1 and of 9 in sc2 in period 1
                StrategicProfile([
                    ScenarioProfile([
                        OperationalProfile([9, 9, 9]),
                        OperationalProfile([6, 6, 6]),
                    ]),
                    ScenarioProfile([
                        OperationalProfile([19.8, 19.8, 19.8]),
                        OperationalProfile([22.8, 22.8, 22.8]),
                    ]),
                ]),
                # The usage in a strategic period is weighted with the probabilities
                # Sp1: 0.3 * 9 + 0.7 * 6
                # Sp2: 0.3 * 6 + 0.7 * 9
                StrategicProfile([6.9, 8.1]),
            ),
            (
                "RepresentativePeriods",
                TwoLevel([2, 3], reps; op_per_strat = 4),
                StrategicProfile([
                    RepresentativeProfile([price_a, price_b]),
                    RepresentativeProfile([price_b, price_a]),
                ]),
                # The first representative period starts at the previous usage of the
                # strategic period (0 in Sp1, 2 * 7.5 in Sp2), the second one at the
                # previous usage in the first one plus its weighted usage in the
                # representative period
                # Sp1: usage of 9 in period 1 of rp1, and 9 - 9 + 0.5 * 9 + 6 in rp2
                # Sp2: usage of 6 in period 1 of rp1, and 21 - 6 + 0.5 * 6 + 9 in rp2
                StrategicProfile([
                    RepresentativeProfile([
                        OperationalProfile([9, 9, 9]),
                        OperationalProfile([10.5, 10.5, 10.5]),
                    ]),
                    RepresentativeProfile([
                        OperationalProfile([21, 21, 21]),
                        OperationalProfile([27, 27, 27]),
                    ]),
                ]),
                # The usage in a strategic period is weighted with the probabilities
                # Sp1: 0.5 * 9 + 0.5 * 6
                # Sp2: 0.5 * 6 + 0.5 * 9
                StrategicProfile([7.5, 7.5]),
            ),
        ]

        @testset "$name" for (name, 𝒯, price, exp_prev, exp_use) ∈ bat_ts_cases
            behavior = CyclicRepresentative
            m, case, modeltype = bat_optimize(; 𝒯, price, behavior)
            n = get_nodes(case)[2]
            𝒯ᴵⁿᵛ = strategic_periods(𝒯)

            # Test the usage in the strategic periods
            # - EMRP.constraints_usage(m, n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
            @test all(
                isapprox(value(m[:bat_use_sp][n, t_inv]), exp_use[t_inv]; atol = TEST_ATOL)
            for t_inv ∈ 𝒯ᴵⁿᵛ)

            # Test the previous usage in the operational periods
            # - EMRP.constraints_usage_iterate(m, n::AbstractBattery, prev_pers::PreviousPeriods, cyclic_pers::CyclicPeriods, t_inv::TS.AbstractStrategicPeriod, per, ::Type{<:OperationalScenarios}, modeltype::EnergyModel)
            # - EMRP.constraints_usage_iterate(m, n::AbstractBattery, prev_pers::PreviousPeriods, cyclic_pers::CyclicPeriods, t_inv::TS.AbstractStrategicPeriod, per, ::Type{<:RepresentativePeriods}, modeltype::EnergyModel)
            # - EMRP.previous_usage(m, n::AbstractBattery, t_inv::TS.AbstractStrategicPeriod, prev_pers::PreviousPeriods{<:EMB.NothingPeriod, <:TS.AbstractRepresentativePeriod, Nothing}, modeltype::EnergyModel)
            @test all(
                isapprox(value(m[:bat_prev_use][n, t]), exp_prev[t]; atol = TEST_ATOL)
            for t ∈ 𝒯)
        end
    end

    @testset "Receding horizon" begin
        # Six periods of duration 1 with three horizons that optimize four and implement two
        # periods. The battery has 20 cycles worth of usage (2 cycles of the level capacity
        # of 10), of which 12 are used up at the start. The price is lowest in the odd
        # periods and the savings per unit of level, 0.5 times the price of the even
        # period, exceed the costs of the charge, price divided by 0.8, in all horizons.
        # One discharge of 1.5 removes 3 units of level, so that every period discharges at
        # most 3 units of level.
        rh_modeltype = RecHorOperationalModel(
            Dict(co2 => FixedProfile(100)),
            Dict(co2 => FixedProfile(0)),
            co2,
        )
        rh_𝒯 = TwoLevel(1, 1, SimpleTimes(ones(6)))
        rh_ℋ = DurationHorizons([duration(t) for t ∈ rh_𝒯], 4, 2)
        rh_kwargs = (;
            behavior = RecedingAccumulating,
            𝒯 = rh_𝒯,
            level = StorCapOpexFixed(FixedProfile(10), FixedProfile(1)),
            price = OperationalProfile([10, 100, 12, 90, 14, 80]),
            modeltype = rh_modeltype,
        )
        rh_optimizer = optimizer_with_attributes(HiGHS.Optimizer, MOI.Silent() => true)

        @testset "InitData of the usage - $(nameof(bat_type))" for bat_type ∈ bat_types
            # The usage is provided through the `InitData` and not the field `init`
            init_data = InitData(Dict(:stor_level => 0.0, :bat_prev_use => 12.0))
            case, modeltype = bat_case(;
                bat_type,
                bat_life = CycleLife(2, 0.1, FixedProfile(5)),
                data = ExtensionData[init_data],
                rh_kwargs...,
            )
            case_rh = Case(
                get_time_struct(case),
                get_products(case),
                get_elements_vec(case),
                get_couplings(case),
                Dict(:horizons => rh_ℋ),
            )
            results = redirect_stdio(stderr = devnull) do
                run_model_rh(case_rh, modeltype, rh_optimizer)
            end
            η_in = 0.8

            # Test the charge (the level is always charged in the cheapest period of the
            # horizon that can use the remaining usage)
            # Horizon 1: usage left of 20 - 12 = 8, charge of 6 units of level in period 1
            #            for the discharges of 3 units in periods 2 and 4
            # Horizon 2: level of 3 from horizon 1, discharged in period 4, and usage left
            #            of 20 - 18 = 2, charged in period 3 for the discharge in period 6
            # Horizon 3: no usage left
            # - EMRP.constraints_usage_sp(m, n::AbstractBattery, prev_pers::PreviousPeriods{Nothing, Nothing, Nothing}, t_inv::TS.AbstractStrategicPeriod, modeltype::EMRH.RecHorEnergyModel)
            exp_charge = [7.5, 0, 2.5, 0, 0, 0]
            @test all(isapprox.(results[:stor_charge_use].y, exp_charge; atol = TEST_ATOL))

            # Test the previous usage, which starts at the initial value of the first
            # horizon and carries the value implemented in the previous horizon over
            # Horizon 1: 12 + 6 in periods 1 and 2
            # Horizon 2: 18 + 2 in periods 3 and 4
            # Horizon 3: 20 in periods 5 and 6
            # - EMRP.constraints_usage_sp(m, n::AbstractBattery, prev_pers::PreviousPeriods{Nothing, Nothing, Nothing}, t_inv::TS.AbstractStrategicPeriod, modeltype::EMRH.RecHorEnergyModel)
            exp_prev = [18, 18, 20, 20, 20, 20]
            @test all(isapprox.(results[:bat_prev_use].y, exp_prev; atol = TEST_ATOL))

            # Test that the usage at the start of a horizon is the usage implemented at
            # the end of the previous horizon, and that the first horizon starts at the
            # initial usage
            prev = results[:bat_prev_use].y
            charge = results[:stor_charge_use].y
            @test isapprox(prev[1] - η_in * charge[1], 12; atol = TEST_ATOL)
            @test isapprox(prev[3] - η_in * charge[3], prev[2]; atol = TEST_ATOL)
            @test isapprox(prev[5] - η_in * charge[5], prev[4]; atol = TEST_ATOL)
        end

        @testset "Check of the key of the usage - $(nameof(bat_type))" for bat_type ∈ bat_types
            # Test that a `CycleLife` requires the key `:bat_prev_use` in the `InitData`
            # - EMRP.check_usage_init(n::AbstractBattery, bat_life::CycleLife, 𝒯, modeltype::EMRH.RecHorEnergyModel)
            EMB.TEST_ENV = true
            bat_life = CycleLife(2, 0.1, FixedProfile(5))

            # The check passes with the key, also if the field `init` is 0
            init_data = InitData(Dict(:stor_level => 0.0, :bat_prev_use => 12.0))
            case, modeltype = bat_case(;
                bat_type,
                bat_life,
                data = ExtensionData[init_data],
                rh_kwargs...,
            )
            @test isnothing(EMB.check_data(case, modeltype, false))

            # The check throws without the key and without the `InitData`
            init_data = StorageInitData(0.0)
            case, modeltype = bat_case(;
                bat_type,
                bat_life,
                data = ExtensionData[init_data],
                rh_kwargs...,
            )
            @test_throws AssertionError EMB.check_data(case, modeltype, false)
            case, modeltype = bat_case(; bat_type, bat_life, rh_kwargs...)
            @test_throws AssertionError EMB.check_data(case, modeltype, false)

            # The check throws for a negative usage and a usage above the cycles of the
            # level capacity of 10
            for usage ∈ [-1.0, 21.0]
                init_data = InitData(Dict(:stor_level => 0.0, :bat_prev_use => usage))
                case, modeltype = bat_case(;
                    bat_type,
                    bat_life,
                    data = ExtensionData[init_data],
                    rh_kwargs...,
                )
                @test_throws AssertionError EMB.check_data(case, modeltype, false)
            end
            EMB.TEST_ENV = false
        end
    end

    @testset "Investment model" begin
        @testset "With data" begin
            # Investments in the level capacity, which starts at 0, with a battery life of
            # 1 cycle and a capacity reduction of 0.1
            # The savings of the discharge in period 2 are 70 in Sp1 and 22.5 in Sp2 per
            # unit of level, i.e., 35 and 7.5 per unit of level capacity as the cycles limit
            # the usage to 1/2 or 1/3 of the level capacity (installed in Sp2 as well); the
            # capex of 11 per unit is paid for the level capacity of Sp2, also used in Sp1;
            # the additional savings of the discharge in period 3 of 5 per unit of capacity
            # do not pay the capex; a stack replacement in Sp2 resets the usage of Sp1 and
            # costs 3 per unit
            inv_data = StorageInvData(
                level = NoStartInvData(
                    FixedProfile(11),
                    FixedProfile(30),
                    ContinuousInvestment(FixedProfile(0), FixedProfile(30)),
                ),
            )
            inv_kwargs = (;
                charge = StorCap(FixedProfile(20)),
                level = StorCap(FixedProfile(0)),
                discharge = StorCap(FixedProfile(1.5)),
                bat_life = CycleLife(1, 0.1, FixedProfile(3)),
                modeltype = inv_modeltype,
            )
            m, case, modeltype = bat_optimize(; inv_kwargs..., data = [inv_data])
            n = get_nodes(case)[2]
            𝒯 = get_time_struct(case)
            𝒯ᴵⁿᵛ = strategic_periods(𝒯)

            # Test the investments in the level capacity
            # Sp1: capacity of 12 allows the usage of 6 in Sp1 (1 * 12 >= 2 * 6) and of 4
            #      in Sp2 with the replacement (1 * 12 >= 3 * 4); a larger capacity costs
            #      11 + 3 per unit and saves 5 / 2 * 2 + 7.5 = 12.5
            # Sp2: no investment
            # - EMB.constraints_capacity(m, n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
            exp_val = StrategicProfile([12, 0])
            @test all(
                isapprox(
                    value(m[:stor_level_add][n, t_inv]),
                    exp_val[t_inv];
                    atol = TEST_ATOL,
                )
            for t_inv ∈ 𝒯ᴵⁿᵛ)
            @test all(
                isapprox(value(m[:stor_level_inst][n, t]), 12; atol = TEST_ATOL)
            for t ∈ 𝒯)
            exp_val = StrategicProfile([12 * 11, 0])
            @test all(
                isapprox(
                    value(m[:stor_level_capex][n, t_inv]),
                    exp_val[t_inv];
                    atol = TEST_ATOL,
                )
            for t_inv ∈ 𝒯ᴵⁿᵛ)

            # Test the replacement of the stack in Sp2 (linear reformulation of the product
            # of the binary variable and the installed level capacity), which adds one
            # auxiliary variable per strategic period to the one of the stack replacement
            # in Sp2 (`replace_disjunct`), as the other variables are named
            # - EMRP.multiplication_variables(m, n::AbstractBattery, 𝒯ᴵⁿᵛ, modeltype::AbstractInvestmentModel)
            # - EMRP.linear_reformulation(m, 𝒯::TimeStructure, var_binary, var_continuous, lb::TimeProfile, ub::TimeProfile)
            # - EMRP.capacity_max(n::AbstractBattery, t_inv, modeltype::AbstractInvestmentModel)
            exp_val = StrategicProfile([0, 1])
            @test all(
                isapprox(
                    value(m[:bat_stack_replace_b][n, t_inv]),
                    exp_val[t_inv];
                    atol = TEST_ATOL,
                )
            for t_inv ∈ 𝒯ᴵⁿᵛ)
            @test count(v -> isempty(name(v)), all_variables(m)) == 3

            # Test the fixed OPEX (only the stack replacement)
            # Sp2: 3 * 12 divided by the duration of 3
            # - EMB.constraints_opex_fixed(m, n::AbstractBattery, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
            exp_val = StrategicProfile([0, 3 * 12 / 3])
            @test all(
                isapprox(value(m[:opex_fixed][n, t_inv]), exp_val[t_inv]; atol = TEST_ATOL)
            for t_inv ∈ 𝒯ᴵⁿᵛ)

            # Test the objective (negated OPEX of each strategic period times its duration,
            # capex, and stack cost)
            # Sp1: level of 6 charged in period 1 (7.5), discharged in period 2, supply of
            #      4 + 7.5, 8 - 1.5, and 6 at the prices 20, 120, and 60
            #      (20 * 11.5 + 120 * 2 * 6.5 + 60 * 6 = 2150)
            # Sp2: level of 4 charged in period 1 (5), discharged in period 2, supply of
            #      4 + 5, 8 - 1, and 6 at the prices 30, 90, and 70
            #      (30 * 9 + 90 * 2 * 7 + 70 * 6 = 1950)
            @test objective_value(m) ≈ -(2 * 2150 + 3 * 1950 + 12 * 11 + 3 * 12)
        end

        @testset "Without data" begin
            # Investment model without investment data of the battery, so the level capacity
            # is the installed one and the result is the one with the stack replacement
            m, case, modeltype =
                bat_optimize(; bat_life = life_replace, modeltype = inv_modeltype)
            n = get_nodes(case)[2]
            𝒯 = get_time_struct(case)
            𝒯ᴵⁿᵛ = strategic_periods(𝒯)

            # Test that the stack is replaced in Sp2, that the only auxiliary variable is
            # the one of the stack replacement in Sp2 (`replace_disjunct`), and that the
            # fixed OPEX includes the stack cost
            # Sp2: 10 * 2 + 20 * 0.5 + 1.5 * 4 and the stack cost of 1.5 * 10 divided by
            #      the duration of 3
            # - EMRP.multiplication_variables(m, n::AbstractBattery, 𝒯ᴵⁿᵛ, modeltype::AbstractInvestmentModel)
            # - EMRP.capacity_max(n::AbstractBattery, t_inv, modeltype::AbstractInvestmentModel)
            exp_val = StrategicProfile([0, 1])
            @test all(
                isapprox(
                    value(m[:bat_stack_replace_b][n, t_inv]),
                    exp_val[t_inv];
                    atol = TEST_ATOL,
                )
            for t_inv ∈ 𝒯ᴵⁿᵛ)
            @test count(v -> isempty(name(v)), all_variables(m)) == 1
            exp_val = StrategicProfile([26, 36 + 1.5 * 10 / 3])
            @test all(
                isapprox(value(m[:opex_fixed][n, t_inv]), exp_val[t_inv]; atol = TEST_ATOL)
            for t_inv ∈ 𝒯ᴵⁿᵛ)
        end
    end
end

# Test that an `AbstractBattery` can be read from and written to input files
@testset "Input processing" begin
    # Battery lives of the tested batteries with their name and input data
    cycle_data = Dict(
        "battery_life_type" => "CycleLife",
        "battery_life_cycles" => 900,
        "battery_life_degradation" => 0.2,
        "battery_life_stack_cost" => 2e5,
    )
    bat_lives = [
        ("InfLife", InfLife(), Dict("battery_life_type" => "InfLife")),
        ("CycleLife", CycleLife(900, 0.2, FixedProfile(2e5)), cycle_data),
        (
            "CycleLife with initial usage",
            CycleLife(900, 0.2, FixedProfile(2e5), 300),
            Dict(cycle_data..., "battery_cycles_initial" => 300),
        ),
    ]

    @testset "Reading - $(nameof(bat_type)) - $(life_name)" for
            bat_type ∈ bat_types, (life_name, bat_life, life_data) ∈ bat_lives
        case, modeltype = bat_case(; bat_type, bat_life)
        𝒯 = get_time_struct(case)
        𝒯ᴵⁿᵛ = strategic_periods(𝒯)
        case_data = EMInp.CaseData(𝒯, get_products(case), modeltype)

        # Test that the node is created from the input data
        # - EMInp.create_single_node(node_type::Type{Battery}, id, node_data::Dict, case_data::AbstractCaseData, storyline::AbstractStoryline, modeltype::EnergyModel)
        # - EMInp.create_single_node(node_type::Type{ReserveBattery}, id, node_data::Dict, case_data::AbstractCaseData, storyline::AbstractStoryline, modeltype::EnergyModel)
        node_data = Dict(
            "type" => string(nameof(bat_type)),
            "storage_behavior" => "CyclicStrategic",
            "charge_parameters_type" => "StorCapOpexFixed",
            "charge_capacity" => 20,
            "charge_OPEX_fixed" => 0.5,
            "level_parameters_type" => "StorCapOpexFixed",
            "level_capacity" => 10,
            "level_OPEX_fixed" => [1, 2],
            "discharge_parameters_type" => "StorCapOpexFixed",
            "discharge_capacity" => 1.5,
            "discharge_OPEX_fixed" => 4,
            "resource_stored" => "Power",
            "input" => Dict("Power" => 0.8),
            "output" => Dict("Power" => 0.5),
            "reserve_up" => ["reserve up"],
            "reserve_down" => ["reserve down"],
            life_data...,
        )
        node_type = EMInp.NODE_MAP[node_data["type"]]
        args = (node_data, case_data, BaseStoryline(), modeltype)
        n = EMInp.create_single_node(node_type, "battery", args...)
        n_ref = get_nodes(case)[2]
        @test typeof(n) == typeof(n_ref)
        @test all(
            getproperty(n, f) == getproperty(n_ref, f)
        for f ∈ fieldnames(typeof(n)) if f ≠ :level)
        @test capacity(level(n)) == capacity(level(n_ref))
        @test all(
            opex_fixed(level(n), t_inv) == opex_fixed(level(n_ref), t_inv)
        for t_inv ∈ 𝒯ᴵⁿᵛ)
    end

    @testset "Writing - $(nameof(bat_type)) - $(life_name)" for
            bat_type ∈ bat_types, (life_name, bat_life, _) ∈ bat_lives
        # Test that the node is written to input files and read again
        # - EMInp.add_additional_fields!(map::OrderedDict{String,Any}, node::AbstractBattery)
        case, modeltype = bat_case(; bat_type, bat_life)
        𝒯 = get_time_struct(case)
        𝒯ᴵⁿᵛ = strategic_periods(𝒯)
        dir = mktempdir()
        create_input_files(case, modeltype, dir; casename = "case_bat")
        case_inp, _ = setup_case(dir, OperationalModel, 𝒯, BaseCase("case_bat"))
        n = only(filter(n -> n.id == "battery", get_nodes(case_inp)))
        n_ref = get_nodes(case)[2]
        @test typeof(n) == typeof(n_ref)
        @test charge(n) == charge(n_ref)
        @test capacity(level(n)) == capacity(level(n_ref))
        @test all(
            opex_fixed(level(n), t_inv) == opex_fixed(level(n_ref), t_inv)
        for t_inv ∈ 𝒯ᴵⁿᵛ)
        @test discharge(n) == discharge(n_ref)
        @test storage_resource(n) == power
        @test inputs(n, power) == 0.8
        @test outputs(n, power) == 0.5
        @test EMRP.battery_life(n) == bat_life
        if bat_type == ReserveBattery
            @test EMRP.reserve_up(n) == [res_up]
            @test EMRP.reserve_down(n) == [res_down]
        end
        @test isempty(EMB.node_data(n))
    end
end

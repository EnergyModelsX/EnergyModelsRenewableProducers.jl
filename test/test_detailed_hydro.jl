# CO₂ has to be defined, even if not used, as it is required for the `EnergyModel` type
co2 = ResourceEmit("CO₂", 1.0)
power = ResourceCarrier("Power", 0.0)
water = ResourceCarrier("Water", 0.0)

"""
    test_case_gate_res(;res_data=ExtensionData[], gate_data=ExtensionData[], surplus=FixedProfile(0))

Simple test case for testing the hydro gate and hydro reservoirs.
"""
function test_case_gate_res(;
    res_data=ExtensionData[],
    gate_data=ExtensionData[],
    surplus=FixedProfile(0),
)
    # Declare the used resources
    𝒫 = [co2, power, water]

    # Variables for the individual entries of the time structure
    op_duration = [1, 1, 2, 4] # Operational period duration
    op_number = length(op_duration)   # Number of operational periods
    operational_periods = SimpleTimes(op_number, op_duration) # Assume step length is given i

    # The number of operational periods times the duration of the operational periods.
    # This implies, that a strategic period is 8 times longer than an operational period,
    # resulting in the values below as "/8h".
    op_per_strat = sum(op_duration)

    # Create the time structure and global data
    𝒯 = TwoLevel(2, 1, operational_periods; op_per_strat)
    modeltype = OperationalModel(
        Dict(co2 => FixedProfile(10)),  # Emission cap for co2 in t/8h
        Dict(co2 => FixedProfile(0)),   # Emission price for co2 in EUR/t
        co2,                            # co2 instance
    )

    # Create a hydro reservoir
    hydro_reservoir = HydroReservoir{CyclicStrategic}(
        "hydro_reservoir",  # Node ID
        StorCap(
            FixedProfile(100), # vol, maximum capacity in mm3
        ),
        OperationalProfile([5, 10, 15, 20]),   # storage_inflow
        water,              # stor_res, stored resource
        res_data,           # Extension data
    )

    # Create a hydro reservoir gate
    hydro_gate = HydroGate(
        "hydro_gate",       # Node ID
        FixedProfile(100),  # cap, in mm3/timestep
        FixedProfile(0),    # opex_var, variable OPEX in EUR/(mm3/h?)
        FixedProfile(0),    # opex_fixed, Fixed OPEX in EUR/(mm3/h?)
        water,              # water resource
        gate_data,          # Extension data
    )

    # Create a hydro sink
    hydro_ocean = RefSink(
        "ocean",   # Node id
        FixedProfile(15),    # Firm demand that can't be fulfilled
        Dict(
            :surplus => surplus,
            :deficit => OperationalProfile([0, 20, 0, 0]) # Cost for violating demand at step 2
        ),
        Dict(water => 1),   # Resource and corresponding ratio
    )

    # Create the arrays of nodes and links
    𝒩 = [hydro_reservoir, hydro_gate, hydro_ocean]
    ℒ = [
        Direct("hydro_res-hydro_gate", hydro_reservoir, hydro_gate),
        Direct("hydro_gate-ocean", hydro_gate, hydro_ocean)
    ]

    # Input data structure
    case = Case(𝒯, 𝒫, [𝒩, ℒ])
    return case, modeltype
end

@testset "HydroReservoir and HydroGate" begin
    @testset "Utlities" begin
        # Create the model and extract the data
        res_data = [ScheduleConstraint{MinSchedule}(
            nothing,
            OperationalProfile([0.2, 0.2, 0, 0]),   # value
            FixedProfile(true),                     # flag
            FixedProfile(Inf),                      # penalty
        )]
        gate_value = OperationalProfile(0.1 * ones(4))
        gate_flag = OperationalProfile([false, true, true, false])
        gate_data = [ScheduleConstraint{EqualSchedule}(
            nothing,
            gate_value,         # value
            gate_flag,          # flag
            FixedProfile(57),   # penalty
        )]
        case, _ = test_case_gate_res(;res_data, gate_data)
        𝒯 = get_time_struct(case)
        res, gate = get_nodes(case)[[1, 2]]

        # Test the schedule data
        @test isnothing(EMRP.resource(gate_data[1]))
        @test EMRP.is_constraint_resource(gate_data[1], water) == false
        @test EMRP.is_constraint_data(gate_data[1]) == true
        @test EMRP.constraint_data(gate) == gate_data
        @test all(EMRP.is_active(gate_data[1], t) == gate_flag[t] for t ∈ 𝒯)
        @test all(EMRP.value(gate_data[1], t) == gate_value[t] for t ∈ 𝒯)
        @test all(EMRP.penalty(gate_data[1], t) == 57 for t ∈ 𝒯)
        @test all(EMRP.has_penalty(gate_data[1], t) == gate_flag[t] for t ∈ 𝒯)
        @test all(!EMRP.has_penalty(res_data[1], t) for t ∈ 𝒯)
        @test EMRP.has_penalty_up(gate_data[1])
        @test EMRP.has_penalty_down(gate_data[1])
        @test EMRP.has_penalty_up(res_data[1])
        @test !EMRP.has_penalty_down(res_data[1])

        # Test the EMB utility functions
        @test level(res) == StorCap(FixedProfile(100))
        @test storage_resource(res) == water
        @test inputs(res) == [water]
        @test inputs(res, water) == 1
        @test outputs(res) == [water]
        @test outputs(res, water) == 1
        @test node_data(res) == res_data
        @test capacity(gate) == FixedProfile(100)
        @test all(capacity(gate, t) == 100 for t ∈ 𝒯)
        @test opex_var(gate) == FixedProfile(0)
        @test all(opex_var(gate, t) == 0 for t ∈ 𝒯)
        @test opex_fixed(gate) == FixedProfile(0)
        @test all(opex_fixed(gate, t) == 0 for t ∈ 𝒯)
        @test inputs(gate) == [water]
        @test inputs(gate, water) == 1
        @test outputs(gate) == [water]
        @test outputs(gate, water) == 1
        @test node_data(gate) == gate_data

        # Test the EMRP utility functions
        prof = OperationalProfile([5, 10, 15, 20])
        @test all(EMRP.vol_inflow(res)[t] == prof[t] for t ∈ 𝒯)
        @test all(EMRP.vol_inflow(res, t) == prof[t] for t ∈ 𝒯)
    end

    @testset "Without schedule constraints" begin
        # Create and solve the model
        case, modeltype = test_case_gate_res()
        m = EMB.run_model(case, modeltype, OPTIMIZER)

        # Extract the data
        𝒯 = get_time_struct(case)
        hydro_reservoir, hydro_gate = get_nodes(case)[[1, 2]]
        water = get_products(case)[3]

        @test all(value.(m[:stor_level_Δ_op][hydro_reservoir, t]) ≈
            EMRP.vol_inflow(hydro_reservoir, t) - value.(m[:flow_in][hydro_gate, t, water])
        for t ∈ 𝒯)
        @test objective_value(m) == 0
    end

    @testset "Hydro reservoir - Soft MinSchedule and hard MaxSchedule" begin
        # Modify the input data
        min_profile = OperationalProfile([0.2, 0.2, 0, 0])
        max_profile = OperationalProfile([0.2, 0.8, 0.8, 1])
        res_data = [
            ScheduleConstraint{MinSchedule}(
                nothing,
                min_profile,        # value
                FixedProfile(true), # flag
                FixedProfile(10),  # penalty
            ),
            ScheduleConstraint{MaxSchedule}(
                nothing,
                max_profile,        # value
                FixedProfile(true), # flag
                FixedProfile(Inf),  # penalty
            )
        ]

        # Create and solve the model
        case, modeltype = test_case_gate_res(;res_data)
        m = EMB.run_model(case, modeltype, OPTIMIZER)

        # Extract the data
        𝒯 = get_time_struct(case)
        𝒯ⁱⁿᵛ = strategic_periods(𝒯)
        res, gate, sink = get_nodes(case)[[1, 2, 3]]

        # Test that extraction is working with multiple scheduling constraints data
        data = EMRP.constraint_data(res)
        @test data == res_data
        @test !EMRP.has_penalty_up(data[2])
        @test EMRP.has_penalty_down(data[2])

        # Test that the penalty variables are created, but only the up is not empty
        # - EMB.variables_node(m, 𝒩::Vector{HydroReservoir{T}}, 𝒯, modeltype::EnergyModel) where {T <: EMB.StorageBehavior}
        @test !isempty(m[:rsv_penalty_up])
        @test isempty(m[:rsv_penalty_down])

        # Test that the minimum and maximum schedules are not violated in any of the periods
        # - build_hydro_reservoir_vol_constraints(m, n::HydroReservoir, c::ScheduleConstraint{MinSchedule}, 𝒯)
        # - build_hydro_reservoir_vol_constraints(m, n::HydroReservoir, c::ScheduleConstraint{MaxSchedule}, 𝒯)
        @test all(
            value.(m[:stor_level][res, t] + m[:rsv_penalty_up][res, t, water]) ≥
                capacity(level(res), t) * min_profile[t]
        for t ∈ 𝒯)
        @test all(
            value.(m[:stor_level][res, t]) ≤ capacity(level(res), t) * max_profile[t]
        for t ∈ 𝒯)

        # Test that the violation is included in the OPEX, and hence, the objective has changed
        # - EMB.constraints_opex_var(m, n::HydroReservoir, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        @test all(
            value.(m[:opex_var][res, t_inv]) ≈
                sum(value.(m[:rsv_penalty_up][res, t, water]) * 10 * duration(t) for t ∈ t_inv)
        for t_inv ∈ 𝒯ⁱⁿᵛ)
        @test objective_value(m) ≈
            -sum(
                value.(m[:sink_deficit][sink, t]) * deficit_penalty(sink, t) * duration(t) +
                value.(m[:rsv_penalty_up][res, t, water]) * 10 * duration(t)
        for t ∈ 𝒯)
        @test objective_value(m) ≈-100
    end

    @testset "Hydro reservoir - Hard MinSchedule and soft MaxSchedule" begin
        # Modify the input data
        min_profile = OperationalProfile([1, 0, 0, 0])
        max_profile = OperationalProfile([1, 0, 0.8, 1])
        penalty_cost = 57
        res_data = [
            ScheduleConstraint{MinSchedule}(
                nothing,
                min_profile,        # value
                FixedProfile(true), # flag
                FixedProfile(Inf), # penalty
            ),
            ScheduleConstraint{MaxSchedule}(
                nothing,
                max_profile,        # value
                FixedProfile(true), # flag
                FixedProfile(penalty_cost),  # penalty
            )
        ]

        # Create and solve the model
        case, modeltype = test_case_gate_res(;res_data)
        m = EMB.run_model(case, modeltype, OPTIMIZER)

        # Extract the data
        𝒯 = get_time_struct(case)
        𝒯ⁱⁿᵛ = strategic_periods(𝒯)
        res, gate, sink = get_nodes(case)[[1, 2, 3]]

        # Test that the penalty variables are created, but only the down is not empty
        # - EMB.variables_node(m, 𝒩::Vector{<:HydroReservoir}, 𝒯, modeltype::EnergyModel)
        @test isempty(m[:rsv_penalty_up])
        @test !isempty(m[:rsv_penalty_down])

        # Test that the violations are correctly calculated
        # - build_hydro_reservoir_vol_constraints(m, n::HydroReservoir, c::ScheduleConstraint{MaxSchedule}, 𝒯)
        @test all(
            value.(m[:stor_level][res, t] - m[:rsv_penalty_down][res, t, water]) ≤
                max_profile[t] * capacity(level(res), t)
        for t ∈ 𝒯)
        prof = OperationalProfile([0, 10, 0, 0])
        @test all(value.(m[:rsv_penalty_down][res, t, water]) ≈ prof[t] for t ∈ 𝒯, atol=TEST_ATOL)

        # Test that the violation is included in the OPEX, and hence, the objective has changed
        # - EMB.constraints_opex_var(m, n::HydroReservoir, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        @test all(
            value.(m[:opex_var][res, t_inv]) ≈
                sum(value.(m[:rsv_penalty_down][res, t, water]) * penalty_cost * duration(t) for t ∈ t_inv)
        for t_inv ∈ 𝒯ⁱⁿᵛ)
        @test objective_value(m) ≈ -sum(value.(m[:opex_var][res, t_inv]) for t_inv ∈ 𝒯ⁱⁿᵛ)
        @test objective_value(m) ≈ -1140
    end

    @testset "Hydro reservoir - Hard EqualSchedule" begin
        # Modify the input data
        sched_profile = OperationalProfile([0.65, 0.3, 0.2, 0.6])
        res_data = [
            ScheduleConstraint{EqualSchedule}(
                nothing,
                sched_profile,      # value
                FixedProfile(true), # flag
                FixedProfile(Inf),  # penalty
            ),
        ]

        # Create and solve the model
        case, modeltype = test_case_gate_res(;res_data)
        m = EMB.run_model(case, modeltype, OPTIMIZER)

        # Extract the data
        𝒯 = get_time_struct(case)
        𝒯ⁱⁿᵛ = strategic_periods(𝒯)
        res, gate, sink = get_nodes(case)[[1, 2, 3]]

        # Test that the penalty variables are created
        # - EMB.variables_node(m, 𝒩::Vector{<:HydroReservoir}, 𝒯, modeltype::EnergyModel)
        @test isempty(m[:rsv_penalty_up])
        @test isempty(m[:rsv_penalty_down])

        # Test that there are no violations
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{EqualSchedule})
        @test all(
            value.(m[:stor_level][res, t]) ≈ sched_profile[t] * capacity(level(res), t)
        for t ∈ 𝒯)
        prof = OperationalProfile([15, 0, 0, 5])
        @test all(value.(m[:sink_deficit][sink, t]) ≈ prof[t] for t ∈ 𝒯)
    end

    @testset "Hydro reservoir - Soft EqualSchedule" begin
        # Modify the input data
        sched_profile = OperationalProfile([0.8, 0.65, 0.4, 0.6])
        penalty_cost = 10
        res_data = [
            ScheduleConstraint{EqualSchedule}(
                nothing,
                sched_profile,              # value
                FixedProfile(true),         # flag
                FixedProfile(penalty_cost), # penalty
            ),
        ]

        # Create and solve the model
        case, modeltype = test_case_gate_res(;res_data)
        m = EMB.run_model(case, modeltype, OPTIMIZER)

        # Extract the data
        𝒯 = get_time_struct(case)
        𝒯ⁱⁿᵛ = strategic_periods(𝒯)
        res, gate, sink = get_nodes(case)[[1, 2, 3]]

        # Test that the variable extraction functions are working
        @test EMRP.get_var_pen_up(m, res, 𝒯, res_data[1]) ==
            m[:rsv_penalty_up][res, :, water]
        @test EMRP.get_var_pen_down(m, res, 𝒯, res_data[1]) ==
            m[:rsv_penalty_down][res, :, water]
        @test EMRP.get_var_schedule(m, res, 𝒯, res_data[1]) == m[:stor_level][res, :]

        # Test that the penalty variables are created
        # - EMB.variables_node(m, 𝒩::Vector{<:HydroReservoir}, 𝒯, modeltype::EnergyModel)
        @test !isempty(m[:rsv_penalty_up])
        @test !isempty(m[:rsv_penalty_down])

        # Test that the violations are correctly calculated
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{EqualSchedule})
        @test all(
            value.(m[:stor_level][res, t] - m[:rsv_penalty_down][res, t, water]) ≤
                sched_profile[t] * capacity(level(res), t)
        for t ∈ 𝒯)
        @test all(value.(m[:rsv_penalty_down][res, t, water]) ≈ 0 for t ∈ 𝒯, atol=TEST_ATOL)
        @test all(
            value.(m[:stor_level][res, t] + m[:rsv_penalty_up][res, t, water]) ≥
                sched_profile[t] * capacity(level(res), t)
        for t ∈ 𝒯)
        prof = OperationalProfile([15, 5, 0, 0])
        @test all(value.(m[:rsv_penalty_up][res, t, water]) ≈ prof[t] for t ∈ 𝒯, atol=TEST_ATOL)

        # Test that the violation is included in the OPEX, and hence, the objective has changed
        # - EMB.constraints_opex_var(m, n::HydroReservoir, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        @test all(
            value.(m[:opex_var][res, t_inv]) ≈
                sum(
                    value.(m[:rsv_penalty_down][res, t, water] + m[:rsv_penalty_up][res, t, water]) *
                penalty_cost * duration(t) for t ∈ t_inv)
        for t_inv ∈ 𝒯ⁱⁿᵛ)
        @test objective_value(m) ≈ -sum(value.(m[:opex_var][res, t_inv]) for t_inv ∈ 𝒯ⁱⁿᵛ)
        @test objective_value(m) ≈ -400
    end

    @testset "Gate - Hard EqualSchedule" begin
        # Modify the input data[5, 10, 15, 20]
        schedule_profile = OperationalProfile([0.4, 0.45, 0, 0.1])
        flags = OperationalProfile([true, true, true, true])
        gate_data = [
            ScheduleConstraint{EqualSchedule}(
                nothing,
                schedule_profile, # value
                flags,            # flag
                FixedProfile(Inf), # penalty
            )
        ]

        # Create and solve the model
        case, modeltype = test_case_gate_res(;gate_data)
        m = EMB.run_model(case, modeltype, OPTIMIZER)

        # Extract the data
        𝒯 = get_time_struct(case)
        𝒯ⁱⁿᵛ = strategic_periods(𝒯)
        res, gate, sink = get_nodes(case)[[1, 2, 3]]
        gate_flow = value.(m[:flow_out][gate, :, water])

        # Test that the outflow is high when there are no penalties

        # Test that the penalty variables are not created
        # - EMB.variables_node(m, 𝒩::Vector{HydroGate}, 𝒯, modeltype::EnergyModel)
        @test isempty(m[:gate_penalty_up])
        @test isempty(m[:gate_penalty_down])

        # Test that there are no violations
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{EqualSchedule})
        @test all(gate_flow[t] ≈ schedule_profile[t] * capacity(gate, t) for t ∈ 𝒯)
    end

    @testset "Gate - Soft EqualSchedule, varying flags" begin
        # Modify the input data
        schedule_profile = FixedProfile(0.1)
        flags = OperationalProfile([false, true, true, false])
        penalty_cost = 57
        gate_data = [
            ScheduleConstraint{EqualSchedule}(
                nothing,
                schedule_profile, # value
                flags,            # flag
                FixedProfile(penalty_cost), # penalty
            )
        ]

        # Create and solve the model
        # - The surplus costs result in a unique optimum: the release of the remaining water
        #   is otherwise arbitrary between the first and the last operational period
        surplus = OperationalProfile([2, 0, 0, 1])
        case, modeltype = test_case_gate_res(;gate_data, surplus)
        m = EMB.run_model(case, modeltype, OPTIMIZER)

        # Extract the data
        𝒯 = get_time_struct(case)
        𝒯ⁱⁿᵛ = strategic_periods(𝒯)
        res, gate, sink = get_nodes(case)[[1, 2, 3]]
        gate_flow = value.(m[:flow_out][gate, :, water])

        # Test that the variable extraction functions are working
        @test EMRP.get_var_pen_up(m, gate, 𝒯, gate_data[1]) ==
            m[:gate_penalty_up][gate, :, water]
        @test EMRP.get_var_pen_down(m, gate, 𝒯, gate_data[1]) ==
            m[:gate_penalty_down][gate, :, water]
        @test EMRP.get_var_schedule(m, gate, 𝒯, gate_data[1]) == m[:flow_out][gate, :, water]

        # Test that the penalty variables are created and non-empty
        # - EMB.variables_node(m, 𝒩::Vector{HydroGate}, 𝒯, modeltype::EnergyModel)
        @test !isempty(m[:gate_penalty_up])
        @test !isempty(m[:gate_penalty_down])

        # Test that the outflow is high when there are no penalties
        # - The surplus of water is released in the period with the lower surplus cost
        prof = OperationalProfile([15, 10, 10, 20])
        @test all(gate_flow[t] ≈ prof[t] for t ∈ 𝒯)

        # Test that the constraint is enforced
        @test all(iszero(value.(m[:gate_penalty_up][gate, t, water])) for t ∈ 𝒯 if flags[t])
        @test all(iszero(value.(m[:gate_penalty_down][gate, t, water])) for t ∈ 𝒯 if flags[t])

        # Test that the schedule values are used, when the flag is set
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{EqualSchedule})
        @test all(gate_flow[t] ≈ schedule_profile[t]*capacity(gate, t) for t ∈ 𝒯 if flags[t])
    end

    @testset "Gate - Hard MinSchedule and soft MaxSchedule, varying penalty" begin
        # Modify the input data
        min_schedule = FixedProfile(0.1)
        max_schedule = FixedProfile(0.15)
        penalty_cost = OperationalProfile([12, 23, 57, 44])
        gate_data = [
            ScheduleConstraint{MinSchedule}(
                nothing,
                min_schedule,       # value
                FixedProfile(true), # flag
                FixedProfile(Inf),  # penalty
            )
            ScheduleConstraint{MaxSchedule}(
                nothing,
                max_schedule,       # value
                FixedProfile(true), # flag
                penalty_cost,       # penalty
            )
        ]

        # Create and solve the model
        case, modeltype = test_case_gate_res(;gate_data)
        m = EMB.run_model(case, modeltype, OPTIMIZER)

        # Extract the data
        𝒯 = get_time_struct(case)
        𝒯ⁱⁿᵛ = strategic_periods(𝒯)
        res, gate, sink = get_nodes(case)[[1, 2, 3]]
        gate_flow = value.(m[:flow_out][gate, :, water])

        # Test that the penalty variables are created, but only the down is not empty
        # - EMB.variables_node(m, 𝒩::Vector{HydroGate}, 𝒯, modeltype::EnergyModel)
        @test isempty(m[:gate_penalty_up])
        @test !isempty(m[:gate_penalty_down])

        # Test that the down penalty is in the first periods due to the costs
        prof = OperationalProfile([5, 0, 0, 0])
        @test all(value.(m[:gate_penalty_down][gate, t, water]) ≈ prof[t] for t ∈ 𝒯)

        # Test that the deficit is correctly calculated
        # - EMB.constraints_opex_var(m, n::HydroGate, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        @test all(
            value.(m[:opex_var][gate, t_inv]) ≈
                sum(
                    scale_op_sp(t_inv, t) * penalty_cost[t] * value.(m[:gate_penalty_down][gate, t, water])
                for t ∈ t_inv)
        for t_inv ∈ 𝒯ⁱⁿᵛ)
        @test all(value.(m[:opex_var][gate, t_inv]) ≈ 60 for t_inv ∈ 𝒯ⁱⁿᵛ)
    end

    @testset "Gate - Soft MinSchedule and hard MaxSchedule, varying penalty" begin
        # Modify the input data
        min_schedule = FixedProfile(0.16)
        max_schedule = FixedProfile(0.3)
        penalty_cost = OperationalProfile([12, 50, 57, 44])
        gate_data = [
            ScheduleConstraint{MinSchedule}(
                nothing,
                min_schedule,       # value
                FixedProfile(true), # flag
                penalty_cost,       # penalty
            )
            ScheduleConstraint{MaxSchedule}(
                nothing,
                max_schedule,       # value
                FixedProfile(true), # flag
                FixedProfile(Inf),  # penalty
            )
        ]

        # Create and solve the model
        case, modeltype = test_case_gate_res(;gate_data)
        m = EMB.run_model(case, modeltype, OPTIMIZER)

        # Extract the data
        𝒯 = get_time_struct(case)
        𝒯ⁱⁿᵛ = strategic_periods(𝒯)
        res, gate, sink = get_nodes(case)[[1, 2, 3]]
        gate_flow = value.(m[:flow_out][gate, :, water])

        # Test that the penalty variables are created, but only the up is not empty
        # - EMB.variables_node(m, 𝒩::Vector{HydroGate}, 𝒯, modeltype::EnergyModel)
        @test !isempty(m[:gate_penalty_up])
        @test isempty(m[:gate_penalty_down])

        # Test that the down penalty is in the first periods due to the costs
        prof = OperationalProfile([3, 0, 0, 0])
        @test all(value.(m[:gate_penalty_up][gate, t, water]) ≈ prof[t] for t ∈ 𝒯)

        # Test that the deficit is correctly calculated
        # - EMB.constraints_opex_var(m, n::HydroGate, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        @test all(
            value.(m[:opex_var][gate, t_inv]) ≈
                sum(
                    scale_op_sp(t_inv, t) * penalty_cost[t] * value.(m[:gate_penalty_up][gate, t, water])
                for t ∈ t_inv)
        for t_inv ∈ 𝒯ⁱⁿᵛ)
        @test all(value.(m[:opex_var][gate, t_inv]) ≈ 36 for t_inv ∈ 𝒯ⁱⁿᵛ)
    end

    @testset "Soft schedules with additional ExtensionData" begin
        # Schedules of the soft MaxSchedule tests above, combined with `EmptyData`
        res_data = [
            EmptyData(),
            ScheduleConstraint{MinSchedule}(
                nothing,
                OperationalProfile([1, 0, 0, 0]),   # value
                FixedProfile(true),                 # flag
                FixedProfile(Inf),                  # penalty
            ),
            ScheduleConstraint{MaxSchedule}(
                nothing,
                OperationalProfile([1, 0, 0.8, 1]), # value
                FixedProfile(true),                 # flag
                FixedProfile(57),                   # penalty
            ),
        ]
        gate_data = [
            EmptyData(),
            ScheduleConstraint{MinSchedule}(
                nothing,
                FixedProfile(0.1),                      # value
                FixedProfile(true),                     # flag
                FixedProfile(Inf),                      # penalty
            ),
            ScheduleConstraint{MaxSchedule}(
                nothing,
                FixedProfile(0.15),                     # value
                FixedProfile(true),                     # flag
                OperationalProfile([12, 23, 57, 44]),   # penalty
            ),
        ]

        # Test that only the `ScheduleConstraint`s are extracted with the correct type
        # - constraint_data(n::EMB.Node)
        case, modeltype = test_case_gate_res(;res_data, gate_data)
        res, gate, sink = get_nodes(case)[[1, 2, 3]]
        @test isa(EMRP.constraint_data(res), Vector{ScheduleConstraint})
        @test isa(EMRP.constraint_data(gate), Vector{ScheduleConstraint})
        @test length(EMRP.constraint_data(res)) == 2

        # Test that the penalties are included in the OPEX
        # - EMB.constraints_opex_var(m, n::HydroReservoir, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        case, modeltype = test_case_gate_res(;res_data)
        m = EMB.run_model(case, modeltype, OPTIMIZER)
        @test objective_value(m) ≈ -1140

        # - EMB.constraints_opex_var(m, n::HydroGate, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        case, modeltype = test_case_gate_res(;gate_data)
        m = EMB.run_model(case, modeltype, OPTIMIZER)
        𝒯ⁱⁿᵛ = strategic_periods(get_time_struct(case))
        gate = get_nodes(case)[2]
        @test all(value.(m[:opex_var][gate, t_inv]) ≈ 60 for t_inv ∈ 𝒯ⁱⁿᵛ)
    end

    @testset "Receding horizon with ScheduleConstraint" begin
        # Test that the operational profiles of a `ScheduleConstraint` can be reset in EMRH
        # - Accessors.ConstructionBase.constructorof(obj::Type{<:ScheduleConstraint})
        𝒯 = TwoLevel(1, 1, SimpleTimes(4, 1))
        ℋ = PeriodHorizons(ones(Int, 4), 2, 1)
        modeltype = RecHorOperationalModel(
            Dict(co2 => FixedProfile(10)),
            Dict(co2 => FixedProfile(0)),
            co2,
        )

        # The hard MinSchedule increases the flow through the gate above the demand
        gate_data = [
            ScheduleConstraint{MinSchedule}(
                nothing,
                OperationalProfile([0.2, 0.1, 0.3, 0.1]),   # value
                FixedProfile(true),                         # flag
                FixedProfile(Inf),                          # penalty
            ),
        ]
        𝒩 = [
            RefSource("source", FixedProfile(100), FixedProfile(1), FixedProfile(0), Dict(water => 1)),
            HydroGate("gate", FixedProfile(100), FixedProfile(0), FixedProfile(0), water, gate_data),
            RefSink(
                "ocean",
                FixedProfile(15),
                Dict(:surplus => FixedProfile(0), :deficit => FixedProfile(1e3)),
                Dict(water => 1),
            ),
        ]
        ℒ = [Direct("source-gate", 𝒩[1], 𝒩[2]), Direct("gate-ocean", 𝒩[2], 𝒩[3])]
        case = Case(𝒯, [co2, water], [𝒩, ℒ], [[get_nodes, get_links]], Dict(:horizons => ℋ))

        # Run the receding horizon model and test that the schedule is followed
        # Only `ParametricOptInterface` is required
        results = run_model_rh(case, modeltype, POI.Optimizer(HiGHS.Optimizer()))
        gate_flow = filter(r -> r.x1 == 𝒩[2], results[:flow_out])[!, :y]
        @test gate_flow ≈ [20, 15, 30, 15]
    end
end

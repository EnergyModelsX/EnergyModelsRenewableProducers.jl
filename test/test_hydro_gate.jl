# Declare all resources of the case
water = ResourceCarrier("Water", 0.0)
co2 = ResourceEmit("CO₂", 1.0)

"""
    gate_case(; kwargs...)

Create the `Case` and `modeltype` for the `HydroGate` tests. A water source supplies a
water sink through the gate. The source price differs between the operational periods and
the strategic periods and the sink has a firm demand with a deficit price of 5 and a
surplus price of 2, while the gate has a variable OPEX of 1. The water is hence delivered
up to the demand in all periods in which the source price plus the variable OPEX of the gate
is below the deficit price, and the gate capacity limits the delivery in the period with the
highest demand. The schedules of the gate are given through `gate_data`.
"""
function gate_case(;
    𝒯 = TwoLevel([2, 3], SimpleTimes([1, 1, 2, 4]); op_per_strat = 8),
    cap = StrategicProfile([10, 8]),
    opex_fixed = FixedProfile(0),
    gate_data = ExtensionData[],
    modeltype = OperationalModel(
        Dict(co2 => FixedProfile(100)),
        Dict(co2 => FixedProfile(0)),
        co2,
    ),
)
    # Define the different resources
    𝒫 = [water, co2]

    # Create the nodes
    𝒩 = [
        RefSource(
            "water source",
            FixedProfile(20),
            StrategicProfile([
                OperationalProfile([1, 6, 1, 1]),
                OperationalProfile([1, 1, 5, 1]),
            ]),
            FixedProfile(0),
            Dict(water => 1),
        ),
        HydroGate("gate", cap, FixedProfile(1), opex_fixed, water, gate_data),
        RefSink(
            "ocean",
            OperationalProfile([6, 8, 12, 6]),
            Dict(:surplus => FixedProfile(2), :deficit => FixedProfile(5)),
            Dict(water => 1),
        ),
    ]

    # Connect the nodes
    ℒ = [
        Direct("source-gate", 𝒩[1], 𝒩[2]),
        Direct("gate-ocean", 𝒩[2], 𝒩[3]),
    ]

    # Input data structure
    case = Case(𝒯, 𝒫, [𝒩, ℒ])

    return case, modeltype
end

function gate_model(; kwargs...)
    case, modeltype = gate_case(; kwargs...)
    m = create_model(case, modeltype)
    return m, case, modeltype
end

"""
    gate_schedule_gap(m, n::HydroGate, c::ScheduleConstraint, t)

Return the left-hand side minus the right-hand side of the schedule constraint `c` of the
gate `n` in operational period `t`, that is the flow out of the gate plus the up penalty
(if it exists) minus the down penalty (if it exists) minus the scheduled value times the
installed capacity.
"""
function gate_schedule_gap(m, n::HydroGate, c::ScheduleConstraint, t)
    gap = value(m[:flow_out][n, t, water]) - value(m[:cap_inst][n, t]) * EMRP.value(c, t)
    EMRP.has_penalty_up(c, t) && (gap += value(m[:gate_penalty_up][n, t, water]))
    EMRP.has_penalty_down(c, t) && (gap -= value(m[:gate_penalty_down][n, t, water]))
    return gap
end

"""
    gate_penalty_cost(m, n::HydroGate, t)

Return the penalty costs of the gate `n` in operational period `t`, that is the sum of the
penalty variables times the penalties of all schedule constraints of the node.
"""
function gate_penalty_cost(m, n::HydroGate, t)
    cost = 0.0
    for c ∈ EMRP.constraint_data(n)
        if EMRP.has_penalty_up(c, t)
            cost += value(m[:gate_penalty_up][n, t, water]) * EMRP.penalty(c, t)
        end
        if EMRP.has_penalty_down(c, t)
            cost += value(m[:gate_penalty_down][n, t, water]) * EMRP.penalty(c, t)
        end
    end
    return cost
end

# Test that the fields of a `HydroGate` are correctly checked
# - EMB.check_node(n::HydroGate, 𝒯::TimeStructure, modeltype::EnergyModel, check_timeprofiles::Bool)
@testset "Check functions" begin
    # Set the global to true to suppress the error message
    EMB.TEST_ENV = true

    # Test that a negative capacity is caught, also in a later strategic period
    @test_throws AssertionError gate_model(; cap = StrategicProfile([10, -8]))

    # Test that the check of the fixed OPEX is called
    @test_throws AssertionError gate_model(; opex_fixed = FixedProfile(-5))

    # Set the global to false to allow for error messages again
    EMB.TEST_ENV = false
end

# Test that the utility functions of a `HydroGate` return the correct values
@testset "Utility functions" begin
    # Create the node and a time structure for the indexed extraction functions
    𝒯 = TwoLevel(2, 1, SimpleTimes(4, 1))
    sched = ScheduleConstraint{MinSchedule}(
        nothing,
        FixedProfile(0.5),
        FixedProfile(true),
        FixedProfile(Inf),
    )
    data = ExtensionData[EmptyData(), sched]
    gate = HydroGate(
        "gate",
        FixedProfile(10),
        FixedProfile(2),
        FixedProfile(3),
        water,
        data,
    )

    @testset "Identification functions" begin
        # Functions of EnergyModelsBase
        @test has_capacity(gate)
        @test has_input(gate)
        @test has_output(gate)
        @test has_opex(gate)
        @test !has_emissions(gate)
    end

    @testset "Extraction functions" begin
        # Functions of EnergyModelsBase
        @test capacity(gate) == FixedProfile(10)
        @test all(capacity(gate, t) == 10 for t ∈ 𝒯)
        @test opex_var(gate) == FixedProfile(2)
        @test all(opex_var(gate, t) == 2 for t ∈ 𝒯)
        @test opex_fixed(gate) == FixedProfile(3)
        @test all(opex_fixed(gate, t_inv) == 3 for t_inv ∈ strategic_periods(𝒯))
        @test node_data(gate) == data

        # New methods of the package for functions of EnergyModelsBase
        @test inputs(gate) == [water]
        @test inputs(gate, water) == 1
        @test outputs(gate) == [water]
        @test outputs(gate, water) == 1

        # New functions of the package
        @test EMRP.constraint_data(gate) == [sched]
        @test isa(EMRP.constraint_data(gate), Vector{ScheduleConstraint})
    end
end

# Test that all constructors of a `HydroGate` result in the same node
@testset "Constructor methods" begin
    args = ("gate", FixedProfile(10), FixedProfile(2), FixedProfile(3), water)
    fnames = fieldnames(HydroGate)

    # Test the constructor without `data` against the inner constructor
    n_ref = HydroGate(args..., ExtensionData[])
    n_def = HydroGate(args...)
    @test all(getproperty(n_def, field) == getproperty(n_ref, field) for field ∈ fnames)
end

# Test that the constraints of a `HydroGate` are correctly implemented
@testset "Constraint implementation" begin
    function gate_standard_test(m, case)
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)
        𝒯ᴵⁿᵛ = strategic_periods(𝒯)
        𝒞 = EMRP.constraint_data(n)
        𝒞_min = filter(c -> isa(c, ScheduleConstraint{MinSchedule}), 𝒞)
        𝒞_max = filter(c -> isa(c, ScheduleConstraint{MaxSchedule}), 𝒞)
        𝒞_equal = filter(c -> isa(c, ScheduleConstraint{EqualSchedule}), 𝒞)

        # Test that the penalty variables exist only in periods with an active schedule
        # with a finite penalty that requires them
        # - EMB.variables_node(m, 𝒩::Vector{HydroGate}, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test all(
            haskey(m[:gate_penalty_up], (n, t, water)) ==
                any(EMRP.has_penalty_up(c, t) for c ∈ 𝒞)
        for t ∈ 𝒯)
        @test all(
            haskey(m[:gate_penalty_down], (n, t, water)) ==
                any(EMRP.has_penalty_down(c, t) for c ∈ 𝒞)
        for t ∈ 𝒯)

        # Test that a `MinSchedule` is fulfilled in its active periods, with the penalty
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MinSchedule})
        @test all(
            gate_schedule_gap(m, n, c, t) ⪆ 0
        for c ∈ 𝒞_min for t ∈ 𝒯 if EMRP.is_active(c, t))

        # Test that a `MaxSchedule` is fulfilled in its active periods, with the penalty
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MaxSchedule})
        @test all(
            gate_schedule_gap(m, n, c, t) ⪅ 0
        for c ∈ 𝒞_max for t ∈ 𝒯 if EMRP.is_active(c, t))

        # Test that an `EqualSchedule` is fulfilled in its active periods, including the
        # penalties
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{EqualSchedule})
        @test all(
            isapprox(gate_schedule_gap(m, n, c, t), 0; atol = TEST_ATOL)
        for c ∈ 𝒞_equal for t ∈ 𝒯 if EMRP.is_active(c, t))

        # Test that the variable OPEX is the usage times the OPEX plus the penalty costs
        # - EMB.constraints_opex_var(m, n::Union{HydroGate, HydroUnit}, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        @test all(
            isapprox(
                value(m[:opex_var][n, t_inv]),
                sum(
                    scale_op_sp(t_inv, t) *
                    (value(m[:cap_use][n, t]) * opex_var(n, t) + gate_penalty_cost(m, n, t))
                for t ∈ t_inv);
                atol = TEST_ATOL,
            )
        for t_inv ∈ 𝒯ᴵⁿᵛ)
    end

    # Create, optimize, and test the model through the standard tests
    gate_optimize =
        (; kwargs...) -> element_optimize(gate_model, gate_standard_test; kwargs...)

    @testset "Base case" begin
        m, case, modeltype = gate_optimize()
        n = get_nodes(case)[2]
        sink = get_nodes(case)[3]
        𝒯 = get_time_struct(case)

        # Test the flow through the gate
        # Sp1: delivery up to the demand [6, 8, 12, 6] or the capacity of 10, none in
        #      period 2 as the cost 6 + 1 is above the deficit price 5
        # Sp2: delivery up to the demand or the capacity of 8, none in period 3 as the cost
        #      5 + 1 is above the deficit price 5
        # - EMB.constraints_opex_var(m, n::Union{HydroGate, HydroUnit}, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        exp_val = StrategicProfile([
            OperationalProfile([6, 0, 10, 6]),
            OperationalProfile([6, 8, 0, 6]),
        ])
        @test all(
            isapprox(value(m[:flow_out][n, t, water]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the deficit of the sink
        # Sp1: demand not covered in period 2 (8) and period 3 (2)
        # Sp2: demand not covered in period 3 (12)
        # - EMB.constraints_opex_var(m, n::Union{HydroGate, HydroUnit}, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        exp_val = StrategicProfile([
            OperationalProfile([0, 8, 2, 0]),
            OperationalProfile([0, 0, 12, 0]),
        ])
        @test all(
            isapprox(value(m[:sink_deficit][sink, t]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the objective (source, gate with OPEX 1, deficit)
        # Sp1: 12 * 1 + (0 + 0 + 40) * 1 + (10 + 10 + 10) * 2 + 12 * 4 = 160
        # Sp2: 12 * 1 + 16 * 1 + 60 * 2 + 12 * 4 = 196
        @test objective_value(m) ≈ -(2 * 160 + 3 * 196)
    end

    @testset "Hard EqualSchedule" begin
        # The flow is a share of the capacity in all periods
        schedule_profile = OperationalProfile([0.4, 0.5, 0.0, 0.9])
        gate_data = [
            ScheduleConstraint{EqualSchedule}(
                nothing,
                schedule_profile,       # value
                FixedProfile(true),     # flag
                FixedProfile(Inf),      # penalty
            ),
        ]
        m, case, modeltype = gate_optimize(; gate_data)
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)

        # Test that the flow equals the value times the installed capacity
        # Sp1: capacity of 10 times [0.4, 0.5, 0, 0.9]
        # Sp2: capacity of 8 times [0.4, 0.5, 0, 0.9]
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{EqualSchedule})
        exp_val = StrategicProfile([
            OperationalProfile([4.0, 5.0, 0.0, 9.0]),
            OperationalProfile([3.2, 4.0, 0.0, 7.2]),
        ])
        @test all(
            isapprox(value(m[:flow_out][n, t, water]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)
    end

    @testset "Soft EqualSchedule, varying flags" begin
        # The schedule is only active in periods 2 and 3
        flags = OperationalProfile([false, true, true, false])
        gate_data = [
            ScheduleConstraint{EqualSchedule}(
                nothing,
                FixedProfile(0.5),                      # value
                flags,                                  # flag
                OperationalProfile([9, 1, 4, 9]),       # penalty
            ),
        ]
        m, case, modeltype = gate_optimize(; gate_data)
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)
        𝒯ᵃ = [t for t ∈ 𝒯 if flags[t]]

        # Test the flow through the gate (base case in the inactive periods)
        # Marginal cost of delivery is the source price plus 1 minus the deficit price 5,
        # the target is 5 in Sp1 and 4 in Sp2
        # Sp1: period 2 violated as the penalty 1 is below the marginal cost 2, target met
        #      in period 3 as the penalty 4 is above the cost reduction 3
        # Sp2: period 2 violated as the penalty 1 is below the cost reduction 3, target met
        #      in period 3 as the penalty 4 is above the marginal cost 1
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{EqualSchedule})
        exp_val = StrategicProfile([
            OperationalProfile([6, 0, 5, 6]),
            OperationalProfile([6, 8, 4, 6]),
        ])
        @test all(
            isapprox(value(m[:flow_out][n, t, water]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the penalty variables in the active periods
        # Sp1: up penalty of 5 in period 2 (flow below the target)
        # Sp2: down penalty of 4 in period 2 (flow above the target)
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{EqualSchedule})
        exp_val = StrategicProfile([
            OperationalProfile([0, 5, 0, 0]),
            OperationalProfile([0, 0, 0, 0]),
        ])
        @test all(
            isapprox(value(m[:gate_penalty_up][n, t, water]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯ᵃ)
        exp_val = StrategicProfile([
            OperationalProfile([0, 0, 0, 0]),
            OperationalProfile([0, 4, 0, 0]),
        ])
        @test all(
            isapprox(
                value(m[:gate_penalty_down][n, t, water]), exp_val[t]; atol = TEST_ATOL
            )
        for t ∈ 𝒯ᵃ)

        # Test that the up penalty variables are extracted for all operational periods
        # - EMRP.get_var_pen_up(m, n::HydroGate, 𝒯::TimeStructure, data::ScheduleConstraint)
        @test EMRP.get_var_pen_up(m, n, 𝒯, gate_data[1]) ==
              m[:gate_penalty_up][n, :, water]

        # Test that the down penalty variables are extracted for all operational periods
        # - EMRP.get_var_pen_down(m, n::HydroGate, 𝒯::TimeStructure, data::ScheduleConstraint)
        @test EMRP.get_var_pen_down(m, n, 𝒯, gate_data[1]) ==
              m[:gate_penalty_down][n, :, water]
    end

    @testset "Hard MinSchedule and soft MaxSchedule, varying penalty" begin
        gate_data = [
            ScheduleConstraint{MinSchedule}(
                nothing,
                FixedProfile(0.6),                      # value
                FixedProfile(true),                     # flag
                FixedProfile(Inf),                      # penalty
            ),
            ScheduleConstraint{MaxSchedule}(
                nothing,
                FixedProfile(0.8),                      # value
                FixedProfile(true),                     # flag
                OperationalProfile([1, 4, 2, 1]),       # penalty
            ),
        ]
        m, case, modeltype = gate_optimize(; gate_data)
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)

        # Test the flow through the gate
        # Minimum 6 (Sp1) and 4.8 (Sp2), maximum 8 (Sp1) and 6.4 (Sp2)
        # Sp1: period 2 raised to the minimum, period 3 above the maximum as the penalty 2
        #      is below the marginal benefit 3 of the delivery
        # Sp2: period 2 reduced to the maximum as the penalty 4 is above the marginal
        #      benefit 3, period 3 raised to the minimum
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MinSchedule})
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MaxSchedule})
        exp_val = StrategicProfile([
            OperationalProfile([6.0, 6.0, 10.0, 6.0]),
            OperationalProfile([6.0, 6.4, 4.8, 6.0]),
        ])
        @test all(
            isapprox(value(m[:flow_out][n, t, water]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the down penalty variables
        # Sp1: flow of 10 exceeds the maximum of 8 in period 3
        # Sp2: no violation
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MaxSchedule})
        exp_val = StrategicProfile([
            OperationalProfile([0, 0, 2, 0]),
            OperationalProfile([0, 0, 0, 0]),
        ])
        @test all(
            isapprox(
                value(m[:gate_penalty_down][n, t, water]), exp_val[t]; atol = TEST_ATOL
            )
        for t ∈ 𝒯)
    end

    @testset "Soft MinSchedule and hard MaxSchedule, varying penalty" begin
        gate_data = [
            ScheduleConstraint{MinSchedule}(
                nothing,
                FixedProfile(0.7),                      # value
                FixedProfile(true),                     # flag
                OperationalProfile([3, 1, 4, 6]),       # penalty
            ),
            ScheduleConstraint{MaxSchedule}(
                nothing,
                FixedProfile(0.9),                      # value
                FixedProfile(true),                     # flag
                FixedProfile(Inf),                      # penalty
            ),
        ]
        m, case, modeltype = gate_optimize(; gate_data)
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)

        # Test the flow through the gate
        # Minimum 7 (Sp1) and 5.6 (Sp2), maximum 9 (Sp1) and 7.2 (Sp2)
        # Sp1: period 1 stays at the demand 6 as the penalty 3 is below the surplus cost 4,
        #      period 2 without delivery as the penalty 1 is below the marginal cost 2,
        #      period 3 reduced to the maximum, period 4 raised to the minimum as the
        #      penalty 6 is above the surplus cost 4
        # Sp2: period 2 reduced to the maximum, period 3 raised to the minimum as the
        #      penalty 4 is above the marginal cost 1
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MinSchedule})
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MaxSchedule})
        exp_val = StrategicProfile([
            OperationalProfile([6.0, 0.0, 9.0, 7.0]),
            OperationalProfile([6.0, 7.2, 5.6, 6.0]),
        ])
        @test all(
            isapprox(value(m[:flow_out][n, t, water]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the up penalty variables
        # Sp1: flow below the minimum of 7 in periods 1 (by 1) and 2 (by 7)
        # Sp2: no violation
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MinSchedule})
        exp_val = StrategicProfile([
            OperationalProfile([1, 7, 0, 0]),
            OperationalProfile([0, 0, 0, 0]),
        ])
        @test all(
            isapprox(value(m[:gate_penalty_up][n, t, water]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)
    end

    @testset "Soft schedules with additional ExtensionData" begin
        # Schedules of the hard MinSchedule and soft MaxSchedule case, with `EmptyData`
        gate_data = [
            EmptyData(),
            ScheduleConstraint{MinSchedule}(
                nothing,
                FixedProfile(0.6),                      # value
                FixedProfile(true),                     # flag
                FixedProfile(Inf),                      # penalty
            ),
            ScheduleConstraint{MaxSchedule}(
                nothing,
                FixedProfile(0.8),                      # value
                FixedProfile(true),                     # flag
                OperationalProfile([1, 4, 2, 1]),       # penalty
            ),
        ]
        m, case, modeltype = gate_optimize(; gate_data)
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)

        # Test the penalty variables
        # Sp1: flow of 10 exceeds the maximum of 8 in period 3
        # Sp2: no violation
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MaxSchedule})
        exp_val = StrategicProfile([
            OperationalProfile([0, 0, 2, 0]),
            OperationalProfile([0, 0, 0, 0]),
        ])
        @test all(
            isapprox(
                value(m[:gate_penalty_down][n, t, water]), exp_val[t]; atol = TEST_ATOL
            )
        for t ∈ 𝒯)
    end
end

# Test that a `HydroGate` can be read from and written to input files
@testset "Input processing" begin
    @testset "Reading" begin
        case, modeltype = gate_case()
        𝒯 = get_time_struct(case)
        case_data = EMInp.CaseData(𝒯, get_products(case), modeltype)

        # Test that the node is created from the input data
        # - EMInp.create_single_node(node_type::Type{HydroGate}, id, node_data::Dict, case_data::AbstractCaseData, storyline::AbstractStoryline, modeltype::EnergyModel)
        node_data = Dict(
            "type" => "HydroGate",
            "capacity" => [10, 8],
            "OPEX_variable" => 1,
            "OPEX_fixed" => 0,
            "resource_water" => "Water",
        )
        node_type = EMInp.NODE_MAP[node_data["type"]]
        args = (node_data, case_data, BaseStoryline(), modeltype)
        n = EMInp.create_single_node(node_type, "gate", args...)
        n_ref = get_nodes(case)[2]
        @test typeof(n) == typeof(n_ref)
        @test all(
            getproperty(n, f) == getproperty(n_ref, f)
        for f ∈ fieldnames(typeof(n)) if f ≠ :cap)
        @test all(capacity(n, t) == capacity(n_ref, t) for t ∈ 𝒯)
    end

    @testset "Writing" begin
        # Test that the node is written to input files and read again
        # - EMInp.input_map(node::HydroGate)
        case, modeltype = gate_case()
        𝒯 = get_time_struct(case)
        dir = mktempdir()
        create_input_files(case, modeltype, dir; casename = "case_gate")
        case_inp, _ = setup_case(dir, OperationalModel, 𝒯, BaseCase("case_gate"))
        n = only(filter(n -> n.id == "gate", get_nodes(case_inp)))
        n_ref = get_nodes(case)[2]
        @test typeof(n) == typeof(n_ref)
        @test all(capacity(n, t) == capacity(n_ref, t) for t ∈ 𝒯)
        @test opex_var(n) == opex_var(n_ref)
        @test opex_fixed(n) == opex_fixed(n_ref)
        @test inputs(n) == [water]
        @test isempty(EMB.node_data(n))
    end
end

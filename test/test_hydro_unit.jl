# Declare all resources of the case
power = ResourceCarrier("Power", 0.0)
water = ResourceCarrier("Water", 0.0)
co2 = ResourceEmit("CO₂", 1.0)

# Declare the tested types of `HydroUnit`
hunit_types = [HydroGenerator, HydroPump]

# PQ curve, installed capacity and electricity price of the unit in the default case
hunit_pq(::Type{HydroGenerator}) = PqPoints([0, 10, 20] / 20, [0, 10, 22] / 20)
hunit_pq(::Type{HydroPump}) = PqPoints([0, 15, 30] / 30, [0, 12, 20] / 30)
hunit_cap(::Type{HydroGenerator}) = FixedProfile(20)
hunit_cap(::Type{HydroPump}) = FixedProfile(30)
hunit_price(::Type{HydroGenerator}) =
    StrategicProfile([OperationalProfile([5, 8, 10]), OperationalProfile([10, 5, 8])])
hunit_price(::Type{HydroPump}) =
    StrategicProfile([OperationalProfile([10, 7, 4]), OperationalProfile([4, 10, 7])])

"""
    HUnitTestPqCurve <: EMRP.AbstractPqCurve

Test PQ curve with a single linear segment that produces `eff` units of power per unit of
water. It has no methods of `EMRP.constraints_capacity_pq` and
`EMRP.constraints_flow_out_pq` and hence uses the legacy function
`EMRP.build_pq_constaints`.
"""
struct HUnitTestPqCurve <: EMRP.AbstractPqCurve
    eff::Float64
end
EMRP.discharge_segments(pq::HUnitTestPqCurve) = range(1, 1)
EMRP.max_normalized_power(pq::HUnitTestPqCurve) = 1.0
EMRP.max_normalized_flow(pq::HUnitTestPqCurve) = 1 / pq.eff
function EMRP.build_pq_constaints(m, n::EMRP.HydroUnit, pq::HUnitTestPqCurve, 𝒯)
    @constraint(m, [t ∈ 𝒯],
        m[:discharge_segment][n, t, 1] ≤ m[:cap_inst][n, t] / pq.eff
    )
    @constraint(m, [t ∈ 𝒯],
        m[:cap_use][n, t] == m[:discharge_segment][n, t, 1] * pq.eff
    )
    @constraint(m, [t ∈ 𝒯],
        m[:flow_out][n, t, EMRP.water_resource(n)] == m[:discharge_segment][n, t, 1]
    )
end

"""
    hunit_case(; kwargs...)

Create the `Case` and `modeltype` for the `HydroUnit` tests. The unit is supplied by a water
source and a market for electricity.

The `HydroGenerator` takes water at a price of 6 per unit and sells the electricity at the
price `price`, which is 5, 8, and 10 in the operational periods of the first and 10, 5, and
8 in those of the second strategic period. The unit has a variable OPEX of 1 per unit of
electricity. It uses the first segment of its PQ curve, which converts one unit of water
into one unit of electricity, from a price of 7 on, and the second segment, which converts
it with an efficiency of 5/6, from a price of 8.2 on.

The `HydroPump` consumes electricity at the price `price`, which is 10, 7, and 4 in the
first and 4, 10, and 7 in the second strategic period, and the unit has a variable OPEX of 1
per unit of electricity. It delivers its water to a sink that values it at 12 per unit. It
uses the first segment of its PQ curve, which requires 1.25 units of electricity per unit of
water, up to a price of 8.6, and the second segment, which requires 1.875 units, up to a
price of 5.4.
"""
function hunit_case(;
    hunit_type = HydroGenerator,
    𝒯 = TwoLevel([2, 3], SimpleTimes([1, 2, 1]); op_per_strat = 4),
    cap = hunit_cap(hunit_type),
    pq_curve = hunit_pq(hunit_type),
    opex_fixed = FixedProfile(0),
    price = hunit_price(hunit_type),
    hunit_data = ExtensionData[],
    modeltype = OperationalModel(
        Dict(co2 => FixedProfile(100)),
        Dict(co2 => FixedProfile(0)),
        co2,
    ),
)
    # Define the different resources
    𝒫 = [water, power, co2]

    # Create the unit and the nodes it is connected to
    unit = hunit_type(
        "hydro unit",
        cap,
        pq_curve,
        FixedProfile(1),
        opex_fixed,
        power,
        water,
        hunit_data,
    )
    if hunit_type == HydroGenerator
        𝒩 = [
            RefSource(
                "water source",
                FixedProfile(100),
                FixedProfile(6),
                FixedProfile(0),
                Dict(water => 1),
            ),
            unit,
            RefSink(
                "water sink",
                FixedProfile(0),
                Dict(:surplus => FixedProfile(0), :deficit => FixedProfile(1000)),
                Dict(water => 1),
            ),
            RefSink(
                "market",
                FixedProfile(0),
                Dict(:surplus => price * -1, :deficit => FixedProfile(1000)),
                Dict(power => 1),
            ),
        ]
        ℒ = [
            Direct("water source-unit", 𝒩[1], 𝒩[2]),
            Direct("unit-water sink", 𝒩[2], 𝒩[3]),
            Direct("unit-market", 𝒩[2], 𝒩[4]),
        ]
    else
        𝒩 = [
            RefSource(
                "water source",
                FixedProfile(100),
                FixedProfile(0),
                FixedProfile(0),
                Dict(water => 1),
            ),
            unit,
            RefSink(
                "water sink",
                FixedProfile(0),
                Dict(:surplus => FixedProfile(-12), :deficit => FixedProfile(1000)),
                Dict(water => 1),
            ),
            RefSource(
                "power source",
                FixedProfile(100),
                price,
                FixedProfile(0),
                Dict(power => 1),
            ),
        ]
        ℒ = [
            Direct("water source-unit", 𝒩[1], 𝒩[2]),
            Direct("unit-water sink", 𝒩[2], 𝒩[3]),
            Direct("power source-unit", 𝒩[4], 𝒩[2]),
        ]
    end

    # Input data structure
    case = Case(𝒯, 𝒫, [𝒩, ℒ])

    return case, modeltype
end

function hunit_model(; kwargs...)
    case, modeltype = hunit_case(; kwargs...)
    m = create_model(case, modeltype)
    return m, case, modeltype
end

"""
    hunit_schedule_gap(m, n::HydroUnit, c::ScheduleConstraint, t)

Return the left-hand side minus the right-hand side of the schedule constraint `c` of the
unit `n` in operational period `t`, that is the scheduled flow (inflow of a `HydroPump`,
outflow of a `HydroGenerator`) of the resource of `c` plus the up penalty (if it exists)
minus the down penalty (if it exists) minus the scheduled value times the installed capacity
times the normalized maximum of the resource.
"""
function hunit_schedule_gap(m, n::EMRP.HydroUnit, c::ScheduleConstraint, t)
    p = EMRP.resource(c)
    var_sched = isa(n, HydroPump) ? m[:flow_in][n, t, p] : m[:flow_out][n, t, p]
    mult = if p == EMRP.electricity_resource(n)
        EMRP.max_normalized_power(n)
    else
        EMRP.max_normalized_flow(n)
    end
    gap = value(var_sched) - value(m[:cap_inst][n, t]) * mult * EMRP.value(c, t)
    EMRP.has_penalty_up(c, t, p) && (gap += value(m[:gen_penalty_up][n, t, p]))
    EMRP.has_penalty_down(c, t, p) && (gap -= value(m[:gen_penalty_down][n, t, p]))
    return gap
end

# Test that the fields of a `HydroUnit` are correctly checked
# - EMB.check_node(n::HydroUnit, 𝒯::TimeStructure, modeltype::EnergyModel, check_timeprofiles::Bool)
@testset "Check functions" begin
    # Set the global to true to suppress the error message
    EMB.TEST_ENV = true

    # Test that a PQ curve with the wrong curvature is rejected for both types, concave
    # for the generator and convex for the pump
    for (hunit_type, pq_curve) ∈ [
        (HydroGenerator, PqPoints([0, 0.2, 1], [0, 0.5, 1.1])),
        (HydroPump, PqPoints([0, 0.5, 1], [0, 0.5, 1.1])),
    ]
        @test_throws AssertionError hunit_model(; hunit_type, pq_curve)
    end

    # Test that a negative capacity is caught, also in a later strategic period
    @test_throws AssertionError hunit_model(; cap = StrategicProfile([20, -16]))

    # Test that the check of the fixed OPEX is called
    @test_throws AssertionError hunit_model(; opex_fixed = FixedProfile(-5))

    # Test that PQ curves with vectors of different length are rejected
    @test_throws AssertionError hunit_model(; pq_curve = PqPoints([0, 0.5, 1], [0, 1]))

    # Test that a PQ curve with a single power or discharge point is rejected (the
    # lengths differ as well, so two branches are triggered)
    @test_throws AssertionError hunit_model(; pq_curve = PqPoints([0.0], [0, 1]))
    @test_throws AssertionError hunit_model(; pq_curve = PqPoints([0, 1], [0.0]))

    # Test that a PQ curve whose power or discharge does not start at zero is rejected
    # (linear, so no other branch is triggered)
    pq_curve = PqPoints([0.25, 0.625, 1], [0, 0.5, 1])
    @test_throws AssertionError hunit_model(; pq_curve)
    pq_curve = PqPoints([0, 0.5, 1], [0.25, 0.625, 1])
    @test_throws AssertionError hunit_model(; pq_curve)

    # Test that a PQ curve whose power or discharge is not strictly increasing is
    # rejected (equal slopes or no slopes, so no other branch is triggered)
    pq_curve = PqPoints([0, -0.5, -1], [0, 0.5, 1])
    @test_throws AssertionError hunit_model(; pq_curve)
    pq_curve = PqPoints([0, 0.5, 1], [0, -0.5, -1])
    @test_throws AssertionError hunit_model(; pq_curve)

    # Test that PQ curves for which neither vector ends at one are rejected, for end
    # values below and above one
    for pq_curve ∈ [
        PqPoints([0, 0.4, 0.8], [0, 0.45, 0.9]),
        PqPoints([0, 0.6, 1.2], [0, 0.55, 1.1]),
    ]
        @test_throws AssertionError hunit_model(; pq_curve)
    end

    # Set the global to false to allow for error messages again
    EMB.TEST_ENV = false
end

# Test that the utility functions of a `HydroUnit` return the correct values
@testset "Utility functions" begin
    # Create the nodes with the same field values and a time structure for the indexed
    # extraction functions
    𝒯 = TwoLevel([2, 3], SimpleTimes([1, 2, 1]); op_per_strat = 4)
    𝒯ᴵⁿᵛ = strategic_periods(𝒯)
    pq = PqPoints([0, 10, 20] / 20, [0, 10, 22] / 20)
    sched = ScheduleConstraint{MinSchedule}(
        power,
        FixedProfile(0.5),
        FixedProfile(true),
        FixedProfile(Inf),
    )
    data = ExtensionData[EmptyData(), sched]
    nodes = [
        hunit_type(
            "hydro unit",
            FixedProfile(20),
            pq,
            FixedProfile(3),
            FixedProfile(5),
            power,
            water,
            data,
        ) for hunit_type ∈ hunit_types
    ]
    gen, pump = nodes

    @testset "Identification functions" begin
        # Functions of EnergyModelsBase
        @test all(has_input(n) for n ∈ nodes)
        @test all(has_output(n) for n ∈ nodes)
        @test all(has_capacity(n) for n ∈ nodes)
        @test all(has_opex(n) for n ∈ nodes)
        @test all(!has_emissions(n) for n ∈ nodes)
    end

    @testset "Extraction functions" begin
        @testset "$(nameof(typeof(n)))" for n ∈ nodes
            # Functions of EnergyModelsBase
            @test capacity(n) == FixedProfile(20)
            @test all(capacity(n, t) == 20 for t ∈ 𝒯)
            @test opex_var(n) == FixedProfile(3)
            @test all(opex_var(n, t) == 3 for t ∈ 𝒯)
            @test opex_fixed(n) == FixedProfile(5)
            @test all(opex_fixed(n, t_inv) == 5 for t_inv ∈ 𝒯ᴵⁿᵛ)
            @test node_data(n) == data

            # New functions of the package
            @test EMRP.electricity_resource(n) == power
            @test EMRP.water_resource(n) == water
            @test EMRP.pq_curve(n) == pq
            @test EMRP.max_normalized_power(n) ≈ 1
            @test EMRP.max_normalized_flow(n) ≈ 1.1
            @test EMRP.discharge_segments(n) == range(1, 2)
            @test EMRP.constraint_data(n) == [sched]
            @test isa(EMRP.constraint_data(n), Vector{ScheduleConstraint})
        end

        # New methods of the package for functions of EnergyModelsBase
        @test inputs(gen) == [water]
        @test all(inputs(gen, p) == 1 for p ∈ [water, power])
        @test outputs(gen) == [water, power]
        @test all(outputs(gen, p) == 1 for p ∈ [water, power])
        @test inputs(pump) == [water, power]
        @test all(inputs(pump, p) == 1 for p ∈ [water, power])
        @test outputs(pump) == [water]
        @test all(outputs(pump, p) == 1 for p ∈ [water, power])
    end

    @testset "PQ curve" begin
        @test EMRP.power_level(pq) == [0, 0.5, 1]
        @test all(EMRP.power_level(pq, i) == [0, 0.5, 1][i] for i ∈ 1:3)
        @test EMRP.discharge_level(pq) ≈ [0, 0.5, 1.1]
        @test all(EMRP.discharge_level(pq, i) ≈ [0, 0.5, 1.1][i] for i ∈ 1:3)
        @test EMRP.discharge_segments(pq) == range(1, 2)
        @test EMRP.max_normalized_power(pq) ≈ 1
        @test EMRP.max_normalized_flow(pq) ≈ 1.1
    end

    @testset "PQ curve without own methods" begin
        # The test curve only defines the accessors of a curve, so the model warns about
        # the legacy function
        pq_test = HUnitTestPqCurve(0.8)
        m, case, modeltype = @test_logs (:warn, r"build_pq_constaints") hunit_model(;
            hunit_type = HydroGenerator,
            pq_curve = pq_test,
        )
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)

        # Test that the model falls back on the legacy function `build_pq_constaints` (with
        # a warning), which creates one discharge segment per period
        # - EMRP.constraints_capacity_pq(m, n::HydroUnit, pq::AbstractPqCurve, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test all(length(m[:discharge_segment][n, t, :]) == 1 for t ∈ 𝒯)
    end
end

# Test that all constructors of a `HydroUnit` and of a `PqPoints` result in the same object
@testset "Constructor methods" begin
    pq = PqPoints([0, 10, 20] / 20, [0, 10, 22] / 20)
    args = (
        "hydro unit",
        FixedProfile(20),
        pq,
        FixedProfile(3),
        FixedProfile(5),
        power,
        water,
    )
    for hunit_type ∈ hunit_types
        fnames = fieldnames(hunit_type)
        n_ref = hunit_type(args..., ExtensionData[])
        n_def = hunit_type(args...)
        @test all(
            getproperty(n_def, field) == getproperty(n_ref, field)
        for field ∈ fnames)
    end

    # Test that the energy equivalent constructor creates a linear PQ curve
    pq_ref = PqPoints([0.0, 1.0], [0.0, 0.25])
    pq_eq = PqPoints(4)
    @test all(
        getproperty(pq_eq, field) == getproperty(pq_ref, field)
    for field ∈ fieldnames(PqPoints))
end

# Test that the constraints of a `HydroUnit` are correctly implemented
@testset "Constraint implementation" begin
    function hunit_standard_test(m, case)
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)
        𝒯ᴵⁿᵛ = strategic_periods(𝒯)
        pq = EMRP.pq_curve(n)
        segs = EMRP.discharge_segments(n)
        p_w = EMRP.water_resource(n)
        p_el = EMRP.electricity_resource(n)

        # Reassign the values of the variables
        var_use = value.(m[:cap_use][n, :])
        var_inst = value.(m[:cap_inst][n, :])
        var_seg = value.(m[:discharge_segment][n, :, :])
        var_out = value.(m[:flow_out][n, :, :])
        var_in = value.(m[:flow_in][n, :, :])

        # Test that the discharge segments are created for all periods and segments
        # - EMB.variables_node(m, 𝒩::Vector{<:HydroUnit}, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test all(length(m[:discharge_segment][n, t, :]) == length(segs) for t ∈ 𝒯)
        @test all(
            lower_bound(m[:discharge_segment][n, t, q]) == 0
        for t ∈ 𝒯 for q ∈ segs)

        # Test that a penalty variable exists in a period for a resource exactly if a
        # schedule of the node with a finite penalty is active in that direction
        # - EMB.variables_node(m, 𝒩::Vector{<:HydroUnit}, 𝒯::TimeStructure, modeltype::EnergyModel)
        schedules = EMRP.constraint_data(n)
        @test all(
            haskey(m[:gen_penalty_up], (n, t, p)) ==
                any(EMRP.has_penalty_up(c, t, p) for c ∈ schedules)
        for t ∈ 𝒯 for p ∈ [p_w, p_el])
        @test all(
            haskey(m[:gen_penalty_down], (n, t, p)) ==
                any(EMRP.has_penalty_down(c, t, p) for c ∈ schedules)
        for t ∈ 𝒯 for p ∈ [p_w, p_el])

        # Test that the capacity usage is limited by the maximum power of the PQ curve
        # - EMB.constraints_capacity(m, n::HydroUnit, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test all(var_use[t] ⪅ var_inst[t] * EMRP.max_normalized_power(n) for t ∈ 𝒯)

        # Test that the segments are limited by the capacity and that the capacity usage is
        # the sum of the segments scaled by the slope
        # - EMRP.constraints_capacity_pq(m, n::HydroUnit, pq::PqPoints, 𝒯::TimeStructure, modeltype::EnergyModel)
        η = [
            (EMRP.power_level(pq, q+1) - EMRP.power_level(pq, q)) /
            (EMRP.discharge_level(pq, q+1) - EMRP.discharge_level(pq, q))
        for q ∈ segs]
        @test all(
            var_seg[t, q] ⪅
                var_inst[t] * (EMRP.discharge_level(pq, q+1) - EMRP.discharge_level(pq, q))
        for t ∈ 𝒯 for q ∈ segs)
        @test all(
            isapprox(var_use[t], sum(var_seg[t, q] * η[q] for q ∈ segs); atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test that the water flow is the sum of the segments
        # - EMRP.constraints_flow_out_pq(m, n::HydroUnit, pq::PqPoints, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test all(
            isapprox(var_out[t, p_w], sum(var_seg[t, q] for q ∈ segs); atol = TEST_ATOL)
        for t ∈ 𝒯)

        if isa(n, HydroGenerator)
            # Test that the water inflow of a generator is its water outflow
            # - EMB.constraints_flow_in(m, n::HydroGenerator, 𝒯::TimeStructure, modeltype::EnergyModel)
            @test all(
                isapprox(var_in[t, p_w], var_out[t, p_w]; atol = TEST_ATOL)
            for t ∈ 𝒯)

            # Test that the electricity outflow of a generator is the capacity usage
            # - EMB.constraints_flow_out(m, n::HydroGenerator, 𝒯::TimeStructure, modeltype::EnergyModel)
            @test all(
                isapprox(var_out[t, p_el], var_use[t]; atol = TEST_ATOL)
            for t ∈ 𝒯)
        else
            # Test that the electricity inflow of a pump is the capacity usage
            # - EMB.constraints_flow_in(m, n::HydroPump, 𝒯::TimeStructure, modeltype::EnergyModel)
            @test all(
                isapprox(var_in[t, p_el], var_use[t]; atol = TEST_ATOL)
            for t ∈ 𝒯)

            # Test that the water outflow of a pump is its water inflow
            # - EMB.constraints_flow_out(m, n::HydroPump, 𝒯::TimeStructure, modeltype::EnergyModel)
            @test all(
                isapprox(var_out[t, p_w], var_in[t, p_w]; atol = TEST_ATOL)
            for t ∈ 𝒯)
        end

        # Test that a `MinSchedule` is fulfilled in its active periods, with the penalty
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MinSchedule})
        @test all(
            hunit_schedule_gap(m, n, c, t) ⪆ 0
        for c ∈ filter(c -> isa(c, ScheduleConstraint{MinSchedule}), schedules)
            for t ∈ 𝒯 if EMRP.is_active(c, t))

        # Test that a `MaxSchedule` is fulfilled in its active periods, with the penalty
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MaxSchedule})
        @test all(
            hunit_schedule_gap(m, n, c, t) ⪅ 0
        for c ∈ filter(c -> isa(c, ScheduleConstraint{MaxSchedule}), schedules)
            for t ∈ 𝒯 if EMRP.is_active(c, t))

        # Test that an `EqualSchedule` is fulfilled in its active periods, including the
        # penalties
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{EqualSchedule})
        @test all(
            isapprox(hunit_schedule_gap(m, n, c, t), 0; atol = TEST_ATOL)
        for c ∈ filter(c -> isa(c, ScheduleConstraint{EqualSchedule}), schedules)
            for t ∈ 𝒯 if EMRP.is_active(c, t))

        # Test that the variable OPEX is the variable OPEX of the capacity usage plus the
        # penalties of the schedules
        # - EMB.constraints_opex_var(m, n::Union{HydroGate, HydroUnit}, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        pen_up(t_inv) = sum(
            value(m[:gen_penalty_up][n, t, EMRP.resource(c)]) *
            EMRP.penalty(c, t) * scale_op_sp(t_inv, t)
        for t ∈ t_inv for c ∈ schedules if EMRP.has_penalty_up(c, t); init = 0.0)
        pen_down(t_inv) = sum(
            value(m[:gen_penalty_down][n, t, EMRP.resource(c)]) *
            EMRP.penalty(c, t) * scale_op_sp(t_inv, t)
        for t ∈ t_inv for c ∈ schedules if EMRP.has_penalty_down(c, t); init = 0.0)
        @test all(
            isapprox(
                value(m[:opex_var][n, t_inv]),
                sum(var_use[t] * opex_var(n, t) * scale_op_sp(t_inv, t) for t ∈ t_inv) +
                pen_up(t_inv) + pen_down(t_inv);
                atol = TEST_ATOL,
            )
        for t_inv ∈ 𝒯ᴵⁿᵛ)
    end

    # Create, optimize, and test the model through the standard tests
    hunit_optimize =
        (; kwargs...) -> element_optimize(hunit_model, hunit_standard_test; kwargs...)

    # Declare the expected values of the base case per type
    # HydroGenerator, use: the price of 5 is below the cost of the first segment (7), 8
    #      pays the first segment only (8 < 8.2), and 10 pays both
    # HydroGenerator, segments: first segment of 10 (power of 10) in period 2, second
    #      segment of 12 (power of 10) in period 3; Sp2 as in Sp1 for the prices 10, 5,
    #      and 8
    # HydroGenerator, objective: profits of 10 * (8 - 1) - 6 * 10 = 10 in period 2
    #      (duration 2) and of 20 * (10 - 1) - 6 * 22 = 48 in period 3, times the duration
    #      of 2 in Sp1; profits of 48, 0, and 10 for the prices 10, 5, and 8, times the
    #      duration of 3 in Sp2
    # HydroPump, use: the price of 10 is above 8.6, so the pump is idle, 7 pays the first
    #      segment only (7 > 5.4), and 4 pays both
    # HydroPump, segments: first segment of 12 (power of 15) in the periods 2 and 3, second
    #      segment of 8 (power of 15) in period 3; Sp2 as in Sp1 for the prices 4, 10, and 7
    # HydroPump, objective: profits of 12 * 12 - 15 * (7 + 1) = 24 in period 2 (duration
    #      2) and of 12 * 20 - 30 * (4 + 1) = 90 in period 3, times the duration of 2 in
    #      Sp1; profits of 90, 0, and 24 for the prices 4, 10, and 7, times the duration of
    #      3 in Sp2
    hunit_cases = [
        (
            HydroGenerator,
            20,
            StrategicProfile([
                OperationalProfile([0, 10, 20]),
                OperationalProfile([20, 0, 10]),
            ]),
            [
                StrategicProfile([
                    OperationalProfile([0, 10, 10]),
                    OperationalProfile([10, 0, 10]),
                ]),
                StrategicProfile([
                    OperationalProfile([0, 0, 12]),
                    OperationalProfile([12, 0, 0]),
                ]),
            ],
            2 * (2 * 10 + 48) + 3 * (48 + 0 + 10),
        ),
        (
            HydroPump,
            30,
            StrategicProfile([
                OperationalProfile([0, 15, 30]),
                OperationalProfile([30, 0, 15]),
            ]),
            [
                StrategicProfile([
                    OperationalProfile([0, 12, 12]),
                    OperationalProfile([12, 0, 12]),
                ]),
                StrategicProfile([
                    OperationalProfile([0, 0, 8]),
                    OperationalProfile([8, 0, 0]),
                ]),
            ],
            2 * (2 * 24 + 90) + 3 * (90 + 0 + 24),
        ),
    ]

    @testset "Base case - $(nameof(hunit_type))" for (
        hunit_type, exp_cap, exp_use, exp_seg, exp_obj
    ) ∈ hunit_cases
        m, case, modeltype = hunit_optimize(; hunit_type)
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)

        # Test that the installed capacity is fixed to the capacity of the node
        # - EMB.constraints_capacity(m, n::HydroUnit, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test all(is_fixed(m[:cap_inst][n, t]) for t ∈ 𝒯)
        @test all(value(m[:cap_inst][n, t]) == exp_cap for t ∈ 𝒯)

        # Test the capacity usage (electricity production or consumption)
        # - EMB.constraints_capacity(m, n::HydroUnit, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test all(
            isapprox(value(m[:cap_use][n, t]), exp_use[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the discharge segments
        # - EMRP.constraints_capacity_pq(m, n::HydroUnit, pq::PqPoints, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test all(
            isapprox(value(m[:discharge_segment][n, t, q]), exp_seg[q][t]; atol = TEST_ATOL)
        for t ∈ 𝒯 for q ∈ 1:2)

        # Test the objective, which is the profit of the unit (variable OPEX 1 per unit of
        # electricity)
        @test objective_value(m) ≈ exp_obj
    end

    @testset "HydroGenerator" begin
        @testset "Hard MinSchedule and soft MaxSchedule on electricity" begin
            # Hard minimum of 5 in operational period 2 and soft maximum of 8 with a penalty
            # of 2.5 in the periods 1 and 3
            hunit_data = [
                ScheduleConstraint{MinSchedule}(
                    power,
                    FixedProfile(0.25),
                    OperationalProfile([false, true, false]),
                    FixedProfile(Inf),
                ),
                ScheduleConstraint{MaxSchedule}(
                    power,
                    FixedProfile(0.4),
                    OperationalProfile([true, false, true]),
                    FixedProfile(2.5),
                ),
            ]
            m, case, modeltype = hunit_optimize(; hunit_type = HydroGenerator, hunit_data)
            n = get_nodes(case)[2]
            𝒯 = get_time_struct(case)
            flag = OperationalProfile([true, false, true])

            # Test the electricity production
            # Sp1: idle at the price 5, first segment at 8, first segment only at 10
            #      (penalty 2.5 exceeds the profit of 1.8 per unit of the second segment,
            #      but not that of the first segment above the maximum of 3)
            # Sp2: first segment with the penalty at 10, hard minimum of 5 at the price 5,
            #      maximum of 8 at 8 (profit of 1 per unit is below the penalty)
            # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MinSchedule})
            # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MaxSchedule})
            exp_val = StrategicProfile([
                OperationalProfile([0, 10, 10]),
                OperationalProfile([10, 5, 8]),
            ])
            @test all(
                isapprox(value(m[:cap_use][n, t]), exp_val[t]; atol = TEST_ATOL)
            for t ∈ 𝒯)

            # Test the violation of the maximum
            # Sp1: 10 - 8 in period 3
            # Sp2: 10 - 8 in period 1
            # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MaxSchedule})
            exp_val = StrategicProfile([
                OperationalProfile([0, 0, 2]),
                OperationalProfile([2, 0, 0]),
            ])
            @test all(
                isapprox(
                    value(m[:gen_penalty_down][n, t, power]),
                    exp_val[t];
                    atol = TEST_ATOL,
                )
            for t ∈ 𝒯 if flag[t])
        end

        @testset "Soft and hard EqualSchedule on water" begin
            # Soft equality of 11 (0.5 of the maximum water flow of 22) with a penalty of 1
            # in the operational periods 1 and 2, hard equality of 5.5 in period 3
            hunit_data = [
                ScheduleConstraint{EqualSchedule}(
                    water,
                    FixedProfile(0.5),
                    OperationalProfile([true, true, false]),
                    FixedProfile(1),
                ),
                ScheduleConstraint{EqualSchedule}(
                    water,
                    FixedProfile(0.25),
                    OperationalProfile([false, false, true]),
                    FixedProfile(Inf),
                ),
            ]
            m, case, modeltype = hunit_optimize(; hunit_type = HydroGenerator, hunit_data)
            n = get_nodes(case)[2]
            𝒯 = get_time_struct(case)
            flag = OperationalProfile([true, true, false])

            # Test the water flow
            # Sp1: 0 at the price 5 (penalty 1 is below the loss of 2 per unit of water),
            #      11 at 8 (loss of 1/6 of the second segment is below the penalty), hard
            #      equality of 5.5 in period 3
            # Sp2: 22 at 10 (profit of 1.5 of the second segment exceeds the penalty), 0 at
            #      5, 5.5 for the hard equality
            # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{EqualSchedule})
            exp_val = StrategicProfile([
                OperationalProfile([0, 11, 5.5]),
                OperationalProfile([22, 0, 5.5]),
            ])
            @test all(
                isapprox(value(m[:flow_out][n, t, water]), exp_val[t]; atol = TEST_ATOL)
            for t ∈ 𝒯)

            # Test the violations of the soft equality
            # Sp1: 11 too little in period 1
            # Sp2: 11 too much in period 1 and 11 too little in period 2
            # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{EqualSchedule})
            exp_up = StrategicProfile([
                OperationalProfile([11, 0, 0]),
                OperationalProfile([0, 11, 0]),
            ])
            exp_down = StrategicProfile([
                OperationalProfile([0, 0, 0]),
                OperationalProfile([11, 0, 0]),
            ])
            @test all(
                isapprox(
                    value(m[:gen_penalty_up][n, t, water]),
                    exp_up[t];
                    atol = TEST_ATOL,
                ) &&
                isapprox(
                    value(m[:gen_penalty_down][n, t, water]),
                    exp_down[t];
                    atol = TEST_ATOL,
                )
            for t ∈ 𝒯 if flag[t])

            # Test that the up penalty variables are extracted for all operational periods
            # - EMRP.get_var_pen_up(m, n::HydroUnit, 𝒯::TimeStructure, data::ScheduleConstraint)
            @test EMRP.get_var_pen_up(m, n, 𝒯, hunit_data[1]) ==
                  m[:gen_penalty_up][n, :, water]

            # Test that the down penalty variables are extracted for all operational periods
            # - EMRP.get_var_pen_down(m, n::HydroUnit, 𝒯::TimeStructure, data::ScheduleConstraint)
            @test EMRP.get_var_pen_down(m, n, 𝒯, hunit_data[1]) ==
                  m[:gen_penalty_down][n, :, water]
        end
    end

    @testset "Schedules - HydroPump" begin
        # Soft minimum of 7.5 (0.25 of the maximum power of 30) in operational period 1
        # with a penalty of 1 in Sp1 and 2 in Sp2, hard equality of 9 (0.45 of the maximum
        # water flow of 20) in period 2, hard maximum of 15 in period 3, price of Sp2
        # changed so that the pump is idle in period 1 of both strategic periods
        price = StrategicProfile([
            OperationalProfile([10, 7, 4]),
            OperationalProfile([10, 4, 7]),
        ])
        hunit_data = [
            ScheduleConstraint{MinSchedule}(
                power,
                FixedProfile(0.25),
                OperationalProfile([true, false, false]),
                StrategicProfile([1, 2]),
            ),
            ScheduleConstraint{EqualSchedule}(
                water,
                FixedProfile(0.45),
                OperationalProfile([false, true, false]),
                FixedProfile(Inf),
            ),
            ScheduleConstraint{MaxSchedule}(
                power,
                FixedProfile(0.5),
                OperationalProfile([false, false, true]),
                FixedProfile(Inf),
            ),
        ]
        m, case, modeltype = hunit_optimize(; hunit_type = HydroPump, price, hunit_data)
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)
        𝒯ᴵⁿᵛ = strategic_periods(𝒯)

        # Test the electricity consumption
        # Sp1: penalty 1 is below the cost of 1.4 per unit of power in period 1, water of 9
        #      for the hard equality in period 2, hard maximum of 15 in period 3
        # Sp2: penalty 2 exceeds the cost, 7.5 in period 1, 9 units of water in period 2,
        #      15 in period 3 at the price 7
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MinSchedule})
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MaxSchedule})
        exp_val = StrategicProfile([
            OperationalProfile([0, 11.25, 15]),
            OperationalProfile([7.5, 11.25, 15]),
        ])
        @test all(
            isapprox(value(m[:cap_use][n, t]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the pumped water, which is the scheduled variable of the equality
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{EqualSchedule})
        exp_val = StrategicProfile([
            OperationalProfile([0, 9, 12]),
            OperationalProfile([6, 9, 12]),
        ])
        @test all(
            isapprox(value(m[:flow_in][n, t, water]), exp_val[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the violation of the minimum
        # Sp1: 7.5 in period 1
        # Sp2: none
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MinSchedule})
        exp_val = StrategicProfile([7.5, 0])
        @test all(
            isapprox(
                value(m[:gen_penalty_up][n, first(t_inv), power]),
                exp_val[t_inv];
                atol = TEST_ATOL,
            )
        for t_inv ∈ 𝒯ᴵⁿᵛ)
    end

    @testset "Investments" begin
        # One unit of capacity yields 0.5 * (8 - 1) - 6 * 0.5 = 0.5 at the price 8 and
        # 0.5 * (10 - 1) - 6 * 0.5 + 0.5 * (10 - 1) - 6 * 0.6 = 2.4 at 10, i.e., 6.8 per
        # unit in Sp1 and 8.7 in Sp2 with the durations, so that the capex of 10 in Sp1
        # pays off in both periods, but the capex of 12 in Sp2 does not
        inv_modeltype = InvestmentModel(
            Dict(co2 => FixedProfile(100)),
            Dict(co2 => FixedProfile(0)),
            co2,
            0.0,
        )
        inv_data = SingleInvData(
            StrategicProfile([10, 12]),
            FixedProfile(16),
            ContinuousInvestment(FixedProfile(0), FixedProfile(16)),
        )
        m, case, modeltype = hunit_optimize(;
            cap = FixedProfile(0),
            hunit_data = ExtensionData[inv_data],
            modeltype = inv_modeltype,
        )
        n = get_nodes(case)[2]
        𝒯 = get_time_struct(case)
        𝒯ᴵⁿᵛ = strategic_periods(𝒯)

        # Test the investments (limited by the maximum capacity)
        # Sp1: investment of the maximum capacity of 16
        # Sp2: no investment
        # - EMB.constraints_capacity(m, n::HydroUnit, 𝒯::TimeStructure, modeltype::EnergyModel)
        exp_val = StrategicProfile([16, 0])
        @test all(
            isapprox(value(m[:cap_add][n, t_inv]), exp_val[t_inv]; atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)
        @test all(
            isapprox(value(m[:cap_inst][n, t]), 16; atol = TEST_ATOL)
        for t ∈ 𝒯)
        exp_val = StrategicProfile([10 * 16, 0])
        @test all(
            isapprox(value(m[:cap_capex][n, t_inv]), exp_val[t_inv]; atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)

        # Test the objective, profit of 6.8 per unit in Sp1 and 8.7 in Sp2 at the
        # capacity of 16 minus the capex of 10 per unit
        # The PQ curve follows the invested capacity (segments of 16 * 0.5 and 16 * 0.6
        # units of water)
        # Sp1: first segment only at the price 8, both at 10
        # Sp2: both segments at the price 10, first segment only at 8
        @test objective_value(m) ≈ 16 * (6.8 + 8.7) - 10 * 16
    end
end

# Test that a `HydroUnit` can be read from and written to input files
@testset "Input processing" begin
    @testset "Reading - $(nameof(hunit_type))" for hunit_type ∈ hunit_types
        case, modeltype = hunit_case(; hunit_type)
        𝒯 = get_time_struct(case)
        case_data = EMInp.CaseData(𝒯, get_products(case), modeltype)
        pq_ref = hunit_pq(hunit_type)
        cap, pq_power, pq_discharge = if hunit_type == HydroGenerator
            (20, [0, 10, 20] / 20, [0, 10, 22] / 20)
        else
            (30, [0, 15, 30] / 30, [0, 12, 20] / 30)
        end

        # Test that the node is created from the input data without a warning
        # - EMInp.create_single_node(node_type::Type{<:EMRP.HydroUnit}, id, node_data::Dict, case_data::AbstractCaseData, storyline::AbstractStoryline, modeltype::EnergyModel)
        node_data = Dict(
            "type" => string(nameof(hunit_type)),
            "capacity" => cap,
            "pq_type" => "PqPoints",
            "pq_power_level" => pq_power,
            "pq_discharge_level" => pq_discharge,
            "OPEX_variable" => 1,
            "OPEX_fixed" => 0,
            "resource_electricity" => "Power",
            "resource_water" => "Water",
        )
        node_type = EMInp.NODE_MAP[node_data["type"]]
        args = (node_data, case_data, BaseStoryline(), modeltype)
        n = @test_logs EMInp.create_single_node(node_type, "hydro unit", args...)
        n_ref = get_nodes(case)[2]
        @test typeof(n) == typeof(n_ref)
        @test all(
            getproperty(n, f) == getproperty(n_ref, f)
        for f ∈ fieldnames(typeof(n)) if f ≠ :pq_curve)
        @test typeof(EMRP.pq_curve(n)) == typeof(pq_ref)
        @test EMRP.power_level(EMRP.pq_curve(n)) == EMRP.power_level(pq_ref)
        @test EMRP.discharge_level(EMRP.pq_curve(n)) == EMRP.discharge_level(pq_ref)
    end

    @testset "Writing - $(nameof(hunit_type))" for hunit_type ∈ hunit_types
        # Test that the node is written to input files and read again
        # - EMInp.input_map(node::EMRP.HydroUnit)
        case, modeltype = hunit_case(; hunit_type)
        𝒯 = get_time_struct(case)
        pq_ref = hunit_pq(hunit_type)
        dir = mktempdir()
        create_input_files(case, modeltype, dir; casename = "case_hunit")
        case_inp, _ = setup_case(dir, OperationalModel, 𝒯, BaseCase("case_hunit"))
        n = only(filter(n -> n.id == "hydro unit", get_nodes(case_inp)))
        n_ref = get_nodes(case)[2]
        @test typeof(n) == typeof(n_ref)
        @test capacity(n) == capacity(n_ref)
        @test typeof(EMRP.pq_curve(n)) == typeof(pq_ref)
        @test EMRP.power_level(EMRP.pq_curve(n)) == EMRP.power_level(pq_ref)
        @test EMRP.discharge_level(EMRP.pq_curve(n)) == EMRP.discharge_level(pq_ref)
        @test opex_var(n) == opex_var(n_ref)
        @test opex_fixed(n) == opex_fixed(n_ref)
        @test EMRP.electricity_resource(n) == power
        @test EMRP.water_resource(n) == water
        @test isempty(EMB.node_data(n))
    end
end

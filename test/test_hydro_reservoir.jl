# Declare all resources of the case
water = ResourceCarrier("Water", 0.0)
power = ResourceCarrier("Power", 0.0)
co2 = ResourceEmit("CO₂", 1.0)

"""
    rsv_case(; kwargs...)

Create the `Case` and `modeltype` for the `HydroReservoir` tests.

A reservoir with a cyclic level in each strategic period is fed by an inflow and drained
by an `ocean` sink with a firm demand of 15. The sink has a surplus price (strategic period
1) or a deficit price (strategic period 2) that differs between the operational periods, so
that the water is released, or the demand is not met, in the cheapest period that the
capacity of the reservoir allows. In strategic period 1, the inflow exceeds the demand by 5
(volume), in strategic period 2, it lacks 5.
"""
function rsv_case(;
    𝒯 = TwoLevel([1, 2], SimpleTimes([1, 1, 2, 4]); op_per_strat = 8),
    vol = StorCap(StrategicProfile([16, 12])),
    inflow = StrategicProfile([
        OperationalProfile([5, 10, 15, 20]),
        OperationalProfile([10, 5, 20, 15]),
    ]),
    rsv_data = ExtensionData[],
    modeltype = OperationalModel(
        Dict(co2 => FixedProfile(100)),
        Dict(co2 => FixedProfile(0)),
        co2,
    ),
)
    𝒫 = [water, co2]
    surplus = StrategicProfile([
        OperationalProfile([1, 3, 2, 5]),
        OperationalProfile([50, 50, 50, 50]),
    ])
    deficit = StrategicProfile([
        OperationalProfile([40, 40, 40, 40]),
        OperationalProfile([6, 4, 2, 1]),
    ])
    𝒩 = [
        HydroReservoir{CyclicStrategic}("reservoir", vol, inflow, water, rsv_data),
        RefSink(
            "ocean",
            FixedProfile(15),
            Dict(:surplus => surplus, :deficit => deficit),
            Dict(water => 1),
        ),
    ]
    ℒ = [Direct("reservoir-ocean", 𝒩[1], 𝒩[2])]
    return Case(𝒯, 𝒫, [𝒩, ℒ]), modeltype
end

function rsv_model(; kwargs...)
    case, modeltype = rsv_case(; kwargs...)
    m = create_model(case, modeltype)
    return m, case, modeltype
end

"""
    rsv_pen_value(m, var::Symbol, n::HydroReservoir, t)

Return the value of the penalty variable `var` of the reservoir `n` in the operational
period `t`, or 0 if the variable does not exist in `t`.
"""
function rsv_pen_value(m, var::Symbol, n::HydroReservoir, t)
    p = storage_resource(n)
    return haskey(m[var], (n, t, p)) ? value(m[var][n, t, p]) : 0.0
end

"""
    rsv_has_pen(m, var::Symbol, n::HydroReservoir, t)

Return whether the penalty variable `var` of the reservoir `n` exists in the operational
period `t`.
"""
rsv_has_pen(m, var::Symbol, n::HydroReservoir, t) =
    haskey(m[var], (n, t, storage_resource(n)))

"""
    rsv_hard_min_soft_max_data()

Return the `ScheduleConstraint`s of the cases with a hard `MinSchedule` and a soft
`MaxSchedule`. Inactive periods have values that would bind if they were active.
"""
function rsv_hard_min_soft_max_data()
    min_data = ScheduleConstraint{MinSchedule}(
        nothing,
        StrategicProfile([
            OperationalProfile([0.9, 0.9, 0.9, 0.9]),
            OperationalProfile([0.9, 0.9, 0.875, 0.9]),
        ]),
        StrategicProfile([
            OperationalProfile([false, false, false, false]),
            OperationalProfile([false, false, true, false]),
        ]),
        FixedProfile(Inf),
    )
    max_data = ScheduleConstraint{MaxSchedule}(
        nothing,
        StrategicProfile([
            OperationalProfile([0.2, 0.0, 0.0, 0.75]),
            OperationalProfile([0.1, 0.1, 0.1, 0.1]),
        ]),
        StrategicProfile([
            OperationalProfile([true, false, false, true]),
            OperationalProfile([false, false, false, false]),
        ]),
        StrategicProfile([
            OperationalProfile([1.5, 5.0, 5.0, 2.0]),
            OperationalProfile([5.0, 5.0, 5.0, 5.0]),
        ]),
    )
    return [min_data, max_data]
end

"""
    rsv_soft_equal_data()

Return the `ScheduleConstraint` of the cases with a soft `EqualSchedule`. Inactive periods
have values that would bind if they were active.
"""
function rsv_soft_equal_data()
    return [
        ScheduleConstraint{EqualSchedule}(
            nothing,
            StrategicProfile([
                OperationalProfile([0.9, 0.1875, 0.9, 0.75]),
                OperationalProfile([0.5, 0.9, 0.75, 0.9]),
            ]),
            StrategicProfile([
                OperationalProfile([false, true, false, true]),
                OperationalProfile([true, false, true, false]),
            ]),
            StrategicProfile([
                OperationalProfile([5.0, 0.5, 5.0, 2.0]),
                OperationalProfile([5.0, 5.0, 1.5, 5.0]),
            ]),
        ),
    ]
end

# Test that the fields of a `HydroReservoir` are correctly checked
# - EMB.check_node(n::HydroReservoir, 𝒯::TimeStructure, modeltype::EnergyModel, check_timeprofiles::Bool)
@testset "Check functions" begin
    # Set the global to true to suppress the error message
    EMB.TEST_ENV = true

    # Test that a negative volume capacity is caught, also in a later strategic period
    @test_throws AssertionError rsv_model(; vol = StorCap(StrategicProfile([16, -12])))

    # Test that the check of the fixed OPEX of the volume is called
    vol = StorCapOpexFixed(FixedProfile(16), FixedProfile(-5))
    @test_throws AssertionError rsv_model(; vol)

    # Test that a negative inflow is caught, also in a later strategic period
    inflow = StrategicProfile([
        OperationalProfile([5, 10, 15, 20]),
        OperationalProfile([10, 5, -1, 15]),
    ])
    @test_throws AssertionError rsv_model(; inflow)

    # Set the global to false to allow for error messages again
    EMB.TEST_ENV = false
end

# Test that the utility functions of a `HydroReservoir` return the correct values
@testset "Utility functions" begin
    # Schedule data of all three types with varying values, flags, penalties, and resources
    val = OperationalProfile([0.2, 0.4, 0.6, 0.8])
    flag = OperationalProfile([true, false, true, true])
    pen = OperationalProfile([3.0, 5.0, Inf, 7.0])
    sched_min = ScheduleConstraint{MinSchedule}(water, val, flag, pen)
    sched_max = ScheduleConstraint{MaxSchedule}(nothing, val, flag, pen)
    sched_eq = ScheduleConstraint{EqualSchedule}(water, val, flag, pen)
    scheds = [sched_min, sched_max, sched_eq]
    data = ExtensionData[EmptyData(), sched_min, sched_max, sched_eq]
    case, _ = rsv_case(; rsv_data = data)
    𝒯 = get_time_struct(case)
    n = get_nodes(case)[1]

    @testset "Identification functions" begin
        # Functions of EnergyModelsBase
        @test has_input(n)
        @test has_output(n)
        @test !has_capacity(n)
        @test has_opex(n)
        @test !has_emissions(n)
        @test !has_charge(n)
        @test !EMB.has_charge_cap(n)
        @test !EMB.has_charge_OPEX_fixed(n)
        @test !EMB.has_charge_OPEX_var(n)
        @test !has_discharge(n)
        @test !EMB.has_discharge_cap(n)
        @test !EMB.has_discharge_OPEX_fixed(n)
        @test !EMB.has_discharge_OPEX_var(n)
        @test !EMB.has_level_OPEX_fixed(n)
        @test !EMB.has_level_OPEX_var(n)
    end

    @testset "Extraction functions" begin
        # Functions of EnergyModelsBase
        @test storage_resource(n) == water
        @test node_data(n) == data

        # New methods of the package for functions of EnergyModelsBase
        exp_vol = StrategicProfile([16, 12])
        @test all(capacity(level(n))[t] == exp_vol[t] for t ∈ 𝒯)
        @test all(capacity(level(n), t) == exp_vol[t] for t ∈ 𝒯)
        @test inputs(n) == [water]
        @test outputs(n) == [water]
        @test inputs(n, water) == 1
        @test outputs(n, water) == 1
        @test inputs(n, power) == 1
        @test outputs(n, power) == 1

        # New functions of the package
        exp_inflow = StrategicProfile([
            OperationalProfile([5, 10, 15, 20]),
            OperationalProfile([10, 5, 20, 15]),
        ])
        @test all(EMRP.vol_inflow(n)[t] == exp_inflow[t] for t ∈ 𝒯)
        @test all(EMRP.vol_inflow(n, t) == exp_inflow[t] for t ∈ 𝒯)
        @test EMRP.constraint_data(n) == scheds
        @test isa(EMRP.constraint_data(n), Vector{ScheduleConstraint})
        @test isempty(EMRP.constraint_data(get_nodes(rsv_case()[1])[1]))
    end
end

# Test that all constructors of a `HydroReservoir` result in the same node
@testset "Constructor methods" begin
    args = (
        "reservoir",
        StorCap(FixedProfile(16)),
        OperationalProfile([5, 10, 15, 20]),
        water,
    )
    fnames = fieldnames(HydroReservoir)
    @testset "$(nameof(stor_behav))" for stor_behav ∈ [CyclicStrategic, CyclicRepresentative]
        n_ref = HydroReservoir{stor_behav}(args..., ExtensionData[])
        n_def = HydroReservoir{stor_behav}(args...)
        @test all(getproperty(n_def, field) == getproperty(n_ref, field) for field ∈ fnames)
    end
end

# Test that the constraints of a `HydroReservoir` are correctly implemented
@testset "Constraint implementation" begin
    function rsv_standard_test(m, case)
        n = get_nodes(case)[1]
        𝒯 = get_time_struct(case)
        𝒯ᴵⁿᵛ = strategic_periods(𝒯)
        𝒞 = EMRP.constraint_data(n)

        # Reassign the values of the variables
        var_level = value.(m[:stor_level][n, :])
        var_level_inst = value.(m[:stor_level_inst][n, :])

        # Test that the change of the level includes the inflow
        # - EMB.constraints_level_aux(m, n::HydroReservoir, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel)
        @test all(
            isapprox(
                value(m[:stor_level_Δ_op][n, t]),
                EMRP.vol_inflow(n, t) + value(m[:stor_charge_use][n, t]) -
                value(m[:stor_discharge_use][n, t]);
                atol = TEST_ATOL,
            )
        for t ∈ 𝒯)

        # Test that the penalty variables exist only where a schedule needs them
        # - EMB.variables_node(m, 𝒩::Vector{<:HydroReservoir}, 𝒯::TimeStructure, modeltype::EnergyModel)
        @test all(
            rsv_has_pen(m, :rsv_penalty_up, n, t) ==
                any(EMRP.has_penalty_up(c, t) for c ∈ 𝒞)
        for t ∈ 𝒯)
        @test all(
            rsv_has_pen(m, :rsv_penalty_down, n, t) ==
                any(EMRP.has_penalty_down(c, t) for c ∈ 𝒞)
        for t ∈ 𝒯)

        # Test that a `MinSchedule` is fulfilled in its active periods, with the penalty
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MinSchedule})
        scheds_min = filter(c -> isa(c, ScheduleConstraint{MinSchedule}), 𝒞)
        @test all(
            var_level[t] + rsv_pen_value(m, :rsv_penalty_up, n, t) ⪆
                var_level_inst[t] * EMRP.value(c, t)
        for c ∈ scheds_min, t ∈ 𝒯 if EMRP.is_active(c, t))

        # Test that a `MaxSchedule` is fulfilled in its active periods, with the penalty
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MaxSchedule})
        scheds_max = filter(c -> isa(c, ScheduleConstraint{MaxSchedule}), 𝒞)
        @test all(
            var_level[t] - rsv_pen_value(m, :rsv_penalty_down, n, t) ⪅
                var_level_inst[t] * EMRP.value(c, t)
        for c ∈ scheds_max, t ∈ 𝒯 if EMRP.is_active(c, t))

        # Test that an `EqualSchedule` is fulfilled in its active periods, including the
        # penalties
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{EqualSchedule})
        scheds_eq = filter(c -> isa(c, ScheduleConstraint{EqualSchedule}), 𝒞)
        @test all(
            isapprox(
                var_level[t] + rsv_pen_value(m, :rsv_penalty_up, n, t) -
                rsv_pen_value(m, :rsv_penalty_down, n, t),
                var_level_inst[t] * EMRP.value(c, t);
                atol = TEST_ATOL,
            )
        for c ∈ scheds_eq, t ∈ 𝒯 if EMRP.is_active(c, t))

        # Test that the variable OPEX are the OPEX of the level and of the penalties
        # - EMB.constraints_opex_var(m, n::HydroReservoir, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        opex_level(t) = isa(level(n), EMB.UnionOpexVar) ? EMB.opex_var(level(n), t) : 0.0
        @test all(
            isapprox(value(m[:opex_var][n, t_inv]), sum(
                scale_op_sp(t_inv, t) * (
                    opex_level(t) * var_level[t] +
                    sum(
                        EMRP.penalty(c, t) * rsv_pen_value(m, :rsv_penalty_up, n, t)
                    for c ∈ 𝒞 if EMRP.has_penalty_up(c, t); init = 0.0) +
                    sum(
                        EMRP.penalty(c, t) * rsv_pen_value(m, :rsv_penalty_down, n, t)
                    for c ∈ 𝒞 if EMRP.has_penalty_down(c, t); init = 0.0)
                )
            for t ∈ t_inv); atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)
    end

    # Create, optimize, and test the model through the standard tests
    rsv_optimize =
        (; kwargs...) -> element_optimize(rsv_model, rsv_standard_test; kwargs...)

    @testset "Base case" begin
        m, case, modeltype = rsv_optimize()
        n, sink = get_nodes(case)
        𝒯 = get_time_struct(case)

        # Test the surplus and the deficit of the sink
        # Sp1: surplus of 5 spilled in the cheapest period 1 up to the capacity of 16, rest
        #      in period 4 (price 5) as the level cannot exceed 16
        # Sp2: deficit of 5 taken in the cheapest period 4 up to the capacity of 12, rest
        #      in period 2 (price 4) as the level cannot fall below 0
        # - EMB.constraints_level_aux(m, n::HydroReservoir, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel)
        exp_surplus = StrategicProfile([
            OperationalProfile([1, 0, 0, 1]),
            OperationalProfile([0, 0, 0, 0]),
        ])
        exp_deficit = StrategicProfile([
            OperationalProfile([0, 0, 0, 0]),
            OperationalProfile([0, 3, 0, 0.5]),
        ])
        @test all(
            isapprox(value(m[:sink_surplus][sink, t]), exp_surplus[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)
        @test all(
            isapprox(value(m[:sink_deficit][sink, t]), exp_deficit[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the change of the level and the level
        # Sp1: Δ is inflow minus discharge, the discharge is 15 plus the surplus
        # Sp2: Δ is inflow minus discharge, the discharge is 15 minus the deficit
        # - EMB.constraints_level_aux(m, n::HydroReservoir, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel)
        exp_Δ = StrategicProfile([
            OperationalProfile([-11, -5, 0, 4]),
            OperationalProfile([-5, -7, 5, 0.5]),
        ])
        exp_level = StrategicProfile([
            OperationalProfile([5, 0, 0, 16]),
            OperationalProfile([7, 0, 10, 12]),
        ])
        @test all(
            isapprox(value(m[:stor_level_Δ_op][n, t]), exp_Δ[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)
        @test all(
            isapprox(value(m[:stor_level][n, t]), exp_level[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)

        # Test the objective (no penalty), weighted by the duration of the strategic periods
        # Sp1: duration 1, surplus 1 * 1 + 4 * 5 = 21
        # Sp2: duration 2, deficit 3 * 4 + 2 * 1 = 14
        @test objective_value(m) ≈ -(21 + 2 * 14) atol = TEST_ATOL
    end

    @testset "Variable OPEX of the level" begin
        vol = StorCapOpexVar(StrategicProfile([16, 12]), FixedProfile(0.5))
        m, case, modeltype = rsv_optimize(; vol)
        n = get_nodes(case)[1]
        𝒯ᴵⁿᵛ = strategic_periods(get_time_struct(case))

        # Test that the level is charged with the variable OPEX of 0.5 (levels of the base
        # case are kept, as a lower level costs more in the sink)
        # Sp1: 0.5 * (5 * 1 + 0 * 1 + 0 * 2 + 16 * 4) = 34.5
        # Sp2: 0.5 * (7 * 1 + 0 * 1 + 10 * 2 + 12 * 4) = 37.5
        # - EMB.constraints_opex_var(m, n::HydroReservoir, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        exp_opex = StrategicProfile([34.5, 37.5])
        @test all(
            isapprox(value(m[:opex_var][n, t_inv]), exp_opex[t_inv]; atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)
    end

    @testset "Soft MinSchedule and hard MaxSchedule" begin
        rsv_data = [
            ScheduleConstraint{MinSchedule}(
                nothing,
                StrategicProfile([
                    OperationalProfile([0.9, 0.125, 0.9, 0.9]),
                    OperationalProfile([0.9, 0.9, 1.0, 0.9]),
                ]),
                StrategicProfile([
                    OperationalProfile([false, true, false, false]),
                    OperationalProfile([false, false, true, false]),
                ]),
                StrategicProfile([
                    OperationalProfile([5.0, 3.0, 5.0, 5.0]),
                    OperationalProfile([5.0, 5.0, 0.25, 5.0]),
                ]),
            ),
            ScheduleConstraint{MaxSchedule}(
                nothing,
                StrategicProfile([
                    OperationalProfile([0.1, 0.1, 0.1, 0.1]),
                    OperationalProfile([0.5, 0.9, 0.9, 0.9]),
                ]),
                StrategicProfile([
                    OperationalProfile([false, false, false, false]),
                    OperationalProfile([true, false, false, false]),
                ]),
                FixedProfile(Inf),
            ),
        ]
        m, case, modeltype = rsv_optimize(; rsv_data)
        n = get_nodes(case)[1]
        𝒯 = get_time_struct(case)

        # Test the level and the penalty
        # Sp1: minimum of 2 in period 2 is above the maximum level of 1 (L0 = 16, L2 = 1 -
        #      u1 - u2); raising L2 (surplus moved from period 1, price 1, to 3, price 2)
        #      costs 1 per unit against a penalty of 3: L2 = 1, up = 1
        # Sp2: hard maximum of 6 in period 1 lowers L0 to 11 (deficit of 4 in period 2, 1
        #      in period 4); minimum of 12 in period 3 is above 11, raising L3 costs 1 per
        #      unit against a penalty of 0.25 * 2: L3 = 10, up = 2
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MinSchedule})
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MaxSchedule})
        exp_level = StrategicProfile([
            OperationalProfile([6, 1, 0, 16]),
            OperationalProfile([6, 0, 10, 11]),
        ])
        exp_up = StrategicProfile([
            OperationalProfile([0, 1, 0, 0]),
            OperationalProfile([0, 0, 2, 0]),
        ])
        @test all(
            isapprox(value(m[:stor_level][n, t]), exp_level[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)
        @test all(
            isapprox(rsv_pen_value(m, :rsv_penalty_up, n, t), exp_up[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)
    end

    @testset "Hard MinSchedule and soft MaxSchedule" begin
        rsv_data = rsv_hard_min_soft_max_data()
        m, case, modeltype = rsv_optimize(; rsv_data)
        n = get_nodes(case)[1]
        𝒯 = get_time_struct(case)

        # Test the level and the penalty
        # Sp1: level in period 1 is at least 5 (maximum 3.2: down = 1.8, no alternative);
        #      lowering L4 = L0 from 16 to 15 (surplus moved from period 1, price 1, to 4,
        #      price 5) costs 4 per unit against a penalty of 2 * 4: L4 = 15, maximum 12:
        #      down = 3
        # Sp2: hard minimum of 10.5 in period 3 raises L3 by 0.5 (deficit moved from
        #      period 4, price 1, to 3, price 2), no penalty
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MinSchedule})
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{MaxSchedule})
        exp_level = StrategicProfile([
            OperationalProfile([5, 0, 0, 15]),
            OperationalProfile([7, 0, 10.5, 12]),
        ])
        exp_down = StrategicProfile([
            OperationalProfile([1.8, 0, 0, 3]),
            OperationalProfile([0, 0, 0, 0]),
        ])
        @test all(
            isapprox(value(m[:stor_level][n, t]), exp_level[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)
        @test all(
            isapprox(
                rsv_pen_value(m, :rsv_penalty_down, n, t),
                exp_down[t];
                atol = TEST_ATOL,
            )
        for t ∈ 𝒯)
    end

    @testset "Hard EqualSchedule" begin
        rsv_data = [
            ScheduleConstraint{EqualSchedule}(
                nothing,
                StrategicProfile([
                    OperationalProfile([0.375, 0.0625, 0.0, 1.0]),
                    OperationalProfile([0.9, 0.0, 1.0, 0.9]),
                ]),
                StrategicProfile([
                    OperationalProfile([true, true, true, true]),
                    OperationalProfile([false, true, true, false]),
                ]),
                FixedProfile(Inf),
            ),
        ]
        m, case, modeltype = rsv_optimize(; rsv_data)
        n = get_nodes(case)[1]
        𝒯 = get_time_struct(case)

        # Test the level, fixed in the active periods
        # Sp1: all periods fixed to 6, 1, 0, 16 (base case 5, 0, 0, 16), the surplus moves
        #      from period 1 to 3 (price 2), period 4 spills 4
        # Sp2: periods 2 and 3 fixed to 0 and 12, L0 = 12 and L1 = 7 as in the base case,
        #      the level of period 3 needs a deficit of 2 in period 3 and none in period 4
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{EqualSchedule})
        exp_level = StrategicProfile([
            OperationalProfile([6, 1, 0, 16]),
            OperationalProfile([7, 0, 12, 12]),
        ])
        @test all(
            isapprox(value(m[:stor_level][n, t]), exp_level[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)
    end

    @testset "Soft EqualSchedule" begin
        rsv_data = rsv_soft_equal_data()
        m, case, modeltype = rsv_optimize(; rsv_data)
        n = get_nodes(case)[1]
        𝒯 = get_time_struct(case)

        # Test the level and the penalties
        # Sp1: target 3 in period 2 is above the maximum of 1, raising costs 1 per unit
        #      against a penalty of 0.5: L2 = 0, up = 3; target 12 in period 4 is below the
        #      minimum of 15, lowering costs 4 per unit against 2 * 4: L4 = 15, down = 3
        # Sp2: target 6 in period 1 is reached, as lowering L1 from 7 costs 3 per unit
        #      against a penalty of 5: up = down = 0, L0 = 11; target 9 in period 3 is below
        #      the minimum of 10: L3 = 10, down = 1
        # - EMB.constraints_ext_data(m, n::HydroNode, 𝒯::TimeStructure, 𝒫, modeltype::EnergyModel, data::ScheduleConstraint{EqualSchedule})
        exp_level = StrategicProfile([
            OperationalProfile([5, 0, 0, 15]),
            OperationalProfile([6, 0, 10, 11]),
        ])
        exp_up = StrategicProfile([
            OperationalProfile([0, 3, 0, 0]),
            OperationalProfile([0, 0, 0, 0]),
        ])
        exp_down = StrategicProfile([
            OperationalProfile([0, 0, 0, 3]),
            OperationalProfile([0, 0, 1, 0]),
        ])
        @test all(
            isapprox(value(m[:stor_level][n, t]), exp_level[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)
        @test all(
            isapprox(rsv_pen_value(m, :rsv_penalty_up, n, t), exp_up[t]; atol = TEST_ATOL)
        for t ∈ 𝒯)
        @test all(
            isapprox(
                rsv_pen_value(m, :rsv_penalty_down, n, t),
                exp_down[t];
                atol = TEST_ATOL,
            )
        for t ∈ 𝒯)

        # Test that the up penalty variables are extracted for all operational periods
        # - EMRP.get_var_pen_up(m, n::HydroReservoir, 𝒯::TimeStructure, data::ScheduleConstraint)
        𝒞 = EMRP.constraint_data(n)
        @test EMRP.get_var_pen_up(m, n, 𝒯, 𝒞[1]) == m[:rsv_penalty_up][n, :, water]

        # Test that the down penalty variables are extracted for all operational periods
        # - EMRP.get_var_pen_down(m, n::HydroReservoir, 𝒯::TimeStructure, data::ScheduleConstraint)
        @test EMRP.get_var_pen_down(m, n, 𝒯, 𝒞[1]) ==
              m[:rsv_penalty_down][n, :, water]
    end

    @testset "Soft schedules with additional ExtensionData" begin
        # Schedules of the hard MinSchedule and soft MaxSchedule case, with `EmptyData`
        rsv_data = vcat(ExtensionData[EmptyData()], rsv_hard_min_soft_max_data())
        m, case, modeltype = rsv_optimize(; rsv_data)
        n = get_nodes(case)[1]
        𝒯ᴵⁿᵛ = strategic_periods(get_time_struct(case))

        # Test that the penalties are still in the variable OPEX
        # Sp1: penalty 1.5 * 1.8 * 1 + 2 * 3 * 4 = 26.7
        # Sp2: no penalty
        # - EMB.constraints_opex_var(m, n::HydroReservoir, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
        exp_opex = StrategicProfile([26.7, 0])
        @test all(
            isapprox(value(m[:opex_var][n, t_inv]), exp_opex[t_inv]; atol = TEST_ATOL)
        for t_inv ∈ 𝒯ᴵⁿᵛ)
    end
end

# Test that a `HydroReservoir` can be read from and written to input files
@testset "Input processing" begin
    @testset "Reading" begin
        case, modeltype = rsv_case(; inflow = StrategicProfile([5, 10]))
        𝒯 = get_time_struct(case)
        case_data = EMInp.CaseData(𝒯, get_products(case), modeltype)

        # Test that the node is created from the input data
        # - EMInp.create_single_node(node_type::Type{HydroReservoir}, id, node_data::Dict, case_data::AbstractCaseData, storyline::AbstractStoryline, modeltype::EnergyModel)
        node_data = Dict(
            "type" => "HydroReservoir",
            "storage_behavior" => "CyclicStrategic",
            "level_parameters_type" => "StorCap",
            "level_capacity" => [16, 12],
            "level_inflow" => [5, 10],
            "resource_stored" => "Water",
        )
        node_type = EMInp.NODE_MAP[node_data["type"]]
        args = (node_data, case_data, BaseStoryline(), modeltype)
        n = EMInp.create_single_node(node_type, "reservoir", args...)
        n_ref = get_nodes(case)[1]
        @test typeof(n) == typeof(n_ref)
        @test n.id == n_ref.id
        @test typeof(level(n)) == typeof(level(n_ref))
        @test all(capacity(level(n), t) == capacity(level(n_ref), t) for t ∈ 𝒯)
        @test all(EMRP.vol_inflow(n, t) == EMRP.vol_inflow(n_ref, t) for t ∈ 𝒯)
        @test n.stor_res == n_ref.stor_res
        @test n.data == n_ref.data
    end

    @testset "Writing" begin
        # Test that the node is written to input files and read again
        # - EMInp.input_map(node::HydroReservoir)
        case, modeltype = rsv_case()
        𝒯 = get_time_struct(case)
        dir = mktempdir()
        create_input_files(case, modeltype, dir; casename = "case_rsv")
        case_inp, _ = setup_case(dir, OperationalModel, 𝒯, BaseCase("case_rsv"))
        n = only(filter(n -> n.id == "reservoir", get_nodes(case_inp)))
        n_ref = get_nodes(case)[1]
        @test typeof(n) == typeof(n_ref)
        @test typeof(level(n)) == typeof(level(n_ref))
        @test all(capacity(level(n), t) == capacity(level(n_ref), t) for t ∈ 𝒯)
        @test all(EMRP.vol_inflow(n, t) == EMRP.vol_inflow(n_ref, t) for t ∈ 𝒯)
        @test storage_resource(n) == water
        @test isempty(EMB.node_data(n))
    end
end

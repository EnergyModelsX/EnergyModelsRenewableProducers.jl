# Declare all resources of the case
water = ResourceCarrier("Water", 0.0)
power = ResourceCarrier("Power", 0.0)
co2 = ResourceEmit("CO₂", 1.0)

"""
    sched_case(; kwargs...)

Create the `Case` and `modeltype` for the `ScheduleConstraint` tests. A node of the type
`node_type` with the data `data` is supplied with water by a `RefSource` and delivers it to
a `RefSink`. A `HydroGenerator` delivers its electricity to a second `RefSink`, a
`RefSource` as node supplies the sink on its own.
"""
function sched_case(;
    node_type = HydroGate,
    data = ExtensionData[],
    𝒯 = TwoLevel(2, 1, SimpleTimes(2, 1); op_per_strat = 2),
    modeltype = OperationalModel(
        Dict(co2 => FixedProfile(100)),
        Dict(co2 => FixedProfile(0)),
        co2,
    ),
)
    𝒫 = [water, power, co2]

    # Create the nodes and connect them
    source = RefSource(
        "water source",
        FixedProfile(10),
        FixedProfile(1),
        FixedProfile(0),
        Dict(water => 1),
    )
    sink = RefSink(
        "water sink",
        FixedProfile(5),
        Dict(:surplus => FixedProfile(0), :deficit => FixedProfile(100)),
        Dict(water => 1),
    )
    if node_type == HydroGate
        node = HydroGate(
            "node",
            FixedProfile(10),
            FixedProfile(0),
            FixedProfile(0),
            water,
            data,
        )
        𝒩 = [source, node, sink]
        ℒ = [
            Direct("source-node", 𝒩[1], 𝒩[2]),
            Direct("node-sink", 𝒩[2], 𝒩[3]),
        ]
    elseif node_type == HydroGenerator
        node = HydroGenerator(
            "node",
            FixedProfile(10),
            PqPoints(1.0),
            FixedProfile(0),
            FixedProfile(0),
            power,
            water,
            data,
        )
        sink_power = RefSink(
            "power sink",
            FixedProfile(0),
            Dict(:surplus => FixedProfile(0), :deficit => FixedProfile(100)),
            Dict(power => 1),
        )
        𝒩 = [source, node, sink, sink_power]
        ℒ = [
            Direct("source-node", 𝒩[1], 𝒩[2]),
            Direct("node-sink", 𝒩[2], 𝒩[3]),
            Direct("node-sink power", 𝒩[2], 𝒩[4]),
        ]
    else
        node = RefSource(
            "node",
            FixedProfile(10),
            FixedProfile(1),
            FixedProfile(0),
            Dict(water => 1),
            data,
        )
        𝒩 = [node, sink]
        ℒ = [Direct("node-sink", 𝒩[1], 𝒩[2])]
    end
    return Case(𝒯, 𝒫, [𝒩, ℒ]), modeltype
end

function sched_model(; kwargs...)
    case, modeltype = sched_case(; kwargs...)
    m = create_model(case, modeltype)
    return m, case, modeltype
end

# Test that the fields of a `ScheduleConstraint` are correctly checked
# - EMB.check_node_data(n::EMB.Node, data::ScheduleConstraint, 𝒯::TimeStructure, modeltype::EnergyModel, check_timeprofiles::Bool)
@testset "Check functions" begin
    # Set the global to true to suppress the error message
    EMB.TEST_ENV = true

    # Test that a node that is not a `HydroNode` is rejected
    data = [
        ScheduleConstraint{MinSchedule}(
            nothing,
            FixedProfile(0.5),
            FixedProfile(true),
            FixedProfile(Inf),
        ),
    ]
    @test_throws AssertionError sched_model(; node_type = RefSource, data)

    # Test that the resource of a `HydroUnit` must be its water or electricity resource
    data = [
        ScheduleConstraint{MinSchedule}(
            co2,
            FixedProfile(0.5),
            FixedProfile(true),
            FixedProfile(Inf),
        ),
    ]
    @test_throws AssertionError sched_model(; node_type = HydroGenerator, data)

    # Test that the value is in [0, 1], also in a later strategic period
    for val ∈ [StrategicProfile([0.5, -0.1]), StrategicProfile([0.5, 1.1])]
        data = [
            ScheduleConstraint{MinSchedule}(
                nothing,
                val,
                FixedProfile(true),
                FixedProfile(Inf),
            ),
        ]
        @test_throws AssertionError sched_model(; data)
    end

    # Test that the penalty is non-negative, also in a later strategic period
    data = [
        ScheduleConstraint{MinSchedule}(
            nothing,
            FixedProfile(0.5),
            FixedProfile(true),
            StrategicProfile([2.0, -2.0]),
        ),
    ]
    @test_throws AssertionError sched_model(; data)

    # Set the global to false to allow for error messages again
    EMB.TEST_ENV = false
end

# Test that the utility functions of a `ScheduleConstraint` return the correct values
@testset "Utility functions" begin
    # Schedule data of all three types with varying values, flags, penalties, and resources
    𝒯 = TwoLevel(1, 1, SimpleTimes(4, 1))
    val = OperationalProfile([0.2, 0.4, 0.6, 0.8])
    flag = OperationalProfile([true, false, true, true])
    pen = OperationalProfile([3.0, 5.0, Inf, 7.0])
    sched_min = ScheduleConstraint{MinSchedule}(water, val, flag, pen)
    sched_max = ScheduleConstraint{MaxSchedule}(nothing, val, flag, pen)
    sched_eq = ScheduleConstraint{EqualSchedule}(water, val, flag, pen)
    scheds = [sched_min, sched_max, sched_eq]

    # Expected values per operational period
    exp_has_pen = OperationalProfile([true, false, false, true])

    @testset "Identification functions" begin
        # New functions of the package
        @test all(EMRP.is_constraint_data(c) for c ∈ scheds)
        @test !EMRP.is_constraint_data(EmptyData())
        @test EMRP.is_constraint_resource(sched_min, water)
        @test !EMRP.is_constraint_resource(sched_min, power)
        @test !EMRP.is_constraint_resource(sched_max, water)
        @test all(EMRP.is_active(c, t) == flag[t] for c ∈ scheds, t ∈ 𝒯)
        @test all(EMRP.has_penalty(c, t) == exp_has_pen[t] for c ∈ scheds, t ∈ 𝒯)
        exp_up = [true, false, true]
        @test all(EMRP.has_penalty_up(c) == exp_up[i] for (i, c) ∈ enumerate(scheds))
        @test all(
            EMRP.has_penalty_up(c, t) == (exp_up[i] && exp_has_pen[t])
        for (i, c) ∈ enumerate(scheds), t ∈ 𝒯)
        @test all(EMRP.has_penalty_up(sched_min, t, water) == exp_has_pen[t] for t ∈ 𝒯)
        @test all(!EMRP.has_penalty_up(sched_min, t, power) for t ∈ 𝒯)
        @test all(EMRP.has_penalty_up(sched_eq, t, water) == exp_has_pen[t] for t ∈ 𝒯)
        @test all(!EMRP.has_penalty_up(sched_max, t, water) for t ∈ 𝒯)
        exp_down = [false, true, true]
        @test all(EMRP.has_penalty_down(c) == exp_down[i] for (i, c) ∈ enumerate(scheds))
        @test all(
            EMRP.has_penalty_down(c, t) == (exp_down[i] && exp_has_pen[t])
        for (i, c) ∈ enumerate(scheds), t ∈ 𝒯)
        @test all(!EMRP.has_penalty_down(sched_min, t, water) for t ∈ 𝒯)
        @test all(!EMRP.has_penalty_down(sched_max, t, water) for t ∈ 𝒯)
        @test all(
            EMRP.has_penalty_down(sched_eq, t, water) == exp_has_pen[t]
        for t ∈ 𝒯)
        @test all(!EMRP.has_penalty_down(sched_eq, t, power) for t ∈ 𝒯)
    end

    @testset "Extraction functions" begin
        # New functions of the package
        @test EMRP.resource(sched_min) == water
        @test isnothing(EMRP.resource(sched_max))
        @test all(EMRP.value(c, t) == val[t] for c ∈ scheds, t ∈ 𝒯)
        @test all(EMRP.penalty(c, t) == pen[t] for c ∈ scheds, t ∈ 𝒯)
    end

    @testset "Reconstruction" begin
        # Test that a `ScheduleConstraint` of a given type is rebuilt when the `value` is
        # reset, as done by `EnergyModelsRecedingHorizon` for each horizon
        # - Accessors.ConstructionBase.constructorof(obj::Type{<:ScheduleConstraint})
        sched = ScheduleConstraint{MinSchedule}(water, FixedProfile(0.5), flag, pen)
        EMRH.Accessors.@reset sched.value = val
        @test isa(sched, ScheduleConstraint{MinSchedule})
        @test all(EMRP.value(sched, t) == val[t] for t ∈ 𝒯)
        @test EMRP.resource(sched) == water
        @test all(EMRP.penalty(sched, t) == pen[t] for t ∈ 𝒯)

        # Test that `VariableRef`s are only accepted in the field `value`, as created by
        # `ParametricOptInterface` in `EnergyModelsRecedingHorizon`
        m = Model()
        @variable(m, x[1:4])
        par = OperationalProfile(x)
        sched = ScheduleConstraint{MaxSchedule}(water, FixedProfile(0.5), flag, pen)
        EMRH.Accessors.@reset sched.value = par
        @test isa(sched, ScheduleConstraint{MaxSchedule})
        @test_throws ArgumentError EMRH.Accessors.@reset sched.flag = par
        @test_throws ArgumentError EMRH.Accessors.@reset sched.penalty = par

        # Test that `OperationalProfile`s in the fields `flag` and `penalty` are accepted
        # without `ParametricOptInterface`
        flag_new = OperationalProfile([false, true, true, false])
        pen_new = OperationalProfile([1.0, 2.0, 3.0, 4.0])
        EMRH.Accessors.@reset sched.flag = flag_new
        EMRH.Accessors.@reset sched.penalty = pen_new
        @test isa(sched, ScheduleConstraint{MaxSchedule})
        @test all(EMRP.is_active(sched, t) == flag_new[t] for t ∈ 𝒯)
        @test all(EMRP.penalty(sched, t) == pen_new[t] for t ∈ 𝒯)
    end
end

# Test that `ScheduleConstraint`s can be read from and written to input files
@testset "Input processing" begin
    # Schedule constraints of all three types of the node of the case, with and without
    # resource
    sched_min = ScheduleConstraint{MinSchedule}(
        water,
        FixedProfile(0.2),
        FixedProfile(true),
        FixedProfile(Inf),
    )
    sched_max = ScheduleConstraint{MaxSchedule}(
        nothing,
        StrategicProfile([0.8, 0.6]),
        FixedProfile(true),
        FixedProfile(50),
    )
    sched_eq = ScheduleConstraint{EqualSchedule}(
        nothing,
        FixedProfile(0.5),
        OperationalProfile([true, false]),
        FixedProfile(20),
    )
    data = ExtensionData[sched_min, sched_max, sched_eq]

    # Function for comparing two schedule constraints in all periods of `𝒯`
    same_sched(a, b, 𝒯) =
        typeof(a) == typeof(b) &&
        EMRP.resource(a) == EMRP.resource(b) &&
        all(EMRP.value(a, t) == EMRP.value(b, t) for t ∈ 𝒯) &&
        all(EMRP.is_active(a, t) == EMRP.is_active(b, t) for t ∈ 𝒯) &&
        all(EMRP.penalty(a, t) == EMRP.penalty(b, t) for t ∈ 𝒯)

    @testset "Reading" begin
        case, modeltype = sched_case(; data)
        𝒯 = get_time_struct(case)
        case_data = EMInp.CaseData(𝒯, get_products(case), modeltype)

        # Test that the schedule constraints are created from the input data of the node,
        # with the resource `nothing` if it is `nothing` (maximum) or missing (equal)
        # - EMInp.create_single_data(data_type::Type{ScheduleConstraint{T}}, element_type, element_data::Dict, case_data::AbstractCaseData, modeltype::EnergyModel) where {T<:EMRP.AbstractScheduleType}
        node_data = Dict(
            "type" => "HydroGate",
            "capacity" => 10,
            "OPEX_variable" => 0,
            "OPEX_fixed" => 0,
            "resource_water" => "Water",
            "additional_data" => ["MinSchedule", "MaxSchedule", "EqualSchedule"],
            "schedule_minimum_resource" => "Water",
            "schedule_minimum_value" => 0.2,
            "schedule_minimum_flag" => true,
            "schedule_minimum_penalty" => Inf,
            "schedule_maximum_resource" => nothing,
            "schedule_maximum_value" => [0.8, 0.6],
            "schedule_maximum_flag" => true,
            "schedule_maximum_penalty" => 50,
            "schedule_equal_value" => 0.5,
            "schedule_equal_flag" =>
                Dict("type" => "operational", "values" => [true, false]),
            "schedule_equal_penalty" => 20,
        )
        node_type = EMInp.NODE_MAP[node_data["type"]]
        args = (node_data, case_data, BaseStoryline(), modeltype)
        n = EMInp.create_single_node(node_type, "node", args...)
        @test length(EMB.node_data(n)) == length(data)
        @test all(same_sched(a, b, 𝒯) for (a, b) ∈ zip(EMB.node_data(n), data))
    end

    @testset "Writing" begin
        # Test that the schedule constraints are written to input files and read again
        # - EMInp.input_map(data::ScheduleConstraint{T}) where {T<:EMRP.AbstractScheduleType}
        case, modeltype = sched_case(; data)
        𝒯 = get_time_struct(case)
        dir = mktempdir()
        create_input_files(case, modeltype, dir; casename = "case_sched")
        case_inp, _ = setup_case(dir, OperationalModel, 𝒯, BaseCase("case_sched"))
        n = only(filter(n -> n.id == "node", get_nodes(case_inp)))
        @test length(EMB.node_data(n)) == length(data)
        @test all(same_sched(a, b, 𝒯) for (a, b) ∈ zip(EMB.node_data(n), data))
    end
end

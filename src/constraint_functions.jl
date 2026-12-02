#! format: off

"""
    EMB.constraints_capacity(m, n::AbstractNonDisRES, 𝒯::TimeStructure, modeltype::EnergyModel)

Method for creating the constraint on the maximum capacity of an [`AbstractNonDisRES`](@ref).

The difference to the default method is the inclusion of `:curtailment` within the energy balance.
"""
function EMB.constraints_capacity(m, n::AbstractNonDisRES, 𝒯::TimeStructure, modeltype::EnergyModel)
    @constraint(m, [t ∈ 𝒯],
        m[:cap_use][n, t] ≤ m[:cap_inst][n, t]
    )

    # Non dispatchable renewable energy sources operate at their max
    # capacity with repsect to the current profile (e.g. wind) at every time.
    @constraint(
        m,
        [t ∈ 𝒯],
        m[:cap_use][n, t] + m[:curtailment][n, t] == profile(n, t) * m[:cap_inst][n, t]
    )

    constraints_capacity_installed(m, n, 𝒯, modeltype)
end

"""
    EMB.constraints_capacity(m, n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel)

Method for creating the constraints on the maximum capacity of a generic [`AbstractBattery`](@ref).

Its function flow is changed from the standard approach through calling the function
[`capacity_reduction`](@ref) to identify the reduced storage capacity, depending on the
chosen [`AbstractBatteryLife`](@ref) type.
"""
function EMB.constraints_capacity(m, n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
    # Identify the reduction in storage level capacity
    stor_level_red = capacity_reduction(m, n, 𝒯, modeltype)

    # Introduce the required constraints based on the installed capacity
    @constraint(m, [t ∈ 𝒯],
        m[:stor_level][n, t] ≤
            m[:stor_level_inst][n, t] - stor_level_red[t]
    )
    @constraint(m, [t ∈ 𝒯], m[:stor_charge_use][n, t] ≤ m[:stor_charge_inst][n, t])
    @constraint(m, [t ∈ 𝒯], m[:stor_discharge_use][n, t] ≤ m[:stor_discharge_inst][n, t])

    # Call of the function for determining the installed capacity
    constraints_capacity_installed(m, n, 𝒯, modeltype)
end

"""
    constraints_reserve(m, n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
    constraints_reserve(m, n::ReserveBattery, 𝒯::TimeStructure, modeltype::EnergyModel)

Function for creating the constraints on the capacity utilization to account for providing
reserve capacity to the system.

!!! tip "Default approach"
    No constraints are added.

!!! note "`ReserveBattery`"
    Several constraints are added to guarantee that the provided reserve can be delivered
    through the values of the variables `:stor_charge_use`, `:stor_discharge_use`, and
    `:stor_level`.
"""
constraints_reserve(m, n::AbstractBattery, 𝒯::TimeStructure, modeltype::EnergyModel) = nothing
function constraints_reserve(m, n::ReserveBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
    # Identify the reduction in storage level capacity
    stor_level_red = capacity_reduction(m, n, 𝒯, modeltype)

    # Add the reserve constraints
    @constraint(m, [t ∈ 𝒯],
        m[:stor_discharge_use][n, t] - m[:stor_charge_use][n, t] + m[:bat_res_up][n, t]
            ≤ m[:stor_discharge_inst][n, t]
    )
    @constraint(m, [t ∈ 𝒯],
        m[:stor_charge_use][n, t] - m[:stor_discharge_use][n, t] + m[:bat_res_down][n, t]
            ≤ m[:stor_charge_inst][n, t]
    )
    @constraint(m, [t ∈ 𝒯],
        m[:stor_level][n, t] + m[:bat_res_down][n, t]
            ≤ m[:stor_level_inst][n, t] - stor_level_red[t]
    )
    @constraint(m, [t ∈ 𝒯],
        m[:stor_level][n, t] - m[:bat_res_up][n, t]
            ≥ 0
    )
end

"""
    EMB.constraints_flow_in(m, n::HydroStor, 𝒯::TimeStructure, modeltype::EnergyModel)
    EMB.constraints_flow_in(m, n::PumpedHydroStor, 𝒯::TimeStructure, modeltype::EnergyModel)

Methods for creating the constraints on the inlet flow to a [`HydroStor`](@ref) or
[`PumpedHydroStor`](@ref).

When `n::HydroStor`, the variable `:flow_in` is fixed to 0 for all potential inputs and the
variable `:stor_charge_use` is fixed to 0.

When `n::PumpedHydroStor`, the variable `:flow_in` is multiplied with the `inputs` value to
calculate the variable `:stor_charge_use`.
"""
function EMB.constraints_flow_in(m, n::HydroStor, 𝒯::TimeStructure, modeltype::EnergyModel)
    # Declaration of the required subsets
    𝒫ⁱⁿ  = inputs(n)

    # Fix the inlet flow to a value of 0
    for t ∈ 𝒯
        fix(m[:stor_charge_use][n, t], 0; force=true)
        for p ∈ 𝒫ⁱⁿ
            fix(m[:flow_in][n, t, p], 0; force=true)
        end
    end
end
function EMB.constraints_flow_in(m, n::PumpedHydroStor, 𝒯::TimeStructure, modeltype::EnergyModel)
    # Declaration of the required subsets
    𝒫ⁱⁿ  = inputs(n)

    # Constraint for the individual input stream connections
    @constraint(m, [t ∈ 𝒯, p ∈ 𝒫ⁱⁿ],
        m[:flow_in][n, t, p] * inputs(n, p) == m[:stor_charge_use][n, t]
    )
end

"""
    EMB.constraints_flow_out(m, n::ReserveBattery, 𝒯::TimeStructure, modeltype::EnergyModel)

Function for creating the constraint on the outlet flow from a [`ReserveBattery`](@ref).

The outlet flow of the stored resource is equal to `:stor_discharge_use`. The variable
`:flow_out` of the different reserve resources, as identified through the functions
[`reserve_up`](@ref) and [`reserve_down`](@ref), is in addition constrained to the reserve
variables `:bat_res_up` and `:bat_res_down`.
"""
function EMB.constraints_flow_out(m, n::ReserveBattery, 𝒯::TimeStructure, modeltype::EnergyModel)
    # Declaration of the required subsets
    p_stor = storage_resource(n)

    # Constraint for the individual input stream connections
    @constraint(m, [t ∈ 𝒯],
        m[:flow_out][n, t, p_stor] == m[:stor_discharge_use][n, t]
    )

    # Constraint for storage reserve up delivery
    @constraint(m, [t ∈ 𝒯],
        m[:bat_res_up][n, t] == sum(m[:flow_out][n, t, p] for p ∈ reserve_up(n))
    )

    # Constraint for storage reserve down delivery
    @constraint(m, [t ∈ 𝒯],
        m[:bat_res_down][n, t] == sum(m[:flow_out][n, t, p] for p ∈ reserve_down(n))
    )
end

"""
    EMB.constraints_level_aux(m, n::HydroStorage, 𝒯, 𝒫, modeltype::EnergyModel)

Method for creating the Δ constraint for the level of a [`HydroStorage`](@ref) node.

The change in storage level in the reservoir at operational periods `t` is the inflow
through the field `level_inflow` plus the input `:stor_charge_use` minus the production
`:stor_discharge_use` and the spillage of water due to overflow `:hydro_spill`.

It furthermore uses the specification of the initial level in a strategic period and bounds
the level from below through the field `level_min`.

!!! note "EnergyModelsRecedingHorizon"
    With a `RecHorEnergyModel`, the initial level is not constrained through the field `level_init`.
"""
function EMB.constraints_level_aux(m, n::HydroStorage, 𝒯, 𝒫, modeltype::EnergyModel)

    # Constraint for the change in the level in a given operational period
    @constraint(m, [t ∈ 𝒯],
        m[:stor_level_Δ_op][n, t] ==
            level_inflow(n, t) + m[:stor_charge_use][n, t] -
            m[:stor_discharge_use][n, t] - m[:hydro_spill][n, t]
    )

    # The initial storage level is given by the specified initial level in the strategic
    # period `t_inv`. This level corresponds to the value before inflow and outflow.
    # This is different to the `RefStorage` node.
    @constraint(m, [t_inv ∈ strategic_periods(𝒯)],
        m[:stor_level][n, first(t_inv)] ==
            level_init(n, first(t_inv)) +
            m[:stor_level_Δ_op][n, first(t_inv)] * duration(first(t_inv))
    )

    # The minimum contents of the reservoir is bounded below. Not allowed
    # to drain it completely.
    @constraint(m, [t ∈ 𝒯],
        m[:stor_level][n, t] ≥ level_min(n, t) * m[:stor_level_inst][n, t]
    )
end

"""
    EMB.constraints_level_aux(m, n::AbstractBattery, 𝒯, 𝒫, modeltype::EnergyModel)

Method for creating the Δ constraint for the level of a generic [`AbstractBattery`](@ref).

It utilizes the efficiencies declared in inputs and outputs of the storage resource.
"""
function EMB.constraints_level_aux(m, n::AbstractBattery, 𝒯, 𝒫, modeltype::EnergyModel)
    # Declaration of the required subsets
    p_stor = storage_resource(n)

    # Constraint for the change in the level in a given operational period
    @constraint(m, [t ∈ 𝒯],
        m[:stor_level_Δ_op][n, t] ==
            m[:stor_charge_use][n, t] * inputs(n, p_stor) -
            m[:stor_discharge_use][n, t] / outputs(n, p_stor)
    )
end

"""
    constraints_usage(m, n::AbstractBattery, 𝒯, modeltype::EnergyModel)

Function for creating the usage constraints of a generic [`AbstractBattery`](@ref).

These constraints calculate the usage of the battery up to each time step for the lifetime
calculations.
"""
function constraints_usage(m, n::AbstractBattery, 𝒯, modeltype::EnergyModel)
    # Declaration of the required subsets
    𝒯ᴵⁿᵛ = strategic_periods(𝒯)
    p_stor = storage_resource(n)

    # Mass/energy balance constraints for stored energy carrier.
    for (t_inv_prev, t_inv) ∈ withprev(𝒯ᴵⁿᵛ)
        # Creation of the iterator and call of the iterator function -
        # The representative period is initiated with the current investment period to allow
        # dispatching on it.
        prev_pers = PreviousPeriods(t_inv_prev, nothing, nothing);
        cyclic_pers = CyclicPeriods(t_inv, t_inv)
        ts = operational_type(t_inv)

        # Constraint for the total usage in a given strategic period
        @constraint(m,
            m[:bat_use_sp][n, t_inv] ==
                sum(
                    m[:stor_charge_use][n, t] * inputs(n, p_stor) * scale_op_sp(t_inv, t)
                for t ∈ t_inv)
        )

        # Constraint for the total charging of the battery given te cycle lifetime
        if !isnothing(cycles(n))
            t = last(t_inv)
            @constraint(m,
                cycles(n) * m[:stor_level_inst][n, t] ≥
                    m[:bat_prev_use_sp][n, t_inv] +
                    m[:bat_use_sp][n, t_inv] * duration_strat(t_inv)
            )
        end

        # Constraint for calculating the charging utilization before the current strategic
        # period
        constraints_usage_sp(m, n, prev_pers, t_inv, modeltype)

        # Iterate through the time structure for calculation of the individual charging
        # cycles
        constraints_usage_iterate(m, n, prev_pers, cyclic_pers, t_inv, t_inv, ts, modeltype)
    end
end
"""
    constraints_usage_sp(m, n::AbstractBattery, prev_pers::PreviousPeriods, t_inv::TS.AbstractStrategicPeriod, modeltype::EnergyModel)

Function for creating the constraints on the previous usage of a generic
[`AbstractBattery`](@ref) before the beginning of a strategic period.

In the case of the first strategic period, it fixes the variable `bat_prev_use_sp` to the
initial usage given by [`initial_usage`](@ref) (0 for a new battery). In all subsequent
strategic periods, the previous usage is calculated.
"""
function constraints_usage_sp(
    m,
    n::AbstractBattery,
    prev_pers::PreviousPeriods{Nothing, Nothing, Nothing},
    t_inv::TS.AbstractStrategicPeriod,
    modeltype::EnergyModel,
)

    JuMP.fix(
        m[:bat_prev_use_sp][n, t_inv],
        initial_usage(n, battery_life(n), t_inv, modeltype);
        force=true,
    )
end
function constraints_usage_sp(
    m,
    n::AbstractBattery,
    prev_pers::PreviousPeriods{<:TS.AbstractStrategicPeriod, Nothing, Nothing},
    t_inv::TS.AbstractStrategicPeriod,
    modeltype::EnergyModel,
)
    disjunct = replace_disjunct(m, n, battery_life(n), prev_pers, t_inv, modeltype)
    @constraint(m,
        m[:bat_prev_use_sp][n, t_inv] == disjunct
    )
end

"""
    constraints_usage_iterate(
        m,
        n::AbstractBattery,
        prev_pers::PreviousPeriods,
        cyclic_pers::CyclicPeriods,
        t_inv::TS.AbstractStrategicPeriod,
        per,
        ::Type{<:TimeStructure},
        modeltype::EnergyModel,
    )

Iterate through the individual time structures of a generic [`AbstractBattery`](@ref).

In the case of `RepresentativePeriods`, additional constraints are calculated for the usage
of the battery in representative periods through introducing the variable `bat_use_rp[𝒩, 𝒯ʳᵖ]`.
"""
function constraints_usage_iterate(
    m,
    n::AbstractBattery,
    prev_pers::PreviousPeriods,
    cyclic_pers::CyclicPeriods,
    t_inv::TS.AbstractStrategicPeriod,
    per,
    ::Type{<:RepresentativePeriods},
    modeltype::EnergyModel,
)
    # Declaration of the required subsets
    𝒯ʳᵖ = repr_periods(per)
    last_rp = last(𝒯ʳᵖ)
    p_stor = storage_resource(n)

    # Constraint for the total usage in a given representative period
    @constraint(m, [t_rp ∈ 𝒯ʳᵖ],
        m[:bat_use_rp][n, t_rp] ==
            sum(
                m[:stor_charge_use][n, t] * inputs(n, p_stor) * scale_op_sp(per, t)
            for t ∈ t_rp)
    )

    # Iterate through the operational structure
    for (t_rp_prev, t_rp) ∈ withprev(𝒯ʳᵖ)
        prev_pers = PreviousPeriods(EMB.strat_per(prev_pers), t_rp_prev, EMB.op_per(prev_pers));
        cyclic_pers = CyclicPeriods(last_rp, t_rp)
        ts = operational_type(t_rp)
        constraints_usage_iterate(m, n, prev_pers, cyclic_pers, t_inv, t_rp, ts, modeltype)
    end
end
"""
In the case of `OperationalScenarios`, we purely iterate through the individual time structures.
"""
function constraints_usage_iterate(
    m,
    n::AbstractBattery,
    prev_pers::PreviousPeriods,
    cyclic_pers::CyclicPeriods,
    t_inv::TS.AbstractStrategicPeriod,
    per,
    ::Type{<:OperationalScenarios},
    modeltype::EnergyModel,
)
    # Declaration of the required subsets
    𝒯ˢᶜ = opscenarios(per)

    # Iterate through the operational structure
    for t_scp ∈ 𝒯ˢᶜ
        ts = operational_type(t_scp)
        constraints_usage_iterate(m, n, prev_pers, cyclic_pers, t_inv, t_scp, ts, modeltype)
    end
end

"""
In the case of `SimpleTimes`, the iterator function is at its lowest level. In this
situation, the previous usage is calculated using the function [`previous_usage`](@ref). The
approach for calculating the constraints is depending on the types in the parametric type
[`EMB.PreviousPeriods`](@extref EnergyModelsBase.PreviousPeriods).
"""
function constraints_usage_iterate(
    m,
    n::AbstractBattery,
    prev_pers::PreviousPeriods,
    cyclic_pers::CyclicPeriods,
    t_inv::TS.AbstractStrategicPeriod,
    per,
    ::Type{<:SimpleTimes},
    modeltype::EnergyModel,
)
    # Declaration of the required subsets
    p_stor = storage_resource(n)

    # Iterate through the operational structure
    for (t_prev, t) ∈ withprev(per)
        prev_pers = PreviousPeriods(strat_per(prev_pers), rep_per(prev_pers), t_prev);

        # Add the constraints for the previous usage
        prev_use = previous_usage(m, n, t_inv, prev_pers, modeltype)

        @constraint(m,
            m[:bat_prev_use][n, t] ==
                prev_use + m[:stor_charge_use][n, t] * inputs(n, p_stor) * duration(t)
        )
    end
end

"""
    EMB.constraints_opex_fixed(m, n::AbstractBattery, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)

Method for creating the constraint on the fixed OPEX of a generic [`AbstractBattery`](@ref).

The function includes fixed OPEX for `charge`, `level`, and `discharge` if the node has the
corresponding storage parameter. The individual contributions are in all situations
calculated based on the installed capacities.

In addition, battery stack replacement is included if the `battery_life` has a limited cycle
lifetime. The division by `duration_strat(t_inv)` for the battery stack replacement is
required due to the multiplication with the duration in the objective function calculation.
"""
function EMB.constraints_opex_fixed(m, n::AbstractBattery, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)

    # Extracts the contribution from the individual components
    if EMB.has_level_OPEX_fixed(n)
        opex_fixed_level = @expression(m, [t_inv ∈ 𝒯ᴵⁿᵛ],
            m[:stor_level_inst][n, first(t_inv)] * opex_fixed(level(n), t_inv)
        )
    else
        opex_fixed_level = @expression(m, [t_inv ∈ 𝒯ᴵⁿᵛ], 0)
    end
    if EMB.has_charge_OPEX_fixed(n)
        opex_fixed_charge = @expression(m, [t_inv ∈ 𝒯ᴵⁿᵛ],
            m[:stor_charge_inst][n, first(t_inv)] * opex_fixed(charge(n), t_inv)
        )
    else
        opex_fixed_charge = @expression(m, [t_inv ∈ 𝒯ᴵⁿᵛ], 0)
    end
    if EMB.has_discharge_OPEX_fixed(n)
        opex_fixed_discharge = @expression(m, [t_inv ∈ 𝒯ᴵⁿᵛ],
            m[:stor_discharge_inst][n, first(t_inv)] * opex_fixed(discharge(n), t_inv)
        )
    else
        opex_fixed_discharge = @expression(m, [t_inv ∈ 𝒯ᴵⁿᵛ], 0)
    end
    if has_degradation(n)
        # Extraction of the battery stack replacement variable
        stack_replace = multiplication_variables(m, n, 𝒯ᴵⁿᵛ, modeltype)
        opex_fixed_degradation = @expression(m, [t_inv ∈ 𝒯ᴵⁿᵛ],
            stack_replace[t_inv] * stack_cost(n, t_inv)
            )
    else
        opex_fixed_degradation = @expression(m, [t_inv ∈ 𝒯ᴵⁿᵛ], 0)
    end

    # Create the overall constraint
    @constraint(m, [t_inv ∈ 𝒯ᴵⁿᵛ],
        m[:opex_fixed][n, t_inv] ==
        opex_fixed_level[t_inv] + opex_fixed_charge[t_inv] + opex_fixed_discharge[t_inv] +
        opex_fixed_degradation[t_inv] / duration_strat(t_inv)
    )
end

#! format: on

"""
    EMB.constraints_level_aux(m, n::HydroReservoir, 𝒯, 𝒫, modeltype::EnergyModel)

Method for creating the Δ constraint for the level of a [`HydroReservoir`](@ref).

The change in storage level in the reservoir at operational periods `t` is the flow into the
reservoir through the variable `stor_charge_use` and inflow (through the function
`vol_inflow`) minus the flow out of the reservoir through the variable `stor_discharge_use`.
"""
function EMB.constraints_level_aux(m, n::HydroReservoir, 𝒯, 𝒫, modeltype::EnergyModel)

    # Constraint for the change in the level in a given operational period
    @constraint(
        m, [t ∈ 𝒯],
        m[:stor_level_Δ_op][n, t] ==
            vol_inflow(n, t) + m[:stor_charge_use][n, t] - m[:stor_discharge_use][n, t])
end

"""
    EMB.constraints_opex_var(m, n::Union{HydroGate, HydroUnit}, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
    EMB.constraints_opex_var(m, n::HydroReservoir, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)

Method for creating the constraint on the variable OPEX of the nodes used in the detailed
hydro power modelling.

The individual methods extend the functions of `EnergyModelsBase` through incorporating the
penalty term for constraint violation.
"""
function EMB.constraints_opex_var(m, n::Union{HydroGate, HydroUnit}, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)
    # Identification of the individual schedule
    schedule = constraint_data(n)
    schedule_up = filter(has_penalty_up, schedule)
    schedule_down = filter(has_penalty_down, schedule)

    # Calculation of the contributions
    opex_var = @expression(m, [t_inv ∈ 𝒯ᴵⁿᵛ],
        sum(m[:cap_use][n, t] * EMB.opex_var(n, t) * scale_op_sp(t_inv, t) for t ∈ t_inv)
    )
    opex_var_pen_up = get_opex_pen_up(m, n, schedule_up, 𝒯ᴵⁿᵛ, modeltype)
    opex_var_pen_down = get_opex_pen_down(m, n, schedule_down, 𝒯ᴵⁿᵛ, modeltype)

    @constraint(m, [t_inv ∈ 𝒯ᴵⁿᵛ],
        m[:opex_var][n, t_inv] ==
            opex_var[t_inv] + opex_var_pen_up[t_inv] + opex_var_pen_down[t_inv]
    )
end
function EMB.constraints_opex_var(m, n::HydroReservoir, 𝒯ᴵⁿᵛ, modeltype::EnergyModel)

    # Extracts the contribution from the individual components
    if EMB.has_level_OPEX_var(n)
        opex_var_level = @expression(m, [t_inv ∈ 𝒯ᴵⁿᵛ],
            sum(
                m[:stor_level][n, t] * opex_var(level(n), t) * scale_op_sp(t_inv, t) for
                t ∈ t_inv
            )
        )
    else
        opex_var_level = @expression(m, [t_inv ∈ 𝒯ᴵⁿᵛ], 0)
    end
    if EMB.has_charge_OPEX_var(n)
        opex_var_charge = @expression(m, [t_inv ∈ 𝒯ᴵⁿᵛ],
            sum(
                m[:stor_charge_use][n, t] * opex_var(charge(n), t) * scale_op_sp(t_inv, t)
                for t ∈ t_inv
            )
        )
    else
        opex_var_charge = @expression(m, [t_inv ∈ 𝒯ᴵⁿᵛ], 0)
    end
    if EMB.has_discharge_OPEX_var(n)
        opex_var_discharge = @expression(m, [t_inv ∈ 𝒯ᴵⁿᵛ],
            sum(
                m[:stor_discharge_use][n, t] *
                opex_var(discharge(n), t) *
                scale_op_sp(t_inv, t) for t ∈ t_inv
            )
        )
    else
        opex_var_discharge = @expression(m, [t_inv ∈ 𝒯ᴵⁿᵛ], 0)
    end

    # Identification of the individual scheduling
    schedule = constraint_data(n)
    schedule_up = filter(has_penalty_up, schedule)      # Max and schedule
    schedule_down = filter(has_penalty_down, schedule)  # Min and schedule

    # Calculation of the contributions
    opex_var_pen_up = get_opex_pen_up(m, n, schedule_up, 𝒯ᴵⁿᵛ, modeltype)
    opex_var_pen_down = get_opex_pen_down(m, n, schedule_down, 𝒯ᴵⁿᵛ, modeltype)

    # Create the overall constraint
    @constraint(m, [t_inv ∈ 𝒯ᴵⁿᵛ],
        m[:opex_var][n, t_inv] ==
            opex_var_level[t_inv] + opex_var_charge[t_inv] + opex_var_discharge[t_inv] +
            opex_var_pen_up[t_inv] + opex_var_pen_down[t_inv]
    )
end

"""
    EMB.constraints_capacity(m, n::HydroUnit, 𝒯::TimeStructure, modeltype::EnergyModel)

Methods for creating the constraints on the maximum capacity of a [`HydroUnit`](@ref) node.

It differs from the base functions through incorporating the PQ curve through the function
[`max_normalized_power`](@ref).

Furthermore, the function [`constraints_capacity_pq`](@ref) is called for creating
additional constraints on the capacity utilization.
"""
function EMB.constraints_capacity(m, n::HydroUnit, 𝒯::TimeStructure, modeltype::EnergyModel)
    @constraint(m, [t ∈ 𝒯], m[:cap_use][n, t] ≤ m[:cap_inst][n, t] * max_normalized_power(n))

    # Call of additional functions for the capacity
    constraints_capacity_pq(m, n, pq_curve(n), 𝒯, modeltype)
    constraints_capacity_installed(m, n, 𝒯, modeltype)
end

"""
    constraints_capacity_pq(m, n::HydroUnit, pq::AbstractPqCurve, 𝒯::TimeStructure, modeltype::EnergyModel)
    constraints_capacity_pq(m, n::HydroUnit, pq::PqPoints, 𝒯::TimeStructure, modeltype::EnergyModel)

Function for creating the constraints on the variables `cap_use` and `discharge_segment` as
declared in the PQ curve `pq` of a [`HydroUnit`](@ref) node.

The method for an `AbstractPqCurve` calls the legacy function [`build_pq_constaints`](@ref)
for backwards compatibility and logs a warning once.
"""
function constraints_capacity_pq(m, n::HydroUnit, pq::AbstractPqCurve, 𝒯::TimeStructure, modeltype::EnergyModel)
    @warn(
        "The function `build_pq_constaints` was replaced by the functions " *
        "`constraints_capacity_pq` and `constraints_flow_out_pq`. It is only called for " *
        "backwards compatibility. Add methods to the new functions for your PQ curve " *
        "instead.",
        maxlog = 1
    )
    build_pq_constaints(m, n, pq, 𝒯)
end
function constraints_capacity_pq(m, n::HydroUnit, pq::PqPoints, 𝒯::TimeStructure, modeltype::EnergyModel)

    Q = discharge_segments(pq)
    η = [
        (power_level(pq, q+1) - power_level(pq, q)) /
        (discharge_level(pq, q+1) - discharge_level(pq, q))
    for q ∈ Q]

    # Range of discharge segments
    @constraint(m, [t ∈ 𝒯, q ∈ Q],
        m[:discharge_segment][n, t, q] ≤
            m[:cap_inst][n, t] * (discharge_level(pq, q+1).- discharge_level(pq, q))
    )

    @constraint(m, [t ∈ 𝒯],
        m[:cap_use][n, t] ==
            sum(m[:discharge_segment][n, t, q]* η[q] for q ∈ Q)
    )
end

"""
    build_pq_constaints(m, n::HydroUnit, pq::AbstractPqCurve, 𝒯::TimeStructure)

Legacy function for creating the constraints of the PQ curve `pq` of a [`HydroUnit`](@ref)
node. [`constraints_capacity_pq`](@ref) calls it for PQ curves that are not `PqPoints` and
have no own method of [`constraints_capacity_pq`](@ref). A method must create the
constraints on the variables `flow_out`, `cap_use`, and `discharge_segment`, as
[`constraints_flow_out_pq`](@ref) creates no constraints for these curves.

!!! warning "Legacy function"
    Its call logs a warning once. Do not add methods for new PQ curves. Add methods to
    [`constraints_capacity_pq`](@ref) and [`constraints_flow_out_pq`](@ref) instead.
"""
function build_pq_constaints end

"""
    EMB.constraints_flow_in(m, n::HydroGenerator, 𝒯::TimeStructure, modeltype::EnergyModel)
    EMB.constraints_flow_in(m, n::HydroPump, 𝒯::TimeStructure, modeltype::EnergyModel)

Method for creating the constraints on the inlet flow of a [`HydroGenerator`](@ref) and
[`HydroPump`](@ref).

!!! tip "`HydroGenerator`"
    - The constraints enforce that the water inlet flow is equal to the outlet flow at each
      operational period `t`, and hence, preserve conservation of mass.
!!! note "`HydroPump`"
    - The electricity flow to the unit is equal to the capacity utilization.
    - The water inlet flow is included in the function [`EMB.constraints_flow_out`](@ref).
"""
function EMB.constraints_flow_in(m, n::HydroGenerator, 𝒯::TimeStructure, modeltype::EnergyModel)
    @constraint(m, [t ∈ 𝒯],
        m[:flow_in][n, t, water_resource(n) ] ==
            m[:flow_out][n, t, water_resource(n)]
    )
end
function EMB.constraints_flow_in(m, n::HydroPump, 𝒯::TimeStructure, modeltype::EnergyModel)
    @constraint(m, [t ∈ 𝒯],
        m[:flow_in][n, t, electricity_resource(n)] ==
            m[:cap_use][n, t]
    )
end

"""
    EMB.constraints_flow_out(m, n::HydroGenerator, 𝒯::TimeStructure, modeltype::EnergyModel)
    EMB.constraints_flow_out(m, n::HydroPump, 𝒯::TimeStructure, modeltype::EnergyModel)

Method for creating the constraint on the outlet flow of a [`HydroGenerator`](@ref) and
[`HydroPump`](@ref).

!!! tip "`HydroGenerator`"
    - The electricity flow from the unit is equal to the capacity utilization.
    - The water inlet flow is included in the function [`EMB.constraints_flow_in`](@ref).
!!! note "`HydroPump`"
    - The constraints enforce that the water outlet flow is equal to the inlet flow at each
      operational period `t`, and hence, preserve conservation of mass.

In both cases, the function [`constraints_flow_out_pq`](@ref) is called for creating the
constraints on the water outlet flow given by the PQ curve.
"""
function EMB.constraints_flow_out(m, n::HydroGenerator, 𝒯::TimeStructure, modeltype::EnergyModel)
    @constraint(m, [t ∈ 𝒯],
        m[:flow_out][n, t, electricity_resource(n)] ==
            m[:cap_use][n, t]
    )

    # Call of an additional function for the outlet flow of the water resource
    constraints_flow_out_pq(m, n, pq_curve(n), 𝒯, modeltype)
end
function EMB.constraints_flow_out(m, n::HydroPump, 𝒯::TimeStructure, modeltype::EnergyModel)
    @constraint(m, [t ∈ 𝒯],
        m[:flow_out][n, t, water_resource(n)] ==
            m[:flow_in][n, t, water_resource(n)]
    )

    # Call of an additional function for the outlet flow of the water resource
    constraints_flow_out_pq(m, n, pq_curve(n), 𝒯, modeltype)
end

"""
    constraints_flow_out_pq(m, n::HydroUnit, pq::AbstractPqCurve, 𝒯::TimeStructure, modeltype::EnergyModel)
    constraints_flow_out_pq(m, n::HydroUnit, pq::PqPoints, 𝒯::TimeStructure, modeltype::EnergyModel)

Function for creating the constraints on the variable `flow_out` given the
`discharge_segment` as declared in the PQ curve `pq` of a [`HydroUnit`](@ref) node.

The method for an `AbstractPqCurve` creates no constraints, as the legacy function
[`build_pq_constaints`](@ref) includes them.
"""
function constraints_flow_out_pq(m, n::HydroUnit, pq::AbstractPqCurve, 𝒯::TimeStructure, modeltype::EnergyModel)
    nothing
end
function constraints_flow_out_pq(m, n::HydroUnit, pq::PqPoints, 𝒯::TimeStructure, modeltype::EnergyModel)

    # Add the constraint for the sum of the discharge segments
    Q = discharge_segments(pq)
    @constraint(m, [t ∈ 𝒯],
        m[:flow_out][n, t, water_resource(n)] ==
            sum(m[:discharge_segment][n, t, q] for q ∈ Q)
    )
end

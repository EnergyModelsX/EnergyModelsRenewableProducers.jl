function EMB.constraints_level_aux(m, n::HydroStorage, 𝒯, 𝒫, modeltype::EMRH.RecHorEnergyModel)

    # Constraint for the change in the level in a given operational period
    @constraint(m, [t ∈ 𝒯],
        m[:stor_level_Δ_op][n, t] ==
            EMRP.level_inflow(n, t) + m[:stor_charge_use][n, t] -
            m[:stor_discharge_use][n, t] - m[:hydro_spill][n, t]
    )

    # The minimum contents of the reservoir is bounded below. Not allowed
    # to drain it completely.
    @constraint(m, [t ∈ 𝒯],
        m[:stor_level][n, t] ≥ EMRP.level_min(n, t) * m[:stor_level_inst][n, t]
    )
end

function EMRP.constraints_usage_sp(
    m,
    n::AbstractBattery,
    prev_pers::PreviousPeriods{Nothing, Nothing, Nothing},
    t_inv::TS.AbstractStrategicPeriod,
    modeltype::EMRH.RecHorEnergyModel,
)
    # The previous usage in the first strategic period of a horizon is constrained instead
    # of fixed, as the initialization data can contain a parameter instead of a value
    @constraint(m,
        m[:bat_prev_use_sp][n, t_inv] ==
            EMRP.initial_usage(n, EMRP.battery_life(n), t_inv, modeltype)
    )
end

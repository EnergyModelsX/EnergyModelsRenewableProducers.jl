function Accessors.ConstructionBase.constructorof(obj::Type{<:ScheduleConstraint})
    return function (args...)
        if length(args) == 4 && any(isa(a, TimeProfile{<:VariableRef}) for a ∈ args[3:4])
            throw(ArgumentError(
                "A `ScheduleConstraint` cannot be reset with `VariableRef`s in the fields " *
                "`flag` or `penalty`. With `EnergyModelsRecedingHorizon` and " *
                "`ParametricOptInterface`, only the field `value` of a " *
                "`ScheduleConstraint` can be an `OperationalProfile`. The fields `flag` " *
                "and `penalty` must be `FixedProfile`s.",
            ))
        end
        return obj(args...)
    end
end

EMRP.initial_usage(
    n::AbstractBattery,
    bat_life::CycleLife,
    t_inv,
    modeltype::EMRH.RecHorEnergyModel,
) = EMRH.data_init(n).init_val_dict[:bat_prev_use]

function EMRP.check_usage_init(
    n::AbstractBattery,
    bat_life::CycleLife,
    𝒯,
    modeltype::EMRH.RecHorEnergyModel,
)
    has_key = EMRH.has_init(n) && haskey(EMRH.data_init(n).init_val_dict, :bat_prev_use)
    @assert_or_log(
        has_key,
        "A battery with a `CycleLife` and EnergyModelsRecedingHorizon requires the key " *
        "`:bat_prev_use` in its `InitData`."
    )
    if has_key
        init_use = EMRH.data_init(n).init_val_dict[:bat_prev_use]
        if isa(init_use, Real)
            t_inv = first(strategic_periods(𝒯))
            @assert_or_log(
                0 ≤ init_use ≤ EMRP.capacity_max(n, t_inv, modeltype),
                "The value of the key `:bat_prev_use` in the `InitData` must be in the " *
                "range [0, `cycles` times the maximum storage level capacity]."
            )
        end
    end
end

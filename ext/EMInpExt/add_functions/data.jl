function EMInp.create_single_data(
    data_type::Type{MinSchedule},
    element_type,
    element_data::Dict,
    case_data::AbstractCaseData,
    modeltype::EnergyModel,
)
    return create_schedule(MinSchedule, "schedule_minimum", element_data, case_data)
end
function EMInp.create_single_data(
    data_type::Type{MaxSchedule},
    element_type,
    element_data::Dict,
    case_data::AbstractCaseData,
    modeltype::EnergyModel,
)
    return create_schedule(MaxSchedule, "schedule_maximum", element_data, case_data)
end
function EMInp.create_single_data(
    data_type::Type{EqualSchedule},
    element_type,
    element_data::Dict,
    case_data::AbstractCaseData,
    modeltype::EnergyModel,
)
    return create_schedule(EqualSchedule, "schedule_equal", element_data, case_data)
end

function create_schedule(
    sched_type::Type{<:EMRP.AbstractScheduleType},
    prefix::String,
    element_data::Dict,
    case_data::AbstractCaseData,
)
    # Extract the time structure and the resources
    𝒯 = get_time_struct(case_data)
    𝒫 = get_products(case_data)
    dir_data = data_path(case_data)

    # Create the schedule constraint
    return ScheduleConstraint{sched_type}(
        match_resource(element_data[prefix * "_resource"], 𝒫),
        time_profile(element_data[prefix * "_value"], 𝒯, dir_data),
        time_profile(element_data[prefix * "_flag"], 𝒯, dir_data),
        time_profile(element_data[prefix * "_penalty"], 𝒯, dir_data),
    )
end

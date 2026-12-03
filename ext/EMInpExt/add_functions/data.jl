function EMInp.create_single_data(
    data_type::Type{ScheduleConstraint{T}},
    element_type,
    element_data::Dict,
    case_data::AbstractCaseData,
    modeltype::EnergyModel,
) where {T<:EMRP.AbstractScheduleType}
    # Extract the time structure and the resources
    𝒯 = get_time_struct(case_data)
    𝒫 = get_products(case_data)
    dir_data = data_path(case_data)

    # A missing resource is read as `nothing`, which is only valid for nodes with a single
    # scheduled quantity
    prefix = schedule_prefix(T)
    res = get(element_data, prefix * "_resource", nothing)
    res = isnothing(res) ? nothing : match_resource(res, 𝒫)

    # Create the schedule constraint
    return ScheduleConstraint{T}(
        res,
        time_profile(element_data[prefix * "_value"], 𝒯, dir_data),
        time_profile(element_data[prefix * "_flag"], 𝒯, dir_data),
        time_profile(element_data[prefix * "_penalty"], 𝒯, dir_data),
    )
end

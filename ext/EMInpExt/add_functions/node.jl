function EMInp.create_single_node(
    node_type::Type{<:AbstractNonDisRES},
    id,
    node_data::Dict,
    case_data::AbstractCaseData,
    storyline::AbstractStoryline,
    modeltype::EnergyModel,
)
    # Extract the time structure and the resources
    𝒯 = get_time_struct(case_data)
    𝒫 = get_products(case_data)
    dir_data = data_path(case_data)

    # Create the node with the fields of a `NonDisRES`
    _warn_type(node_type, NonDisRES, id)
    return node_type(
        id,
        time_profile(node_data["capacity"], 𝒯, dir_data),
        time_profile(node_data["profile"], 𝒯, dir_data),
        time_profile(node_data["OPEX_variable"], 𝒯, dir_data),
        time_profile(node_data["OPEX_fixed"], 𝒯, dir_data),
        resource_dict(Dict(node_data["output"]), 𝒫),
        create_data(node_type, node_data, case_data, modeltype),
    )
end
function EMInp.create_single_node(
    node_type::Type{HydroStor},
    id,
    node_data::Dict,
    case_data::AbstractCaseData,
    storyline::AbstractStoryline,
    modeltype::EnergyModel,
)
    # Extract the time structure and the resources
    𝒯 = get_time_struct(case_data)
    𝒫 = get_products(case_data)
    dir_data = data_path(case_data)

    # Create the node
    stor_behavior = map_type(STORAGEBEHAVIOR_MAP, node_data, "storage_behavior")
    return HydroStor{stor_behavior}(
        id,
        get_stor_params("level", node_data, dir_data, 𝒯, storyline),
        get_stor_params("discharge", node_data, dir_data, 𝒯, storyline),
        time_profile(node_data["level_initial"], 𝒯, dir_data),
        time_profile(node_data["level_inflow"], 𝒯, dir_data),
        time_profile(node_data["level_min"], 𝒯, dir_data),
        match_resource(node_data["resource_stored"], 𝒫),
        resource_dict(Dict(node_data["input"]), 𝒫),
        resource_dict(Dict(node_data["output"]), 𝒫),
        create_data(node_type, node_data, case_data, modeltype),
    )
end
function EMInp.create_single_node(
    node_type::Type{PumpedHydroStor},
    id,
    node_data::Dict,
    case_data::AbstractCaseData,
    storyline::AbstractStoryline,
    modeltype::EnergyModel,
)
    # Extract the time structure and the resources
    𝒯 = get_time_struct(case_data)
    𝒫 = get_products(case_data)
    dir_data = data_path(case_data)

    # Create the node
    stor_behavior = map_type(STORAGEBEHAVIOR_MAP, node_data, "storage_behavior")
    return PumpedHydroStor{stor_behavior}(
        id,
        get_stor_params("charge", node_data, dir_data, 𝒯, storyline),
        get_stor_params("level", node_data, dir_data, 𝒯, storyline),
        get_stor_params("discharge", node_data, dir_data, 𝒯, storyline),
        time_profile(node_data["level_initial"], 𝒯, dir_data),
        time_profile(node_data["level_inflow"], 𝒯, dir_data),
        time_profile(node_data["level_min"], 𝒯, dir_data),
        match_resource(node_data["resource_stored"], 𝒫),
        resource_dict(Dict(node_data["input"]), 𝒫),
        resource_dict(Dict(node_data["output"]), 𝒫),
        create_data(node_type, node_data, case_data, modeltype),
    )
end
function EMInp.create_single_node(
    node_type::Type{HydroReservoir},
    id,
    node_data::Dict,
    case_data::AbstractCaseData,
    storyline::AbstractStoryline,
    modeltype::EnergyModel,
)
    # Extract the time structure and the resources
    𝒯 = get_time_struct(case_data)
    𝒫 = get_products(case_data)
    dir_data = data_path(case_data)

    # Create the node
    stor_behavior = map_type(STORAGEBEHAVIOR_MAP, node_data, "storage_behavior")
    return HydroReservoir{stor_behavior}(
        id,
        get_stor_params("level", node_data, dir_data, 𝒯, storyline),
        time_profile(node_data["level_inflow"], 𝒯, dir_data),
        match_resource(node_data["resource_stored"], 𝒫),
        create_data(node_type, node_data, case_data, modeltype),
    )
end
function EMInp.create_single_node(
    node_type::Type{HydroGate},
    id,
    node_data::Dict,
    case_data::AbstractCaseData,
    storyline::AbstractStoryline,
    modeltype::EnergyModel,
)
    # Extract the time structure and the resources
    𝒯 = get_time_struct(case_data)
    𝒫 = get_products(case_data)
    dir_data = data_path(case_data)

    # Create the node
    return HydroGate(
        id,
        time_profile(node_data["capacity"], 𝒯, dir_data),
        time_profile(node_data["OPEX_variable"], 𝒯, dir_data),
        time_profile(node_data["OPEX_fixed"], 𝒯, dir_data),
        match_resource(node_data["resource_water"], 𝒫),
        create_data(node_type, node_data, case_data, modeltype),
    )
end
function EMInp.create_single_node(
    node_type::Type{<:EMRP.HydroUnit},
    id,
    node_data::Dict,
    case_data::AbstractCaseData,
    storyline::AbstractStoryline,
    modeltype::EnergyModel,
)
    # Extract the time structure and the resources
    𝒯 = get_time_struct(case_data)
    𝒫 = get_products(case_data)
    dir_data = data_path(case_data)

    # Create the node
    _warn_type(node_type, HydroGenerator, id)
    return node_type(
        id,
        time_profile(node_data["capacity"], 𝒯, dir_data),
        get_pq_curve(node_data, 𝒫, 𝒯, storyline),
        time_profile(node_data["OPEX_variable"], 𝒯, dir_data),
        time_profile(node_data["OPEX_fixed"], 𝒯, dir_data),
        match_resource(node_data["resource_electricity"], 𝒫),
        match_resource(node_data["resource_water"], 𝒫),
        create_data(node_type, node_data, case_data, modeltype),
    )
end

function EMInp.create_single_node(
    node_type::Type{Battery},
    id,
    node_data::Dict,
    case_data::AbstractCaseData,
    storyline::AbstractStoryline,
    modeltype::EnergyModel,
)
    # Extract the time structure and the resources
    𝒯 = get_time_struct(case_data)
    𝒫 = get_products(case_data)
    dir_data = data_path(case_data)

    # Create the node
    stor_behavior = map_type(STORAGEBEHAVIOR_MAP, node_data, "storage_behavior")
    return Battery{stor_behavior}(
        id,
        get_stor_params("charge", node_data, dir_data, 𝒯, storyline),
        get_stor_params("level", node_data, dir_data, 𝒯, storyline),
        get_stor_params("discharge", node_data, dir_data, 𝒯, storyline),
        match_resource(node_data["resource_stored"], 𝒫),
        resource_dict(Dict(node_data["input"]), 𝒫),
        resource_dict(Dict(node_data["output"]), 𝒫),
        get_battery_life(node_data, dir_data, 𝒯, storyline),
        create_data(node_type, node_data, case_data, modeltype),
    )
end
function EMInp.create_single_node(
    node_type::Type{ReserveBattery},
    id,
    node_data::Dict,
    case_data::AbstractCaseData,
    storyline::AbstractStoryline,
    modeltype::EnergyModel,
)
    # Extract the time structure and the resources
    𝒯 = get_time_struct(case_data)
    𝒫 = get_products(case_data)
    dir_data = data_path(case_data)

    # Create the node
    stor_behavior = map_type(STORAGEBEHAVIOR_MAP, node_data, "storage_behavior")
    return ReserveBattery{stor_behavior}(
        id,
        get_stor_params("charge", node_data, dir_data, 𝒯, storyline),
        get_stor_params("level", node_data, dir_data, 𝒯, storyline),
        get_stor_params("discharge", node_data, dir_data, 𝒯, storyline),
        match_resource(node_data["resource_stored"], 𝒫),
        resource_dict(Dict(node_data["input"]), 𝒫),
        resource_dict(Dict(node_data["output"]), 𝒫),
        get_battery_life(node_data, dir_data, 𝒯, storyline),
        ResourceCarrier[match_resource(p, 𝒫) for p ∈ node_data["reserve_up"]],
        ResourceCarrier[match_resource(p, 𝒫) for p ∈ node_data["reserve_down"]],
        create_data(node_type, node_data, case_data, modeltype),
    )
end

"""
    get_pq_curve(node_data::Dict, 𝒫::Vector{<:Resource}, 𝒯::TimeStructure, storyline::AbstractStoryline)
    get_pq_curve(_::Type{PqPoints}, node_data::Dict, 𝒫::Vector{<:Resource}, 𝒯::TimeStructure, storyline::AbstractStoryline)

Return the PQ curve of a hydropower node from the input data.

New types require a method with the type as first argument and an entry in `PQ_MAP`.
"""
function get_pq_curve(
    node_data::Dict,
    𝒫::Vector{<:Resource},
    𝒯::TimeStructure,
    storyline::AbstractStoryline,
)
    pq_type = map_type(PQ_MAP, node_data, "pq_type")
    return get_pq_curve(pq_type, node_data, 𝒫, 𝒯, storyline)
end
function get_pq_curve(
    _::Type{PqPoints},
    node_data::Dict,
    𝒫::Vector{<:Resource},
    𝒯::TimeStructure,
    storyline::AbstractStoryline,
)
    return PqPoints(node_data["pq_power_level"], node_data["pq_discharge_level"])
end

"""
    get_battery_life(node_data::Dict, dir_data::String, 𝒯::TimeStructure, storyline::AbstractStoryline)
    get_battery_life(_::Type{InfLife}, node_data::Dict, dir_data::String, 𝒯::TimeStructure, storyline::AbstractStoryline)
    get_battery_life(_::Type{CycleLife}, node_data::Dict, dir_data::String, 𝒯::TimeStructure, storyline::AbstractStoryline)

Return the battery life of a battery node from the input data.

New types require a method with the type as first argument and an entry in `BAT_LIFE_MAP`.
"""
function get_battery_life(
    node_data::Dict,
    dir_data::String,
    𝒯::TimeStructure,
    storyline::AbstractStoryline,
)
    bat_life_type = map_type(BAT_LIFE_MAP, node_data, "battery_life_type")
    return get_battery_life(bat_life_type, node_data, dir_data, 𝒯, storyline)
end
function get_battery_life(
    _::Type{InfLife},
    node_data::Dict,
    dir_data::String,
    𝒯::TimeStructure,
    storyline::AbstractStoryline,
)
    return InfLife()
end
function get_battery_life(
    _::Type{CycleLife},
    node_data::Dict,
    dir_data::String,
    𝒯::TimeStructure,
    storyline::AbstractStoryline,
)
    return CycleLife(
        node_data["battery_life_cycles"],
        node_data["battery_life_degradation"],
        time_profile(node_data["battery_life_stack_cost"], 𝒯, dir_data),
        get(node_data, "battery_cycles_initial", 0.0),
    )
end

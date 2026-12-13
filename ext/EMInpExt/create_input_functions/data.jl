function EMInp.input_map(data::ScheduleConstraint{T}) where {T<:EMRP.AbstractScheduleType}
    # The resource is not written if it is `nothing`, as a missing resource is read as such
    prefix = schedule_prefix(T)
    map = OrderedDict{String,Any}()
    if !isnothing(EMRP.resource(data))
        map[prefix * "_resource"] = EMRP.resource
    end
    map[prefix * "_value"] = x -> x.value
    map[prefix * "_flag"] = x -> x.flag
    map[prefix * "_penalty"] = x -> x.penalty
    return map
end

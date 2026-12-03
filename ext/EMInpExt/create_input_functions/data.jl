function EMInp.input_map(::ScheduleConstraint{MinSchedule})
    return schedule_map("schedule_minimum")
end
function EMInp.input_map(::ScheduleConstraint{MaxSchedule})
    return schedule_map("schedule_maximum")
end
function EMInp.input_map(::ScheduleConstraint{EqualSchedule})
    return schedule_map("schedule_equal")
end

function schedule_map(prefix::String)
    map = OrderedDict{String,Any}()
    map[prefix * "_resource"] = EMRP.resource
    map[prefix * "_value"] = x -> x.value
    map[prefix * "_flag"] = x -> x.flag
    map[prefix * "_penalty"] = x -> x.penalty
    return map
end

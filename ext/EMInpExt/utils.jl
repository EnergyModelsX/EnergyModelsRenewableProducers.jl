EMInp._warn_type(::Type{HydroPump}, ::Type{HydroGenerator}, ::Any) = nothing

"""
    schedule_prefix(::Type{MinSchedule})
    schedule_prefix(::Type{MaxSchedule})
    schedule_prefix(::Type{EqualSchedule})

Return the prefix of the fields of a schedule constraint of the given type.
"""
schedule_prefix(::Type{MinSchedule}) = "schedule_minimum"
schedule_prefix(::Type{MaxSchedule}) = "schedule_maximum"
schedule_prefix(::Type{EqualSchedule}) = "schedule_equal"

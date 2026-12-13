module EMInpExt

using EnergyModelsBase
using EnergyModelsRenewableProducers
using EnergyModelsInputs
using EnergyModelsInputs: AbstractCaseData, map_type, NODE_MAP, EXTDATA_MAP
using EnergyModelsInputs: STORAGEBEHAVIOR_MAP
using EnergyModelsInputs: add_capacity_field!, add_opex_fields!, _warn_type
using EnergyModelsInputs.OrderedCollections: OrderedDict
using TimeStruct

const EMB = EnergyModelsBase
const EMRP = EnergyModelsRenewableProducers
const EMInp = EnergyModelsInputs

include(joinpath("add_functions", "data.jl"))
include(joinpath("add_functions", "node.jl"))
include(joinpath("create_input_functions", "data.jl"))
include(joinpath("create_input_functions", "node.jl"))
include("utils.jl")

const PQ_MAP = Dict{String,Any}()
const BAT_LIFE_MAP = Dict{String,Any}()

function __init__()
    NODE_MAP["NonDisRES"] = NonDisRES
    NODE_MAP["HydroStor"] = HydroStor
    NODE_MAP["PumpedHydroStor"] = PumpedHydroStor

    NODE_MAP["HydroReservoir"] = HydroReservoir
    NODE_MAP["HydroGate"] = HydroGate
    NODE_MAP["HydroGenerator"] = HydroGenerator
    NODE_MAP["HydroPump"] = HydroPump

    NODE_MAP["Battery"] = Battery
    NODE_MAP["ReserveBattery"] = ReserveBattery

    EXTDATA_MAP["MinSchedule"] = ScheduleConstraint{MinSchedule}
    EXTDATA_MAP["MaxSchedule"] = ScheduleConstraint{MaxSchedule}
    EXTDATA_MAP["EqualSchedule"] = ScheduleConstraint{EqualSchedule}

    PQ_MAP["PqPoints"] = PqPoints

    BAT_LIFE_MAP["InfLife"] = InfLife
    BAT_LIFE_MAP["CycleLife"] = CycleLife
end

end

using EnergyModelsBase
using EnergyModelsInvestments
using EnergyModelsRenewableProducers
using EnergyModelsRecedingHorizon
using HiGHS
using JuMP
using Test
using TimeStruct

const EMB = EnergyModelsBase
const EMI = EnergyModelsInvestments
const EMRP = EnergyModelsRenewableProducers
const EMRH = EnergyModelsRecedingHorizon
const TS = TimeStruct

@testset "RenewableProducers" verbose=true begin
    include("utils.jl")

    @testset "RP | AbstractNonDisRES" begin
        include("test_nondisres.jl")
    end

    @testset "RP | HydroStorage" begin
        include("test_hydro.jl")
    end

    @testset "RP | HydroReservoir" begin
        include("test_hydro_reservoir.jl")
    end

    @testset "RP | HydroGate" begin
        include("test_hydro_gate.jl")
    end

    @testset "RP | ScheduleConstraint" begin
        include("test_schedule_constraint.jl")
    end

    @testset "RP | HydroUnit" begin
        include("test_hydro_unit.jl")
    end

    @testset "RP | Battery storage" begin
        include("test_battery.jl")
    end

    @testset "RP | Checks" begin
        include("test_checks.jl")
    end

    @testset "RP | examples" begin
        include("test_examples.jl")
    end
end

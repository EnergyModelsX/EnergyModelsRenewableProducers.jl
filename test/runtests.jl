using EnergyModelsBase
using EnergyModelsInvestments
using EnergyModelsRenewableProducers
using EnergyModelsRecedingHorizon
using HiGHS
using JuMP
using ParametricOptInterface
using Test
using TimeStruct
import Interpolations

const EMB = EnergyModelsBase
const EMI = EnergyModelsInvestments
const EMRP = EnergyModelsRenewableProducers
const EMRH = EnergyModelsRecedingHorizon
const POI = ParametricOptInterface
const TS = TimeStruct

@testset "RenewableProducers" verbose=true begin
    include("utils.jl")

    @testset "RP | Non-dispatchable renewable energy source" begin
        include("test_nondisres.jl")
    end

    @testset "RP | Hydropower" begin
        include("test_hydro.jl")
    end

    @testset "RP | Detailed hydropower" begin
        include("test_detailed_hydro.jl")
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

    redirect_stdio(stdout=devnull, stderr=devnull) do
        @testset "RP | constructors" begin
            include("test_constructors.jl")
        end
    end
end

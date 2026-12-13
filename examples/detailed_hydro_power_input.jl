using Pkg
# Activate the local environment including EnergyModelsRenewableProducers, EnergyModelsInputs,
# HiGHS, PrettyTables
Pkg.activate(@__DIR__)
# Use dev version if run as part of tests
haskey(ENV, "EMX_TEST") && Pkg.develop(path = joinpath(@__DIR__, ".."))
# Install the dependencies.
Pkg.instantiate()

# Import the required packages
using EnergyModelsBase
using EnergyModelsInputs
using EnergyModelsRenewableProducers
using HiGHS
using JuMP
using PrettyTables
using TimeStruct

const EMB = EnergyModelsBase

"""
    generate_detailed_hydro_power_input_example_data()

Generate the data for an example consisting of a cascaded hydropower system from the input
files in the folder `data/detailed_hydro_power`.
The system is the same as in the example `detailed_hydro_power.jl`, but the nodes, links,
resources, and the model type are read from YAML and CSV files through the package
`EnergyModelsInputs`.

The upper and lower `HydroReservoir` are connected through a `HydroGenerator`, a
`HydroPump`, and a `HydroGate`.
The lower `HydroReservoir` and the `RefSink` representing the ocean are connected through a
`HydroGenerator`.
It is possible to both sell to and buy from an electricity market.
"""
function generate_detailed_hydro_power_input_example_data()
    @info "Generate case data - Detailed hydropower example from input files"

    # Variables for the individual entries of the time structure
    op_duration = [1, 1, 2, 3] .* 24 # Operational period duration
    op_number = length(op_duration)   # Number of operational periods
    operational_periods = SimpleTimes(op_number, op_duration)

    # The number of operational periods times the duration of the operational periods.
    # This implies, that a strategic period is 7*24 times longer than an operational period.
    op_per_strat = sum(op_duration)

    # Create the time structure, as it is not part of the input files
    T = TwoLevel(2, 1, operational_periods; op_per_strat)

    # Read the case and the model type from the input files
    # The folder `Default` holds the files `resources.yml`, `global_data.yml`, `techs.yml`,
    # the case file `case_hydro_detailed.yml`, and the CSV files of the time profiles
    datafolder = joinpath(@__DIR__, "data", "detailed_hydro_power")
    case, model = setup_case(datafolder, OperationalModel, T, BaseCase("case_hydro_detailed"))
    return case, model
end

# Generate the case and model data and run the model
case, model = generate_detailed_hydro_power_input_example_data()
optimizer = optimizer_with_attributes(HiGHS.Optimizer, MOI.Silent() => true)
m = EMB.run_model(case, model, optimizer)

"""
    process_det_hydro_input_results(m, case)

Function for processing the results to be represented in a table afterwards.
"""
function process_det_hydro_input_results(m, case)
    # Extract the nodes through their ids and the first strategic period from the data
    𝒩 = get_nodes(case)
    upper = match_node("reservoir_up", 𝒩)
    lower = match_node("reservoir_down", 𝒩)
    generator_up = match_node("hydro_gen_up", 𝒩)
    generator_low = match_node("hydro_gen_down", 𝒩)
    pump = match_node("hydro_pump", 𝒩)
    sp1 = first(strategic_periods(get_time_struct(case)))

    # System variables
    lvl_up = JuMP.Containers.rowtable(      # Upper reservoir level
        value,
        m[:stor_level][upper, collect(sp1)];
        header = [:t, :level],
    )
    lvl_low = JuMP.Containers.rowtable(     # Lower reservoir level
        value,
        m[:stor_level][lower, collect(sp1)];
        header = [:t, :level],
    )
    gen_up = JuMP.Containers.rowtable(      # Upper generator
        value,
        m[:cap_use][generator_up, collect(sp1)];
        header = [:t, :gen],
    )
    gen_low = JuMP.Containers.rowtable(     # Lower generator
        value,
        m[:cap_use][generator_low, collect(sp1)];
        header = [:t, :gen],
    )
    pump_l = JuMP.Containers.rowtable(      # Pump
        value,
        m[:cap_use][pump, collect(sp1)];
        header = [:t, :gen],
    )

    # Set up the individual named tuples as a single named tuple
    table = [
        (
            t = repr(con_1.t),
            Upper_level = round(con_1.level; digits = 2),
            Lower_level = round(con_2.level; digits = 2),
            Upper_generator = round(con_3.gen; digits = 2),
            Lower_generator = round(con_4.gen; digits = 2),
            Pump = round(con_5.gen; digits = 2),
        ) for (con_1, con_2, con_3, con_4, con_5) ∈
        zip(lvl_up, lvl_low, gen_up, gen_low, pump_l)
    ]
    return table
end

# Display some results
table = process_det_hydro_input_results(m, case)
@info(
    "Individual results from the hydro power system read from input files:\n" *
    " - Generation and pumping never occurs simultaneously.\n" *
    " - It is beneficial to limit the production to the periods with high prices while\n" *
    "   buying from the market at low prices for pumping between the reservoirs.\n" *
    " - The lower reservoir is not emptied in `sp1-t4` to be able to pump water in `sp1-t1`\n" *
    "   to the upper reservoir at low prices.\n"
)
pretty_table(table)

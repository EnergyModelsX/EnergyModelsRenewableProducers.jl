# Release notes

## Version 0.7.4 (2026-12-13)

### `EnergyModelsInputs` extension

* Added the extension `EMInpExt` for reading the nodes and `ScheduleConstraint`s from input files of `EnergyModelsInputs` and writing them (requires `EnergyModelsInputs` v0.9), moved from `EnergyModelsInputs`.
* `PQ_MAP` and `BAT_LIFE_MAP` moved into `EMInpExt`.
* New optional field `battery_cycles_initial` for the initial usage of a `CycleLife`.
* Subtypes of `AbstractNonDisRES` with the fields of a `NonDisRES` only require an entry in `NODE_MAP`.
* `ScheduleConstraint`s are written so that they are read again, also without resource.

## Version 0.7.3 (2026-12-03)

### Check improvements

* `ReserveBattery` checks reject every reserve resource in `input` or `output`, also with several reserve resources, and the `stack_cost` message of `CycleLife` names the field correctly.
* `Battery` and `ReserveBattery` checks require positive values in `input` and `output`.
* New method `EMB.check_node_default` for `AbstractNonDisRES`: the checks of `NonDisRES`, including the range of `profile`, apply to all subtypes without their own `check_node` method.
* `HydroUnit` checks require at least two `PqPoints`, accept collinear curves, and no longer throw an error for vectors of different length.
* `HydroStorage` checks index `level_init` with the first operational period of each strategic period, so `OperationalProfile`s are accepted.
* `ScheduleConstraint`s are only accepted for `HydroReservoir`, `HydroGate`, `HydroGenerator`, and `HydroPump` nodes.

### Minor updates

* Improved structure for `build_pq_constaints`:
  * `constraints_capacity_pq` called in `constraints_capacity` for capacity variable related constraints.
  * `constraints_flow_out_pq` called in `constraints_flow_out` for flow related constraints.
  * `build_pq_constaints` kept as legacy function for PQ curves without methods.
* Sped up model creation with `ScheduleConstraint`s.
* Clean-up of the package.
* New optional field `init` of `CycleLife` (accessor `usage_init`) for the number of equivalent full cycles before the first strategic period.
  The existing constructor without `init` sets it to 0.
* Batteries with `RecedingAccumulating` and a `CycleLife` carry their usage over between the horizons of `EnergyModelsRecedingHorizon`.
  They require the key `:bat_prev_use` (previous usage in energy) in their `InitData`, *e.g.*, `InitData(Dict(:stor_level => 0.0, :bat_prev_use => 0.0))`, as `StorageInitData` only provides `:stor_level`.
* An `OperationalProfile` in `flag` or `penalty` of a `ScheduleConstraint` now throws an `ArgumentError` in `EnergyModelsRecedingHorizon` with `ParametricOptInterface`, instead of a `MethodError`.

### Documentation

* Fixed docstrings:
  * Stale information was updated.
  * Grammar and typos were fixed.
* Fixed documentation:
  * Stale information was updated to reflect the current state of the package.
  * Typos and grammatical errors were fixed.

### Tests

* Restructured the test set with one file per node, abstract supertype, or `ExtensionData`.
* Each file has the testsets *Check functions*, *Utility functions*, *Constructor methods*, and *Constraint implementation* with a case builder and expected values derived by hand.
* Added `element_optimize` to the shared helper file `test/utils.jl`.

## Version 0.7.2 (2026-11-05)

### Enhancement

* Rewrote the  cycle life constraint for `CycleLife` of an `AbstractBattery`:
  * New constraint introduced on higher level.
  * Behavior of the battery not changed.
* Use `has_repr_periods` from `TimeStruct` for declaring representative period variables.
* Use `operational_type` from `TimeStruct` for dispatching on the operational time structure.
* Replaced the alias `Data` with `ExtensionData`.
* Moved the test of the examples into a separate process using the environment of the `examples` folder.

### Bug fixes

* Fixed `constraint_data` so that soft `ScheduleConstraint` penalties are included in the OPEX when a node has other `ExtensionData`.
* Fixed the reset of `ScheduleConstraint` in `EnergyModelsRecedingHorizon` through a `constructorof` method in `EMRHExt`.
* Allowed `VariableRef`s in the field `value` of `ScheduleConstraint` for using `ParametricOptInterface` in `EnergyModelsRecedingHorizon`.

## Version 0.7.1 (2026-06-10)

### Bug fixes

* Fixed a bug in the checks when using `StrategicProfile` for the stack costs of `CycleLife` in a `AbstractBattery` node and `TwoLevelTree` as time structure.

## Version 0.7.0 (2026-04-16)

### Breaking changes

* Adjusted to the changes introduced in [`EnergyModelsInvestments` 0.9](https://github.com/EnergyModelsX/EnergyModelsInvestments.jl/releases/tag/v0.9.0) and [`EnergyModelsBase` 0.10](https://github.com/EnergyModelsX/EnergyModelsBase.jl/releases/tag/v0.10.0):
  * Breaking change required as early retirement is now allowed.
  * Early retirement changes the model behavior.
  * Test set was required to be adjusted, highlighting the potential impact of the changes

### Minor updates

* Improved the documentation and unified the docstrings.
* Removed error when `RegHydroStor` was still used as legacy constructor.

## Version 0.6.8 (2026-03-18)

### Bugfix

Fixed a bug when using `EnergyModelsRecedingHorizon` and `HydroStorage` nodes due to the initialization.

* The value of the field `level_init` was contradicting `InitData`.
* A quick fix was through providing a new method for `constraints_level_aux` when the modeltype is a `RecHorEnergyModel`.
* The change should not lead to method ambiguities.

## Version 0.6.7 (2025-10-23)

* Fixed a bug in the internal functions `get_opex_pen_up` and `get_opex_pen_down`, such that they now work with InvestmentData.

## Version 0.6.6 (2025-09-25)

* Minor updates to the documentation.

### Rework of the scheduling constraints

* Rework of the testset for the scheduling constraints.
* Reduced number of lines through introduction of variable extraction functions to unify scheduling constraints.
* Moved scheduling constraint calculations to extension data.
* Allow for investments in the detailed hydropower nodes.

### Bugfixes

* Fixed a bug in the internal function `is_constraint_resource`.
* Fixed a bug in hard `ScheduleConstraint{EqualSchedule}` constraint for `HydroReservoir`.
* Removed the function `EMB.level(n::HydroReservoir, t)` as it would not work in the current design.

## Version 0.6.5 (2025-02-10)

* Adjusted to [`EnergyModelsBase` v0.9.0](https://github.com/EnergyModelsX/EnergyModelsBase.jl/releases/tag/v0.9.0):
  * Increased version nubmer for EMB.
  * Model worked without adjustments.
  * Adjustments only required for simple understanding of changes.

## Version 0.6.4 (2024-11-29)

* Fixed errors overseen from the inclusion of batteries and detailed hydropower.
* Extended on tests to avoid errors like these in the future.
* Provided a comprehensive testset for checks.

## Version 0.6.3 (2024-11-27)

### Battery modelling

* Introduced two different battery nodes.
* Both nodes utilize charge and discharge efficiencies as well as potential for battery stack degradation.
* `Battery` nodes:
  * Simplified version.
  * Includes all standard battery behaviors.
* `ReserveBattery` nodes:
  * Extends `Battery` with the potential for specifying a reserve that the battery can supply.
  * Reserve can be both upwards and downwards, that is providing capacity to the system and use surplus capacity from the system through charging.

### Detailed hydropower modelling

* Introduced a detailed modelling of hydro power utilizing multiple nodes and PQ-curves.
* All nodes can handle `ScheduleConstraint`s for providing hard or soft bounds on production/stored volume.
* `Hydroreservoir` nodes:
  * `Storage` nodes that do not require a large amount of input.
  * Utilize water volumes as stored energy.
* `HydroGate` nodes:
  * Can server as a spillover from a reservoir to another.
  * Can still provide a limited capacity and fixed OPEX for maintaining them.
* `HydroGenerator` nodes:
  * Connects multiple reservoirs.
  * Can take in water from multiple reservoirs.
  * Utilize concave PQ-curves for the calculation of power generation.
* `HydroPump` nodes:
  * Can pump water to a higher level.
  * Utilizes convex PQ-curves for the calculation of power requirement for pumping.

## Version 0.6.2 (2024-10-16)

* Minor updates on docstrings and descriptions.
* Adjusted to [`EnergyModelsBase` v0.8.1](https://github.com/EnergyModelsX/EnergyModelsBase.jl/releases/tag/v0.8.1).
* Introduced abstract supertype `AbstractNonDisRES` for `NonDisRES` to allow for other implementations that use as well the variable `curtailment`.

## Version 0.6.1 (2024-09-03)

* Dependency increase for `EnergyModelsBase` as the changes do not directly affect `EnergyModelsCO2`.
* Updated the documentation using the new structure released by `EnergyModelsCO2`.
* Included the package `DocumenterInterLinks` for crossreferences to `EnergyModelsBase`.
* Use dev version of EMRP for examples when running as part of tests, similar to [PR #33 of EMB](https://github.com/EnergyModelsX/EnergyModelsBase.jl/pull/33).

## Version 0.6.0 (2024-05-28)

* Adjusted to changes introduced in `EnergyModelsBase` v0.7.
* Remove legacy constructor for `RegHydroStor` and provide a warning for it.
* Added constructors for `HydroStor` not requiring any longer specifying an input dictionary.

## Version 0.5.6 (2024-05-09)

* Provided a contribution section in the documentation.
* Fixed a link in the documentation for the examples.

## Version 0.5.5 (2024-03-21)

* Minor changes to the checks to be consistent with `EnergyModelsBase` v0.6.7.

## Version 0.5.4 (2024-03-04)

### Examples

* Fixed a bug when running the examples from a non-cloned version of `EnergyModelsRenewableProducers`.
* This was achieved through a separate Project.toml in the examples.

### NonDIsRes node

* Moved the capacity constraints through the profile to the function `EMB.constraints_capacity(n::NonDisRES, ...)`, and hence, removed the function `EMB.create_node(n::NonDisRES, ...)`.

### Minor updates

* Added some checks and tests to the checks.
* Restructured the test folder.

## Version 0.5.3 (2024-01-30)

* Updated the restrictions on the fields of individual types to be consistent.
* Added option to not include the field `data` for the individual introduced `Node`s.

## Version 0.5.2 (2024-01-19)

* Updated the documenation to be in line with the updated done in `EnergyModelsBsae`.
* Moved `RegHydroStor` to a new file, `legacy_constructors.jl` to highlight that a user should use the new types, namely `HydroStor` and `PumpedHydroStor`.

## Version 0.5.1 (2024-01-17)

* Update the method `constraints_level` to match the signature updates for these methods in `EnergyModelsBase`. This includes renaming `constraints_level` to `constraints_level_sp`.
* Moved the function to `EMB.constraints_level_sp` to avoid problems.

## Version 0.5.0 (2023-12-18)

### Adjustment to release in EMB 0.6.0

* Adjusted the code for the new release.
* Implementation of support for `RepresentativePeriods` for `HydroStorage` nodes.

## Version 0.4.2 (2023-09-01)

### Create a variable :spill for hydro storage node

* This variable enables hydro storage nodes to spill water from the reservoir without producing energy.

## Version 0.4.1 (2023-08-31)

### Split the hydro storage node into to separate nodes

* Split `RegHydroStor` into to types `PumpedHydroStor` and `HydroStor`. Both are subtypes
 of the new abstract type `HydroStorage <: EMB.Storage`.
* Fix: variational OPEX for `HydroStor` now depends on `flow_out` instead of
 `flow_in`. The new type `PumpedHydroStor` has a separate parameter for variational OPEX
 for the pumps, which depends on `flow_in`.

## Version 0.4.0 (2023-06-06)

### Switch to TimeStruct

* Switched the time structure representation to [`TimeStruct`](https://github.com/sintefore/TimeStruct.jl).
* `TimeStruct` is implemented with only the basis features that were available in `TimeStructures`. This implies that neither operational nor strategic uncertainty is included in the model.

Version 0.3.0 (2023-05-30)

* Adjustment to changes in `EnergyModelsBase` v0.4.0 related to extra input data.

## Version 0.2.2 (2023-05-15)

* Adjustment to changes in `EnergyModelsBase` v 0.3.3 related to the calls for the constraint functions.

## Version 0.2.1 (2023-02-03)

* Take the examples out to the folder `examples`.

## Version 0.2.0 (2023-02-03)

### Adjustmends to updates in EnergyModelsBase

Adjustment to version 0.3.0, namely:

* Changed type (`Node`) calls in tests to be consistent with version 0.3.0.
* Removal of the type `GlobalData` and replacement with fields in the type `OperationalModel` in all tests.
* Changed type structure to be consistent with EMB version 0.3.0.
* Substitution of certain constraints in `create_node` through functions which utilize dispatching on `node` types.
* Changed the input to the function `variables_node`.

## Version 0.1.3 (2022-12-12)

### Internal release

* Renamed to follow common prefix naming scheme.
* Update README.

## Version 0.1.2 (2022-12-02)

* Minor test fixes in preparation of internal release.

## Version 0.1.1 (2021-09-07)

### Changes in naming

* Major changes in both variable and parameter naming, check the commit message for an overview.
* Change of structure in composite type "RegHydroStor".

## Version 0.1.0 (2021-08-23)

* Initial version with inclusion of nodes for:
  * nondispatchable renewable energy sources (NonDisRES) and
  * regulated hydro generation (RegHydroStor, can be used for pumped hydro storage).

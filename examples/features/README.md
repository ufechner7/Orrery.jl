# One example for each feature

Each file is short, stands on its own, and prints its result. Choose one from a menu at the Julia prompt:

```julia
using Embody
include(joinpath(pkgdir(Embody), "examples", "menu.jl"))
```

If you started Julia with `bin/run_julia`, type `menu()` instead. After an example, its variables are in the module
`example`, for instance `example.out`, and the menu offers to show the block diagram in the editor. The menu also has
the larger examples named below the table.

Or run one directly:

```julia
using Embody
include(joinpath(pkgdir(Embody), "examples", "features", "04_trim.jl"))
```

At the prompt, most also open a window with plots. From a terminal, `julia 04_trim.jl` only prints.

| Example | Shows |
|---|---|
| [01_first_model.jl](01_first_model.jl) | Build a model, run it, save the model and the results |
| [02_plot_and_measure.jl](02_plot_and_measure.jl) | Signal names, plots, overshoot, statistics, spectrum, comparing two runs |
| [03_solvers.jl](03_solvers.jl) | Variable step, stiff and fixed step solvers |
| [04_trim.jl](04_trim.jl) | **Trim:** the thrust that holds an aircraft at 60 m/s |
| [05_linearise.jl](05_linearise.jl) | **Linearise:** a pendulum hanging down and standing up |
| [06_bode.jl](06_bode.jl) | **Bode:** frequency response, gain and phase margins |
| [07_step_response.jl](07_step_response.jl) | Step response of a linear model for several gains |
| [08_pid_control.jl](08_pid_control.jl) | PID with a limited output and anti-windup |
| [09_sampled_control.jl](09_sampled_control.jl) | A digital controller with two sample times |
| [10_own_calculations.jl](10_own_calculations.jl) | Formulas, tables of data and Julia functions |
| [11_subsystems_and_tags.jl](11_subsystems_and_tags.jl) | Subsystems, Goto and From |
| [12_enabled_and_triggered.jl](12_enabled_and_triggered.jl) | Subsystems that run only some of the time |
| [13_reusable_model.jl](13_reusable_model.jl) | One model file used twice with different values |
| [14_input_data.jl](14_input_data.jl) | Drive a model with recorded data |
| [15_new_block.jl](15_new_block.jl) | Write a new type of block |
| [16_parameter_study.jl](16_parameter_study.jl) | Run a model file with several values |
| [17_generate_c.jl](17_generate_c.jl) | **C code** from a controller |
| [18_sil_test.jl](18_sil_test.jl) | **SIL:** test the C code in the loop. Needs a C compiler |
| [19_stop_and_continue.jl](19_stop_and_continue.jl) | Stop a run, save its state, and go on later |
| [20_expressions_and_air.jl](20_expressions_and_air.jl) | Calculations in settings, the atmosphere and gravity |
| [21_real_time.jl](21_real_time.jl) | Run in **real time** and exchange data with another program |
| [22_external_simulator.jl](22_external_simulator.jl) | Use a simulator with its own solver as a block |
| [23_tune.jl](23_tune.jl) | **Tune** the gains of a controller to meet goals. Needs two more packages |

Processor-in-the-loop (PIL) tests, on a real board, are not possible yet.

For larger models, see [aircraft_trim.jl](../aircraft_trim.jl), [six_dof_aircraft.jl](../six_dof_aircraft.jl),
[lorenz.jl](../lorenz.jl), or the **Examples** list in the editor. [park_kite.jl](../kite/park_kite.jl) flies a kite of
another package, SingleLineKites.jl.

# Embody

[![Tests](https://github.com/aryanptel/Embody.jl/actions/workflows/CI.yml/badge.svg?branch=main)](https://github.com/aryanptel/Embody.jl/actions/workflows/CI.yml)
[![Documentation](https://img.shields.io/badge/docs-dev-blue.svg)](https://aryanptel.github.io/Embody.jl/dev/)
[![Licence: MIT](https://img.shields.io/badge/licence-MIT-green.svg)](LICENSE)
[![Aqua QA](https://raw.githubusercontent.com/JuliaTesting/Aqua.jl/master/badge.svg)](https://github.com/JuliaTesting/Aqua.jl)

Embody is a Model-Based Design tool for modelling dynamic systems and designing controllers, written in Julia. Systems can be
constructed as block diagrams in the graphical user interface or through scripts. The models are saved as TOML files, which can be used
directly for simulation. In addition, eMBoDy offers built-in functionality for finding steady-state operating points, linearising
models, and tuning and optimising controller gains. The tool also offers C code generation for sampled controllers. The models can be
integrated with a wide range of Julia packages for optimisation, control and analysis.

Today, eMBoDy focuses on control engineering and flight dynamics, and it suits other dynamic systems as well. The vision for this tool
goes beyond these fields: future versions will encompass the modelling of other physical systems.

https://github.com/user-attachments/assets/bd40aacd-8dd9-4a71-8ed3-7532f2f2788d

![The editor, with a motor speed controller and a plot of its result](docs/images/editor.jpg)

## Capabilities

- **Modelling.** Continuous and sampled blocks can be combined in one model, with support for vector signals, subsystems and references
  to other models.
- **Simulation.** Variable-step, stiff and fixed-step solvers are available. The solvers locate the exact time at which a signal switches.
- **Analysis.** Built-in functionality for trim, linearisation, Bode plots and step responses.
- **Controller tuning.** Controller gains tuning using NOMAD.jl to meet design requirements.
- **C code generation.** C code generation capability, SIL/PIL verification tool.
- **Real-time simulation.** Models can be simulated in real time, with links to FlightGear, ArduPilot and other programs over UDP.

Embody can be used through the graphical editor, through scripts, or through a combination of both. The editor opens in its own window
from the Julia prompt. All of its functionality is also available as Julia functions, which suits scripts, automated tests and studies
with many simulation runs.

## Install

Embody requires [Julia](https://julialang.org/downloads/) 1.10 or later. It can be installed from the Julia prompt:

```julia
using Pkg
Pkg.add(url = "https://github.com/aryanptel/Embody.jl")
```

The first installation takes several minutes and requires about 1 GB of disk space.

## Getting started with the editor

The editor is opened from the Julia prompt:

```julia
using Embody
open_editor()
```

Select **Examples → digital motor control** and press **Run**. The model consists of a DC motor and a digital controller with a sample
time of 10 ms. The controller brings the motor to a speed of 100 rad/s. At 1 second, a load is applied to the motor, and the controller
restores the speed. The `motor` and `controller` subsystems can be opened with a double-click. The gains `Kp` and `Ki` can be changed in
the panel on the right, and their effect can be observed by running the model again.

The editor shares its variables with the Julia prompt. Variables defined at the prompt can be used in any block, and the results of a
simulation are available in the variable `out`:

```julia
out.time
out["speed.in"]         # the signal shown by the scope named "speed"
```

The [Getting started](docs/guide/gettingStarted.md) guide describes how to construct a model from an empty diagram.

## Getting started with scripts

The same functionality is available through scripts. The following model applies a step at 1 second to an integrator, which produces a
ramp:

```julia
using Embody

model = Model("ramp")
add!(model, "step", Step(time = 1))
add!(model, "x", Integrator())
connect!(model, "step.out" => "x.in")

result = simulate(model; stop = 5)
result["x.out"][end]                    # 4.0

open_editor(model)                      # the same model as a diagram
save_model("ramp.toml", model)          # a readable text file, suited to version control
```

## Extending the library

The block library can be extended in four ways:

- **Mathematical expressions.** A `Formula` block evaluates a single expression, such as `0.5 * rho * V^2 * S`.
- **Julia functions.** A `JuliaFunction` block calls a function written in Julia, for longer calculations.
- **Reusable models.** A model saved as a file can be used in other models through a `ModelReference` block.
- **New block types.** Blocks with their own states can be defined in Julia, as shown in
  [15_new_block.jl](examples/features/15_new_block.jl).

## Block library

| Group | Blocks |
|---|---|
| Sources | `Constant`, `Step`, `Sine`, `SignalGenerator`, `Noise`, `Clock` |
| Maths | `Gain`, `Sum`, `Product`, `Abs`, `Sqrt`, `Trigonometry`, `MathFunction`, `MinMax`, `DotProduct`, `CrossProduct` |
| Control | `PID` (continuous or sampled, with limits and anti-windup) |
| Limits and logic | `Saturation`, `RateLimiter`, `DeadZone`, `Switch`, `Compare`, `Logic`, `Quantiser`, `Relay`, `Backlash` |
| Tables | `Lookup1D`, `Lookup2D` |
| Dynamics | `Integrator`, `Derivative`, `TransferFunction`, `StateSpace`, `LowPassFilter`, `TimeDelay` |
| Sampled | `ZeroOrderHold`, `UnitDelay`, `DiscreteIntegrator`, `DiscreteTransferFunction`, `DiscreteStateSpace` |
| Routing | `Mux`, `Demux`, `Selector`, `BusCreator`, `BusSelector`, `Goto`, `From` |
| Subsystems | `Subsystem` (always running, enabled or triggered), `ModelReference`, `Inport`, `Outport` |
| Viewing | `Scope`, `ToWorkspace` |
| Flight | `Atmosphere`, `Gravity`, `FlightGear`, `FlightGearControls`, `ArduPilot` |
| Live | `Keyboard`, `Joystick`, `UDPSend`, `UDPReceive` |
| User-defined | `Formula`, `JuliaFunction` |

## Documentation

- [User guide](docs/guide.md): construction, simulation and analysis of models, from a first control loop to C code generation
- [Examples](examples/features/README.md): a short script for each feature, and a menu to run them
- [Block reference](docs/blocks.md): the ports and settings of every block
- Design notes on the internal structure of the tool: [engine](docs/design/001-engine.md), [editor](docs/design/002-editor.md),
  [C code](docs/design/003-c-code.md), [real time and links](docs/design/004-live.md)

For users familiar with MATLAB, the guide provides a [table of equivalent commands](docs/guide/analysis.md#for-matlab-users).

## Status and limitations

Embody is at an early stage of development, and names and settings may change in future versions. The current version has the following
limitations:

- Algebraic loops are detected and reported, but not solved. The error message names the blocks in the loop.
- The `tune` function evaluates stability and margins at one operating point, and does not support models with several sample times.
- C code generation is supported for sampled controllers only.
- The automated tests run on Windows and Linux, but not on macOS. They cover only a small part of the editor's user interface.
- Embody is intended for research, teaching and early design. It is not certified for the development of flight software, and its results
  should be verified before use.

The planned developments include more complete aircraft models (propulsion, actuators, sensors and wind), autopilots, Monte Carlo studies,
and an example of the generated C code running on a board.

## Contributing

Bug reports, questions and suggestions are welcome as [issues](https://github.com/aryanptel/Embody.jl/issues). To set up a development
environment, clone the repository and run the following commands in its folder:

```
julia --project=. -e "using Pkg; Pkg.instantiate()"
julia --project=. -e "using Pkg; Pkg.test()"
```

The scripts `bin/install` and `bin/run_julia` perform the same steps with tested package versions, for Julia 1.13 and 1.14. They require
Bash, and their options are described by `--help`.

The following conventions apply to the code:

- The user interface of the editor is written in plain JavaScript, in the folder `editor/`. Changes take effect when the window is
  reloaded.
- After a change to the settings of a block, the block reference is updated with `julia --project=. docs/make_blocks.jl`.
- The code is formatted with JuliaFormatter: `using JuliaFormatter; format(".")`.
- Variables are written in camelCase, types in CamelCase, and functions and options in lower case with `_`. Inside the code, variables
  that hold a physical quantity end in their unit, such as `altitude_m` or `speed_mps`. Options, ports and settings have plain names, and
  their help text states the unit.

## Author and licence

Embody is developed by [Aryan Patel](https://aryanptel.github.io/) and released under the [MIT licence](LICENSE).

It is an independent project and is not affiliated with or endorsed by MathWorks. MATLAB and Simulink® are registered trademarks of
The MathWorks, Inc.

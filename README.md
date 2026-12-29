# SimulationLink

[![Tests](https://github.com/aryanptel/SimulationLink.jl/actions/workflows/CI.yml/badge.svg?branch=main)](https://github.com/aryanptel/SimulationLink.jl/actions/workflows/CI.yml)
[![Documentation](https://img.shields.io/badge/docs-dev-blue.svg)](https://aryanptel.github.io/SimulationLink.jl/dev/)
[![Licence: MIT](https://img.shields.io/badge/licence-MIT-green.svg)](LICENSE)
[![Aqua QA](https://raw.githubusercontent.com/JuliaTesting/Aqua.jl/master/badge.svg)](https://github.com/JuliaTesting/Aqua.jl)

SimulationLink is a block-diagram simulator for control systems and flight dynamics, written in Julia. Draw a model
in the graphical editor or build it in a script, then simulate it, trim it, linearise it, and generate C code for
its controller.

https://github.com/user-attachments/assets/3e8debde-e612-40c1-a052-c89047886f3e

![The editor, with a motor speed controller and a plot of its result](docs/images/editor.jpg)

## Features

- Continuous and sampled blocks in one model, with vector signals, subsystems and models that use other models
- Variable-step, stiff and fixed-step solvers, which stop exactly where a signal switches
- Trim, linearisation, Bode plots and step responses
- C code from sampled controllers, and a software-in-the-loop (SIL) test that compares it with the model
- Real-time runs with a keyboard or joystick, and links to FlightGear, ArduPilot and other programs over UDP
- A six degree of freedom aircraft, built from basic blocks, as an example

It is a Julia package: the editor opens from the Julia prompt, and everything it does is also available in code.

## Install

You need [Julia](https://julialang.org/downloads/) 1.10 or later. At the Julia prompt:

```julia
using Pkg
Pkg.add(url = "https://github.com/aryanptel/SimulationLink.jl")
```

The first installation takes several minutes and about 1 GB of disk space.

## A first run in the editor

```julia
using SimulationLink
open_editor()
```

Pick **Examples → digital motor control** and press **Run**. A controller that samples every 10 ms brings a DC motor to
100 rad/s. A load at 1 second slows the motor down, and the controller recovers. Double-click `motor` and `controller` to
look inside, change `Kp` or `Ki` in the panel on the right, and run it again.

The editor shares its variables with the Julia prompt. A block can use any variable you define there, and after a run
`out` holds the results:

```julia
out.time
out["speed.in"]         # the signal shown by the scope named "speed"
```

The [user guide](docs/guide.md#your-first-model) builds a control loop from an empty diagram, step by step.

## The same in code

A step at 1 second, fed into an integrator, gives a ramp:

```julia
using SimulationLink

model = Model("ramp")
add!(model, "step", Step(time = 1))
add!(model, "x", Integrator())
connect!(model, "step.out" => "x.in")

result = simulate(model; stop = 5)
result["x.out"][end]                    # 4.0

open_editor(model)                      # the same model as a diagram
save_model("ramp.toml", model)          # a readable text file, which works well with Git
```

## Adding your own models

- For one line of maths, use a `Formula` block, such as `0.5 * rho * V^2 * S`.
- For a longer calculation, write a Julia function and name it in a `JuliaFunction` block.
- To reuse a diagram, save it to a file and use that file in a `ModelReference` block.
- For a block with its own states, define a new block type. [15_new_block.jl](examples/features/15_new_block.jl) shows how.

## Blocks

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
| Your own | `Formula`, `JuliaFunction` |

## Documentation

- [User guide](docs/guide.md): the editor, solvers, plotting, trimming, C code, and a table of MATLAB equivalents
- [Examples](examples/features/README.md): one short script for each feature, and a menu to run them
- [Block reference](docs/blocks.md): the ports and settings of every block
- Design notes: [engine](docs/design/001-engine.md), [editor](docs/design/002-editor.md),
  [C code](docs/design/003-c-code.md), [real time and links](docs/design/004-live.md)

## Limits

This is an early version, and names and settings may still change. Algebraic loops are reported, not solved. The tests
run on Windows and Linux, not on macOS, and do not cover the editor's page in the browser.

SimulationLink is meant for research, teaching and early design. It is not certified for producing flight software, so
check its results before you rely on them.

Planned next: more complete aircraft models (propulsion, actuators, sensors, wind), autopilots, Monte Carlo studies, and
an example of the C code on a board.

## Contributing

Bug reports and ideas are welcome as [issues](https://github.com/aryanptel/SimulationLink.jl/issues). To work on the code,
clone the repository and run in its folder:

```
julia --project=. -e "using Pkg; Pkg.instantiate()"
julia --project=. -e "using Pkg; Pkg.test()"
```

- The editor's page is plain JavaScript in `editor/`. Change a file and reload the window.
- After changing the settings of a block, run `julia --project=. docs/make_blocks.jl` to update the block reference.
- Format the code with JuliaFormatter: `using JuliaFormatter; format(".")`.
- Variables are in camelCase, types in CamelCase, and functions and options in lower case with `_`. Inside the code, a
  variable that holds a physical quantity ends in its unit, such as `altitude_m` or `speed_mps`. Options, ports and
  settings have plain names, with the unit in their help.

## Author and licence

SimulationLink is made by [Aryan Patel](https://aryanptel.github.io/) and has the [MIT licence](LICENSE).

It is an independent project, not connected with or endorsed by MathWorks. MATLAB and Simulink® are registered
trademarks of The MathWorks, Inc.

# SimulationLink

[![Tests](https://github.com/aryanptel/SimulationLink.jl/actions/workflows/CI.yml/badge.svg?branch=main)](https://github.com/aryanptel/SimulationLink.jl/actions/workflows/CI.yml)
[![Documentation](https://img.shields.io/badge/docs-dev-blue.svg)](https://aryanptel.github.io/SimulationLink.jl/dev/)
[![Licence: MIT](https://img.shields.io/badge/licence-MIT-green.svg)](LICENSE)
[![Aqua QA](https://raw.githubusercontent.com/JuliaTesting/Aqua.jl/master/badge.svg)](https://github.com/JuliaTesting/Aqua.jl)

An open source block-diagram modelling and simulation tool in Julia, aimed at
aerospace control systems and flight dynamics.

**Status:** early development, and the interface may change. Models, continuous or sampled
at fixed rates, can be built in the graphical editor or in Julia code, simulated, trimmed and
linearised. A six degree of freedom aircraft is included as an example.

https://github.com/user-attachments/assets/3e8debde-e612-40c1-a052-c89047886f3e

![The editor, with a motor speed controller and a plot of its result](docs/images/editor.jpg)

SimulationLink is an independent project, not connected with or endorsed by MathWorks.

## Install

You need [Julia](https://julialang.org/downloads/) 1.10 or later. At the Julia prompt:

```julia
using Pkg
Pkg.add(url = "https://github.com/aryanptel/SimulationLink.jl")
```

The first time takes several minutes, while Julia downloads and compiles packages. They need
about 1 GB of disk space. To get a newer version later, use `Pkg.update("SimulationLink")`.

## The editor

```julia
using SimulationLink
open_editor()
```

This opens the editor in its own window, using Edge or Chrome if installed and
your default browser otherwise. Pick **Examples → motor speed** and press **Run**.
Use `open_editor("my_model.toml")` to work on a file of your own, or `open_editor(model)` on a model
made in code.
The [user guide](docs/guide.md#your-first-model) builds a first model step by step.

**Examples → digital motor control** is a fuller demo: a DC motor driven by a
controller that samples every 10 ms, with a 24 V limit. The motor speeds up to
100 rad/s, and a load at 1 second slows it until the controller recovers. Double-click
`motor` and `controller` to look inside, and try other values of `Kp`, `Ki` and `Ts`.

The editor and the Julia prompt share one workspace, like the Simulink® and MATLAB environments:

```julia
Kp = 3                  # type Kp in a block to use it; run again after changing it
out.time                # after a run, `out` holds the results
out["speed.in"]         # the signal shown by the scope named "speed"
```

A variable stored in the model wins over one of the same name in the workspace. Store
the values a model needs in the model if others should be able to run it.

Everything stays on your computer. Models are saved as readable TOML files, which
also work from Julia. This runs an example that comes with the package:

```julia
examples = joinpath(pkgdir(SimulationLink), "examples")
result = simulate(load_model(joinpath(examples, "motor_speed.toml")); stop = 5)
```

## Example in code

A step that switches on at 1 second, fed into an integrator, gives a ramp:

```julia
using SimulationLink

model = Model("ramp")
add!(model, "step", Step(time = 1))
add!(model, "x", Integrator())
add!(model, "scope", Scope())
connect!(model, "step.out" => "x.in")
connect!(model, "x.out" => "scope.in")

result = simulate(model; stop = 5)
result.time          # times in seconds
result["scope.in"]   # the ramp, ending at 4.0
```

## Blocks

| Group | Blocks |
|---|---|
| Sources | `Constant`, `Step`, `Sine`, `SignalGenerator`, `Noise`, `Clock` |
| Maths | `Gain`, `Sum`, `Product`, `Abs`, `Sqrt`, `Trigonometry`, `MathFunction`, `MinMax`, `DotProduct`, `CrossProduct` |
| Control | `PID` (continuous or sampled, with limits and anti-windup) |
| Limits and logic | `Saturation`, `RateLimiter`, `DeadZone`, `Switch`, `Compare`, `Logic`, `Quantiser`, `Relay`, `Backlash` |
| Tables | `Lookup1D`, `Lookup2D` |
| Dynamics | `Integrator` (with limits and reset), `Derivative`, `TransferFunction`, `StateSpace`, `LowPassFilter`, `TimeDelay` |
| Sampled | `ZeroOrderHold`, `UnitDelay`, `DiscreteIntegrator`, `DiscreteTransferFunction`, `DiscreteStateSpace` |
| Routing | `Mux`, `Demux`, `Selector`, `BusCreator`, `BusSelector`, `Goto`, `From` |
| Subsystems | `Subsystem` (always running, enabled or triggered), `ModelReference`, `Inport`, `Outport` |
| Viewing | `Scope`, `ToWorkspace` |
| Flight | `Atmosphere`, `Gravity`, `FlightGear`, `FlightGearControls`, `ArduPilot` |
| Live | `Keyboard`, `Joystick`, `UDPSend`, `UDPReceive` |
| Your own | `Formula`, `JuliaFunction` |

The [block reference](docs/blocks.md) lists the ports and settings of each.

## Documentation

- **[User guide](docs/guide.md):** your first model, the editor, subsystems, plotting and measuring,
  solvers, real time, FlightGear and ArduPilot, trimming and linearising, scripts, C code, a table of MATLAB equivalents, and what to do when something goes wrong
- **[Examples](examples/features/README.md):** one short script for each feature, such as trim, Bode, C code and SIL
- **[Block reference](docs/blocks.md):** every block with its ports and settings
- **Help in Julia:** type `?` and a name, such as `?simulate`
- **Design notes**, for people who work on the package: [the engine](docs/design/001-engine.md),
  [the editor](docs/design/002-editor.md), [C code](docs/design/003-c-code.md) and
  [real time and links](docs/design/004-live.md)

## Roadmap

1. **Engine:** blocks, vector signals, continuous and sampled systems
2. **Flight dynamics:** an aircraft built from basic blocks that you can fly in real time, atmosphere and gravity are done
3. **Aircraft model:** aerodynamics, propulsion, actuators, sensors, wind
4. **Control design:** trim, linearisation, Bode and step plots are done; autopilots and Monte Carlo to come
5. **C code:** done for sampled controllers, with several rates, switched subsystems and software-in-the-loop (SIL) tests; an example on a board to come
6. **Graphical editor:** first version done, with plots, measurements and comparison of runs, and scopes that move during a run

## Development

Download the repository with git. From its folder, set up its packages once with
`julia --project=. -e "using Pkg; Pkg.instantiate()"`. Then open the editor with
`julia --project=. -i -e "using SimulationLink; open_editor()"`, and run the tests with:

```
julia --project=. -e "using Pkg; Pkg.test()"
```

The editor's page is plain JavaScript in `editor/`, with nothing to build: change a
file and reload the window.

After changing a block's settings, update the block reference with
`julia --project=. docs/make_blocks.jl`. A test checks that it is current.

Names in the code: variables are in camelCase, such as `stateCount`. Types are in CamelCase, such as `StateSpace`, and
functions and their options in lower case with `_`, such as `save_csv` and `on_value`, as is usual in Julia. `x`, `z`, `u`, `y`
and `t` always mean continuous states, sampled states, inputs, outputs and time.

A variable that holds a physical quantity ends in `_` and its unit in lower case, such as `altitude_m`, `speed_mps`,
`angle_rad` or `frequency_radps`. This is for names inside the code and the example scripts. Options, block settings, ports, the fields
of results and the contents of model files have plain names, such as `stop` and `period`, with the unit in their help.
`t`, `time` and lists of times are always in seconds.

The code is formatted with JuliaFormatter, whose settings are in `.JuliaFormatter.toml`:
`using JuliaFormatter; format(".")`. The documentation website is built by
[docs/make.jl](docs/make.jl).

## Safety

SimulationLink is intended for research, education and early design. It is not
certified or qualified for producing flight software.

## Author

Made by **Aryan Patel**: [aryanptel.github.io](https://aryanptel.github.io/)

## Use of AI

Much of the code, tests and documentation of this package was written with the help of an AI
assistant, Claude by Anthropic. Aryan Patel decided what to build and directed the work. **The code has
not yet been reviewed by a person.** The results are checked by automatic tests, many of them against
known solutions, but check them yourself before you rely on them. If you find a mistake, please
[open an issue](https://github.com/aryanptel/SimulationLink.jl/issues).

## Licence

MIT. See [LICENSE](LICENSE).

MATLAB and Simulink are registered trademarks of The MathWorks, Inc.

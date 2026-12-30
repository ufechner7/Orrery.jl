# User guide

Embody models a dynamic system as a block diagram. Each block does one thing, such as adding two signals or
integrating a rate, and the wires carry signals from one block to the next. From the finished diagram you can run a
simulation, find a steady operating point, derive a linear model, tune a controller, and generate C code for it.

You can draw the diagram in the graphical editor or build it in Julia code. Both work on the same models and the
same files, so you can change between them at any time.

If you are new to Embody, read the first chapter and build its model. After that, each chapter stands on its own.

| Chapter | What it covers |
|---|---|
| [Getting started](guide/gettingStarted.md) | Your first control loop, in the editor and in code |
| [The editor](guide/editor.md) | Drawing diagrams, variables, signal names, plots and measurements |
| [Building models](guide/models.md) | Models in code, your own calculations, vectors and buses, subsystems, sampled systems |
| [Running simulations](guide/simulation.md) | Solvers, results, plots, saved states and many runs in parallel |
| [Analysis and control design](guide/analysis.md) | Trim, linear models, Bode plots, tuning of gains, and a table for MATLAB users |
| [Real time and links](guide/realTime.md) | Flying a model by keyboard or joystick, FlightGear, ArduPilot and UDP |
| [C code](guide/cCode.md) | C code from a sampled controller, and the test that compares it with the model |
| [Troubleshooting](guide/troubleshooting.md) | What common messages mean, and what to do |

For installation, see the [README](../README.md#install). The [block reference](blocks.md) lists the ports and settings of
every block. At the Julia prompt, `?` before a name shows its help, such as `?simulate` or `?PID`.

## Examples

There are two sets of examples.

- [Short scripts](../examples/features/README.md) show one feature each, such as trim, Bode plots or C code.
- The **Examples** list in the editor has larger models:

| Example | Shows |
|---|---|
| feedback loop | A small control loop to start with |
| motor speed | A motor with a continuous PI controller and a voltage limit |
| digital motor control | A DC motor with a controller that samples every 10 ms and a 24 V limit. It uses subsystems, and variables such as `Kp`, `Ki` and `Ts` |
| autopilot modes | Enabled and triggered subsystems, and an aircraft from a file of its own |
| aircraft trim harness | A model prepared for trimming and linearising, used by [aircraft_trim.jl](../examples/aircraft_trim.jl) |
| six dof aircraft | A six degree of freedom aircraft built from basic blocks, used by [six_dof_aircraft.jl](../examples/six_dof_aircraft.jl) |
| fly aircraft | The same aircraft in real time, flown with the keyboard, and shown in FlightGear if it is running |

The editor does not save changes to an example. Use **Save as** to keep a copy. A copy of the autopilot example also
needs the file `parts/pitch_dynamics.toml` in a folder beside it.

MATLAB and Simulink are registered trademarks of The MathWorks, Inc.

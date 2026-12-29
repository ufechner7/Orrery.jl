# User guide

How to build, simulate and analyse models with SimulationLink. For installation, see the
[README](../README.md#install). For every block with its ports and settings, see the
[block reference](blocks.md).

- [Your first model](#your-first-model)
- [Working in the editor](#working-in-the-editor)
- [Variables and the Julia workspace](#variables-and-the-julia-workspace)
- [Models in Julia code](#models-in-julia-code)
- [Your own calculations](#your-own-calculations)
- [Vectors, matrices and buses](#vectors-matrices-and-buses)
- [Subsystems](#subsystems)
- [Sampled systems](#sampled-systems)
- [Keeping signals](#keeping-signals)
- [Plotting and measuring](#plotting-and-measuring)
- [Choosing a solver](#choosing-a-solver)
- [Stopping, saving and going on](#stopping-saving-and-going-on)
- [Flying the model in real time](#flying-the-model-in-real-time)
- [Trim and linearise](#trim-and-linearise)
- [Working from a script, as with Simulink® models](#working-from-a-script-as-with-simulink-models)
- [C code for a flight computer](#c-code-for-a-flight-computer)
- [Examples](#examples)
- [When something goes wrong](#when-something-goes-wrong)

## Your first model

This builds a control loop: a PID controller that makes a slow system follow a step.

1. At the Julia prompt, open the editor on a new file. It is created when you first save.

   ```julia
   using SimulationLink
   open_editor("first_loop.toml")
   ```

2. Drag these blocks from the library on the left onto the canvas, from left to right:
   `Step`, `Sum`, `PID`, `TransferFunction` and `Scope`. Typing in the search box finds a block.
3. Click the `Sum` and set **List of signs** to `+-` in the panel on the right, so that it subtracts
   its second input.
4. Drag from port to port to connect them: `Step` to the first input of `Sum`, `Sum` to `PID`, `PID` to
   `TransferFunction`, and `TransferFunction` to `Scope`. For the feedback, also connect
   the output of `TransferFunction` to the second input of `Sum`, which is below the circle.
5. Click the `PID` and set **Proportional gain** to `4`.
6. Press **Run**. A scope window opens. The output rises after 1 second, but only to 0.8: a proportional
   controller alone leaves an error.
7. Set **Integral gain** to `3` and run again. Now the output reaches 1.
8. Press **Ctrl+S** to save.

## Working in the editor

The window opens filling the screen. Press F11 to hide the taskbar and the title bar too, and again to come back.

Problems are listed under the diagram as you work. Click one to see the block it is about. The
model runs once there are none.

| To | Do |
|---|---|
| Add a block | Drag it from the library, or click it there |
| Connect | Drag from port to port. An output can feed many inputs, but an input has one source |
| Name a signal | Double-click its wire and type, or click the wire and use the panel. An empty name takes it away |
| Change settings | Click a block and use the panel on the right, or double-click the block |
| Hide a side panel | Click the narrow bar beside it, and again to bring it back |
| See signals | Connect them to a `Scope`, run, and double-click the scope. Or press **Plot signals** to choose any signal |
| Add a signal to a scope | Drag a wire onto the scope. It gets another input if all are taken |
| Select several blocks | Shift+click, or drag around them |
| Move the view, zoom | Right-drag, mouse wheel |
| Fit the model in the window | Space |
| Flip a block | F |
| Group blocks into a subsystem | Ctrl+G |
| Go into a subsystem, and out | Double-click, Esc |
| Copy, paste, duplicate | Ctrl+C, Ctrl+V, Ctrl+D |
| Undo, redo | Ctrl+Z, Ctrl+Y |
| Run | Ctrl+Enter |
| Open, save, save as | Ctrl+O, Ctrl+S, Ctrl+Shift+S |

Write a vector as `[1, 2, 3]` and a matrix as `[1, 2; 3, 4]`. A setting can also be the name of a variable, or a
calculation such as `2*pi*f` or `[wn^2, 2*zeta*wn; 0, 1]`. It can use arithmetic and functions such as `sqrt`, `sin`
and `max`, but no other Julia code, so a model from somebody else cannot do harm when you open it. Every signal has a size, one number unless you set another one on the block,
and connected ports must have the same size.

## Variables and the Julia workspace

Type the name of a variable in any setting, such as `Kp`. It is looked for in this order:

1. the **model variables**, in the panel on the right when nothing is selected. They are saved in the file;
2. the variables you have defined at the Julia prompt.

```julia
Kp = 3                  # type Kp in a block to use it; run again after changing it
out.time                # after a run, `out` holds the results
out["scope.in"]         # the signal shown by the scope named "scope"
```

Store the values a model needs in the model if others should be able to run it. Each run
replaces `out`, so copy it to another name to compare two runs.

## Models in Julia code

Everything the editor does is also available in code, and both use the same files.

```julia
model = Model("ramp")
add!(model, "step", Step(time = 1))
add!(model, "x", Integrator())
add!(model, "scope", Scope())
connect!(model, "step.out" => "x.in")
connect!(model, "x.out" => "scope.in")

result = simulate(model; stop = 5)
result["scope.in"][end]                 # 4.0
save_model("ramp.toml", model)
```

### A model of the workspace in the editor

`open_editor(model)` shows a model that you made in code. There is no need to save it first:

```julia
open_editor(model)
```

As in the Simulink editor, the window shows the model itself, not a copy:

- A change in the window changes `model`, so `simulate(model; stop = 5)` at the prompt uses it straight away.
- A change to `model` at the prompt, such as `add!(model, "k", Gain(2))`, appears in the window within about a second. **Undo** takes it back.
- While something in the window is wrong, such as a variable that does not exist, `model` stays as it was before. The bar at the bottom says so.
- Closing the window keeps `model`, with the positions of the blocks. To keep it after closing Julia, press **Ctrl+S** or use `save_model`.
- If `model` was loaded from a file or saved to one, **Ctrl+S** writes to that file. Otherwise it asks where to save.
- A block that uses a variable, such as `Kp`, takes a new value of it when you go back to the window, or change or run the model there.
- **New**, **Open** and **Examples** show another model in the window. `model` then stays as it was.

A block of [your own type](#your-own-type-of-block) must be registered with `register_block!` to be shown.

### Files

A file can be loaded, or simulated directly with other values for its variables:

```julia
examples = joinpath(pkgdir(SimulationLink), "examples")     # the models that come with the package
file = joinpath(examples, "motor_speed.toml")

model = load_model(file; Kp = 3)
out = simulate(file; stop = 5, parameters = (Kp = 3,))
```

A signal is named `block.port`, or just `block` if that is clear. You can also [give it a name](#signal-names). Where a signal jumps,
the time appears twice in the result, with the values before and after.

## Your own calculations

For one line, type it into a `Formula` block, such as `0.5 * rho * V^2 * S` with the
inputs `rho, V, S`. For anything longer, write a Julia function and give its name to a
`JuliaFunction` block, which works like the MATLAB Function block:

```julia
function lift(V, alpha)
    q = 0.5 * 1.225 * V^2
    return 16 * q * 5.7 * alpha, q      # two outputs: L, q
end
```

The function stays in your own Julia session or file. A model stores only its name, so
opening a model from someone else never runs code that came with it.

### Your own type of block

For a model with states, build it from blocks, or write a type of block in Julia:

- **From equations:** give the block its states and their rates of change, and the solver of SimulationLink does the rest.
  See [15_new_block.jl](../examples/features/15_new_block.jl).
- **Around a simulator with its own solver**, such as a model from another package: make a sampled block that calls it once per
  period. The block outputs the state at each sample, and the simulator then takes a step with the inputs of that sample. See
  [22_external_simulator.jl](../examples/features/22_external_simulator.jl), and [park_kite.jl](../examples/kite/park_kite.jl)
  for a kite.

A block around a simulator has limits. Trimming and linearising do not see the motion inside it, a run cannot go on from
a saved state unless the block restores the simulator, and it cannot be written as C.

## Vectors, matrices and buses

A signal is a number, a vector or a matrix, and one wire carries all of it. Each port has a fixed size, given by the
settings of its block. Two ports can be connected only if their sizes are the same.

- **Make one:** a `Constant` takes `[1, 2, 3]` or `[1, 2; 3, 4]`. Many other blocks have a **Signal size** setting: `3` for a
  3-vector, `[3, 3]` for a matrix.
- **Join and split vectors:** `Mux` and `Demux`. A `Selector` picks elements by number.
- **Use elements in a formula:** `Formula("hypot(w[1], w[2])"; inputs = "w[3]")`.
- **In a block of your own:** give the port a size, such as `Port(:wind; size = (3, 44))` for the wind vector at 44 points. In
  `outputs!`, that input is then a 3×44 matrix.

A **bus** carries many named signals on one wire. A `BusCreator` joins them and a `BusSelector` takes some out by name:

```julia
signals = "position[3], velocity[3], mass"
add!(model, "join", BusCreator(signals))
add!(model, "pick", BusSelector(signals, "mass, position"))
connect!(model, "join.bus" => "pick.bus")       # then use "pick.mass" and "pick.position"
```

Both blocks need the same list of signals. A bus holds numbers only, so to send a Julia struct, name the fields you need as signals.

In the results, the first dimension is time: `out["join.position"][end, :]` is the last position.

## Subsystems

Select blocks and press **Ctrl+G** to put them into one block. Double-click it to go
inside, and use the path above the diagram to come back. In code, build a model with
`Inport` and `Outport` blocks and `add!` it to another. Signals inside are named by
their path: `out["controller/gain.out"]`.

### Signals without wires

A `Goto` block sends a signal to every `From` block with the same tag, which keeps long wires from
crossing a large diagram. Connect the signal to the `Goto`, give both blocks the same tag, and use the
output of the `From`. The result is exactly that of a wire.

The tag of a `Goto` is **local**: only `From` blocks in the same diagram can use it. Set its scope to
**global** to use it anywhere in the model, inside subsystems or outside. A local tag is shown as `[A]`
on its `Goto`. Global tags do not reach into or out of the file of a `ModelReference`.

```julia
add!(model, "send", Goto("airspeed"; scope = "global"))
add!(model, "receive", From("airspeed"))
connect!(model, "sensor.out" => "send.in")
connect!(model, "receive.out" => "controller.in")
```

Each `Goto` needs a tag of its own. For a vector, give both blocks the same signal size.

### Running only some of the time

Select a subsystem and change **Runs** in the panel on the right. It then gets one more input, on top:

- **enabled**: it runs while that input is above 0. While off, its states are held. Its
  outputs are held too, or become 0. When enabled again it continues, or starts afresh.
- **rising**, **falling** or **either**: it runs once each time that input crosses 0 that way,
  and holds its outputs in between.

```julia
add!(model, "hold", controller; runs = "enabled", states = "reset", outputs = "reset")
connect!(model, "engage.out" => "hold.enable")          # or "hold.trigger"
```

A triggered subsystem cannot contain blocks that depend on time, such as an `Integrator`. For
memory, use a `UnitDelay` with a sample time of 0, which then runs at each trigger.

### Using a model in many places

A `ModelReference` block uses a model from a file of its own. Change that file, and every model
that uses it follows at its next run. Its `Inport` and `Outport` blocks become the ports, and
its variables can be given other values in each place:

```julia
add!(model, "left", ModelReference("engine.toml"; variables = (max_thrust = 900,)))
add!(model, "right", ModelReference("engine.toml"))
```

In the editor, type the file name in the block's settings, relative to the folder of the model.
Double-click the block to open that file in a window of its own. Start the editor with
`open_editor("model.toml")`, so that it knows the folder.

**Examples → autopilot modes** shows all three: an aircraft from its own file, an autopilot that is
enabled in flight, and a triggered part that stores the pitch angle to hold at that moment.

## Sampled systems

Digital controllers run at fixed times. Sampled blocks, such as `UnitDelay`, `DiscreteIntegrator` and
`PID` with a sample time, run every **Sample time** seconds and hold their outputs in between. Blocks with
different sample times, and continuous ones, can be mixed in one model.

- To read a continuous signal at the rate of a controller, use a `ZeroOrderHold`.
- To make a value depend on the last sample, use a `UnitDelay`.
- With a fixed-step solver, the step must divide every sample time.

## Keeping signals

A `ToWorkspace` block stores a signal in a variable of its own after a run. In code,
`simulate(model; stop = 5, save = ["x.out"])` keeps only the signals you name, and
`save_csv("run.csv", result)` writes them to a file.

## Plotting and measuring

### Scopes

A `Scope` shows as many signals as you like, of any size. Drag each wire onto the scope: it adds an input when all are taken
and takes on the size of the signal. In its settings, **Plots** puts the signals in one plot or each in its own, and
**Labels** names them, as in `target, speed`.

**Plot signals** in the toolbar opens a similar window with a list of every signal of the run, so a model needs no
scopes at all. Both windows have the same tools:

| To | Do |
|---|---|
| Read values | Point at the plot |
| Zoom in | Drag sideways for a time range, up or down for a range of values, or diagonally for both. The mouse wheel zooms in time |
| Move, show everything | Right-drag, double-click |
| Hide a line | Click its name |
| Read values and times exactly | **Cursors**: drag the two lines, or type their times |
| Measure | **Measure**: minimum, maximum, mean, RMS, standard deviation, peak to peak, rise time, settling time and overshoot, of what is on screen or between the cursors |
| See frequencies | **Spectrum**, of the same part. The average, at 0 Hz, is left out |
| Compare with an earlier run | Choose it in the list. **Difference** plots the latest run minus the earlier one. The last five runs are kept |
| Save | **Save…**: the numbers as CSV, or a picture on white for a document |

One plot shows up to eight lines.

### Signal names

Give a signal a name of its own, such as `pitch rate`, by double-clicking its wire. The name is saved with the model. It is shown
on the wire, in scopes without **Labels**, in **Plot signals** and in saved data, and it finds the signal in Julia:

```julia
model = load_model("ramp.toml")
name_signal!(model, "x.out", "height")          # the same from code
out = simulate(model; stop = 5)
out["height"][end]
```

- All branches of a wire carry the same signal, so they share the name.
- Two signals in one diagram cannot have the same name, and a name cannot contain any of `. / , [ ] "`.
- For a signal inside a subsystem, put the subsystem first: `out["controller/error"]`.
- If a block has the same name as a signal, the signal is meant. `out["block.port"]` always means that port.
- After changing a name in the editor, run again to see it in plots and in `out`.

### In Julia

Leave out the `;` to see a result as a table. A `SimulationResult` lists its signals, a model its blocks and connections,
and an operating point or a linear model its values with the names they belong to:

```
julia> step_info(out, "motor"; from = 0.5)
Step response of motor

      rise_time:  0.266 s
  settling_time:  1.3693 s
      overshoot:  18.088 %
     undershoot:  0 %
           peak:  11.809
      peak_time:  0.55409 s
        initial:  0
          final:  10
```

Numbers are shown with 5 digits. The values themselves, such as `s.rise_time` or `sys.A`, have them all.

These work on any result, whether from `simulate` or `out` from the editor:

```julia
file = joinpath(pkgdir(SimulationLink), "examples", "motor_speed.toml")
out = simulate(load_model(file); stop = 5)

plot_signals(out, "motor", "voltage_limit"; layout = "separate")       # the same window, from a script

s = step_info(out, "motor"; from = 0.5)          # the step is at 0.5 s
s.rise_time, s.settling_time, s.overshoot

signal_statistics(out, "motor"; from = 2)         # minimum, maximum, mean, rms, std, peak_to_peak
signal_at(out, "motor", 1.234)                    # between two steps too
even = resample_signals(out, 0.01)                # the same result, every 0.01 s
f = spectrum(out, "motor"; from = 2)              # f.frequency in Hz, f.amplitude

slower = simulate(file; stop = 5, parameters = (Kp = 1,))
compare_results(out, slower, "motor").largest     # the largest difference
plot_signals(["Kp = 4" => out, "Kp = 1" => slower], "motor")
```

`step_info` also takes a linear model, as in `step_info(linearise(model))`.

A solver takes long steps where little happens, and only its steps are recorded. Averages allow for that, but a fast signal needs
enough points. For a spectrum or a precise peak, give `simulate` a small `maxstep`, about a twentieth of the shortest
period you care about. The editor records at least 500 points in a run with a variable step.

For figures to print, install the package [Plots](https://docs.juliaplots.org) once with `using Pkg; Pkg.add("Plots")`. It knows results of
SimulationLink. It also plots one signal against another, such as a flight path:

```
using Plots
plot(out, "motor", "voltage_limit")
plot(out["motor"], out["voltage_limit"])        # one against the other
savefig("motor.pdf")
```

## Choosing a solver

By default the solver chooses its steps to meet an error tolerance. If a run is slow
because the model mixes very fast and very slow parts, such as a quick actuator on a slow
aircraft, choose **Variable: stiff** in the toolbar, or in code:

```julia
simulate(model; stop = 5, method = "stiff")
```

It can be 100 times faster on such a model, and is slower on others. Try both if unsure.
It is like the Simulink solvers `ode15s` and `ode23t`.

For steps of equal
length, choose a fixed solver and a step in the toolbar, or in code:

```julia
simulate(model; stop = 5, step = 0.001, method = "rk4")     # or "heun", "euler"
```

The error is then not controlled, so compare with a shorter step.

## Stopping, saving and going on

Every result remembers the full state at its end. Go on from there, also with other settings in the blocks:

```julia
first = simulate(model; stop = 10)
later = simulate(model; from = first, stop = 20)
whole = vcat(first, later)

save_state("cruise.toml", first)                              # for another day
later = simulate(model; from = load_state("cruise.toml"), stop = 20)
```

The parts together equal one long run, including delays, noise and sampled blocks. In the editor, **Stop** keeps the results
so far and **Continue** goes on to the stop time, or after that, for as long again. The model must keep the same
blocks. This state is more than an operating point from [trim](#trim-and-linearise), which starts a new run at 0 s.

## Flying the model in real time

Tick **Real time** in the toolbar, or in code use `simulate(model; stop = 60, pace = 1)`. With `pace = 0.5`, it runs at half speed. The
scopes show the last 30 seconds while the model runs, and **Pause** holds it.

To try it, choose **fly aircraft** in the **Examples** list and press **Run**:

| Key | Does |
|---|---|
| Up, Down | Nose down, nose up |
| Left, Right | Roll |
| A, D | Rudder |
| W, S | More and less throttle |

These come from `Keyboard` blocks, which work while the editor's window is active. A `Joystick` block reads a joystick, gamepad or USB
transmitter, also in runs without the editor. Which axis is which depends on the device: look at them in a scope first.

If the model is too slow for real time, it runs late instead of skipping, and the editor tells you how much time was lost. Windows
can interrupt a run for some milliseconds, so this is for pilots and other programs, not for hardware that needs exact timing.

### FlightGear: the view in 3D

[FlightGear](https://www.flightgear.org) is a free flight simulator. The `FlightGear` block sends it the position and attitude, and it only
draws. The example has this block already. Start FlightGear with this command, then run the model:

```text
fgfs --fdm=null --native-fdm=socket,in,30,,5500,udp --timeofday=noon --lat=37.6189 --lon=-122.375
```

FlightGear's window is then the active one, so the keys no longer reach the editor. Use a `Joystick` block, put the windows side by
side and click the editor, or fly with FlightGear's own controls: the `FlightGearControls` block receives them.

In a narrow window, the editor hides its side panels during a run, to leave room for the diagram and the plots.

### ArduPilot: an autopilot flies the model

The `ArduPilot` block connects to ArduPilot's software-in-the-loop simulator (SITL). ArduPilot is the autopilot and your model the
aircraft:

1. Give the block the turn rates, the acceleration without gravity, attitude, velocity and position. The aircraft in
   the examples has all of these as outputs.
2. Connect its output `servos` to the throttle and the control surfaces. Channels 1 to 4 are normally aileron, elevator,
   throttle and rudder for a plane.
3. Press **Run**. The model waits for ArduPilot.
4. Start ArduPilot: `sim_vehicle.py -v ArduPlane --model JSON:127.0.0.1 --console --map`. If it runs in WSL or on
   another computer, use the address of the computer that runs your model, as seen from there.

The **Address** setting of the block is where it listens. With the default, `0.0.0.0`, any device on your network can reach it while
the model runs. If ArduPilot runs on this computer and outside WSL, set it to `127.0.0.1` to accept only programs on this computer.

ArduPilot sets the speed of the run, so leave **Real time** off.

### Other programs and boards

`UDPSend` and `UDPReceive` exchange numbers with any program or board on the network. A model that is only opened never sends or receives
anything; that begins when it runs. So before you run a model from someone else, look at the addresses in these blocks.

## Trim and linearise

**Trim** finds a steady operating point, and **linearise** gives the matrices `A`, `B`, `C`
and `D` for small changes about it. Use **Trim / linearise** in the toolbar, or code:

```julia
examples = joinpath(pkgdir(SimulationLink), "examples")     # the models that come with the package
model = load_model(joinpath(examples, "digital_motor_control.toml"))
point = trim(model; free = ["target.out"], targets = ["motor.speed" => 90])
point["controller.voltage"]                                 # what it takes to hold 90 rad/s

plant = linearise(model, "controller.voltage", "motor.speed"; at = point, open_loop = true)
plant.A, plant.poles
simulate(model; from = point, stop = 2)                         # a run beginning there
```

**Bode and step plots** of the linear model appear in the same window. Point at a curve to read
it. In code, the numbers come from:

```julia
result = frequency_response(plant)      # result.frequency (rad/s), result.magnitude (dB), result.phase (degrees)
s = step_response(plant)           # s.time, s.response
result.magnitude[:, 1, 1]               # first output, first input
```

A step is 1 in the input's own unit, so 1 radian for an elevator, and the linear model does not know that this is
far too much. Scale the result: 0.01 radian gives 0.01 times the curve.

`Inport` and `Outport` blocks in the top diagram mark the inputs and outputs of the whole
model, so that `linearise(model; at = point)` needs no names. An `Inport` there is 0 in a run,
unless trim or your script gives it a value.

## Working from a script, as with Simulink® models

Build a harness: a diagram with an `Inport` for each input of your system and an `Outport`
for each output. Right-click a wire to mark it as a **linear analysis point**. Then do the
rest in a script, by the name of the file:

```julia
harness = joinpath(pkgdir(SimulationLink), "examples", "aircraft_trim_harness.toml")
parameters = (mass = 1200,)                      # replaces values for these calls only

spec = operspec(harness; parameters)
spec.states["aircraft/altitude"].known = true    # keep the value in the model
spec.outputs["speed"].y = 60                     # wanted
spec.outputs["speed"].known = true
spec.inputs["throttle"].min = 0                  # limits
spec.inputs["throttle"].max = 1
op = findop(harness, spec; parameters)           # shows a report

sys = linearise(harness, op; parameters)         # between the marked points

t = 0:0.02:20
u = [op["elevator"] + (1 <= x < 2 ? -0.01 : 0.0) for x in t]
out = sim(harness; inputs = ["elevator" => (t, u)], from = op, stop = 20, parameters)
out["speed"]
```

[examples/aircraft_trim.jl](../examples/aircraft_trim.jl) is this as a full script.

[examples/six_dof_aircraft.jl](../examples/six_dof_aircraft.jl) does the same for a full
six degree of freedom aircraft, wired up from basic blocks only. It trims level flight and
a banked turn, finds the natural motions of the aircraft, and flies an aileron input. To look
at the diagram, open the editor and pick **Examples → six dof aircraft**. The motions agree with
published values within 1%. The effects of the controls are typical values, not measured ones.

| MATLAB | SimulationLink |
|---|---|
| `open_system(mdl)` | `open_editor(model)` |
| `opspec = operspec(mdl)` | `spec = operspec(mdl)` |
| `opspec.States(1).SteadyState = false` | `spec.states["block"].steady = false` |
| `opspec.Inputs(1).Known = true` | `spec.inputs["throttle"].known = true` |
| `opspec.Outputs(1).y = 60; ...Known = true` | `spec.outputs["speed"].y = 60; ....known = true` |
| `addoutputspec(opspec, block, port)` | `addoutputspec!(spec, mdl, "block.out")` |
| `[op, report] = findop(mdl, opspec)` | `op = findop(mdl, spec)`, then `op.report` and `op.converged` |
| `op = findop(mdl, 5)` | `op = findop(mdl, 5)` |
| `io(1) = linio('mdl/block', 1, 'openinput')` | `io = [linio("block", "openinput"), ...]` |
| `setlinio(mdl, io)`, `getlinio(mdl)` | the same on a loaded model: `setlinio!(model, io)`, `getlinio(model)` |
| `sys = linearize(mdl, io, op)` | `sys = linearise(mdl, io, op)`, or `linearize` |
| `bode(sys)`, `step(sys)` | `frequency_response(sys)`, `step_response(sys)`, or the plots in the editor |
| `in = in.setExternalInput([t u])` | `sim(mdl; inputs = [t u])`, or by name |
| `in = in.setVariable('mass', 1200)` | `sim(mdl; parameters = (mass = 1200,))` |
| `stepinfo(y, t)`, `stepinfo(sys)` | `step_info(out, "speed")`, `step_info(sys)` |
| Simulation Data Inspector | **Plot signals** in the editor, or `plot_signals(out)` |
| `slbuild(subsystem)` | `generate_c(model, "controller")`, or **C code** in the editor |
| `resample(ts, times)` | `resample_signals(out, times)` |

Things that differ from MATLAB:

- States, inputs and outputs can be named, not only numbered: `spec.inputs["throttle"]`.
- Before the first and after the last time, an input keeps its nearest value. The
  Simulink software extends the line.
- All signals are recorded, not only the logged ones: `out["aircraft/lift"]`.
- Give the same `parameters` to every call, or set the variables at the Julia prompt if the
  file has no value for them.
- To put a system you already have into a harness, group its blocks with **Ctrl+G**, or in code
  use `add!(harness, "aircraft", load_model("aircraft.toml"))`. That is a copy. To follow later
  changes to the other file, use `ModelReference("aircraft.toml")` instead.

## C code for a flight computer

A sampled controller can be written as C code, to run on a small processor. Put the controller into a
subsystem, select it, and press **C code**. The window shows the two files, and **Save both files…** puts
them in a folder. In code:

```julia
file = joinpath(pkgdir(SimulationLink), "examples", "digital_motor_control.toml")
generate_c(load_model(file), "controller"; folder = mkpath("firmware"))
```

This writes `controller.h` and `controller.c`. Call them from your own program:

```c
#include "controller.h"

controller_state  state;
controller_input  input;
controller_output output;

controller_init(&state);                          // once, at the start

// then every CONTROLLER_PERIOD seconds, from a timer:
input.error = target - read_speed();
controller_step(&state, &input, &output);
set_voltage(output.voltage);
```

The names come from the `Inport` and `Outport` blocks. The code needs only the C mathematics library and
allocates no memory. The gains are written into it as numbers, so generate it again after changing one.

Blocks can have different sample times. `CONTROLLER_PERIOD` is then the longest time that fits all of them:
0.01 for blocks at 0.01 s and 0.05 s. Always call the step function that often. It counts the calls, and
runs the slower blocks in every fifth one.

The controller can contain enabled and triggered subsystems, which work as in the simulation. A trigger is
noticed at the next call, so a pulse shorter than the period can be missed.

To be converted, the controller must:

- contain no continuous blocks. Use `DiscreteIntegrator` instead of `Integrator`, and give a `PID` a sample time;
- not be an enabled or triggered subsystem itself. Convert a subsystem around it, so that the signal that makes it run is included;
- contain no `JuliaFunction`, `RateLimiter`, or block that depends on the time, such as a `Formula` that uses `t`.

If something cannot be converted, a message names each block and says what to use instead. Between samples
the C keeps its last outputs. Put a `ZeroOrderHold` at each input to make the simulation do exactly the same.

The generator is tested, but not certified. Test the code of your own controller too, as below.

### Testing the C code in the loop (SIL)

A software-in-the-loop (SIL) test runs your compiled C code in the model, in place of the controller. Select
the controller, press **C code**, then **Test C code (SIL)**. The model runs twice, with the controller and with
its C code. In code:

```julia
file = joinpath(pkgdir(SimulationLink), "examples", "digital_motor_control.toml")
result = sil_test(load_model(file), "controller"; stop = 3)
result.passed                                                       # true or false
plot_signals(["model" => result.model, "C code" => result.code], "controller.voltage")
```

- **Passed** means that every input and output of the controller was the same in both runs, at every step. The
  largest difference allowed is a millionth of the signal's largest value. Change it with `tolerance`.
- **Coverage** lists the lines of C that never ran, and decisions that never went both ways. That code is
  not tested yet. Change the target, add a disturbance or start another way until it is.
- **Plot both runs** shows them together. Choose **Difference** to see one minus the other.

In both runs the controller reads its inputs once per step, as on a real processor. So the results can differ a
little from a normal run if the controller has a path without a sampled block.

The test needs a C compiler: gcc or clang in the path, or on Windows gcc in WSL. Coverage needs gcc.

| Simulink® feature | Here |
|---|---|
| Model in the loop: normal simulation | **Run**, or `simulate` |
| Software in the loop: SIL mode and SIL/PIL Manager | **Test C code (SIL)**, or `sil_test` |
| Code coverage in SIL | `result.coverage` |
| Processor in the loop (PIL) | Not yet |

A pass shows that the C does what the model does, in the cases you ran. It does not show that the design is
right, or how fast the code runs. Your processor, timing and wiring are not part of it, so try those on the bench.

## Examples

For one short script on each feature, such as trim, Bode, C code or SIL, see
[examples/features](../examples/features/README.md).

Open these larger ones from the **Examples** list in the editor.

| Example | Shows |
|---|---|
| feedback loop | A small control loop to start with |
| motor speed | A motor with a continuous PI controller and a voltage limit |
| digital motor control | A DC motor with a controller that samples every 10 ms and a 24 V limit. Subsystems, and variables `Kp`, `Ki` and `Ts` to change |
| autopilot modes | Enabled and triggered subsystems, and an aircraft from a file of its own |
| aircraft trim harness | A model prepared for trimming and linearising, used by [aircraft_trim.jl](../examples/aircraft_trim.jl) |
| fly aircraft | The aircraft below in real time, with the keyboard, and FlightGear if it is running |
| six dof aircraft | A full six degree of freedom aircraft from basic blocks, used by [six_dof_aircraft.jl](../examples/six_dof_aircraft.jl) |

An example you change is not saved back. Use **Save as** to keep a copy. The autopilot example also needs
`parts/pitch_dynamics.toml` in a folder beside the copy.

## When something goes wrong

| Message or problem | What to do |
|---|---|
| input `in` is not connected | Every input needs a wire. Connect it to a `Constant` of 0 if you do not need it |
| sizes differ | Set the same size on both blocks. Use `Mux` and `Demux` to join and split signals |
| algebraic loop | Each block in the loop needs the result of the one before at the same moment. Put a block that has memory in the loop, such as a `LowPassFilter`, an `Integrator`, or in a sampled system a `UnitDelay` |
| there is no variable named `K` | Add it to the model variables, or define it at the Julia prompt |
| there is no file `engine.toml` in the folder … | See [Using a model in many places](#using-a-model-in-many-places) |
| A signal may be growing without limit | The model is unstable. Check the sign of each feedback first |
| A run is very slow | Try **Variable: stiff**. See [Choosing a solver](#choosing-a-solver) |
| cannot listen on UDP port … | Another program or run uses the port, or the system keeps it for itself. Close the other one, or choose another port in both programs |
| The keys do nothing | Tick **Real time**, and click in the editor's window |
| A short pulse is missed | Give `simulate` a smaller `maxstep` |
| Julia is not responding | Julia was closed. Save your work with **Save as**, then start the editor again |
| The editor looks the same after an update | Restart Julia |

In code, `?` before a name shows its help, such as `?simulate` or `?PID`.

MATLAB and Simulink are registered trademarks of The MathWorks, Inc.

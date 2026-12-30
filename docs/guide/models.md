# Building models

This chapter covers what you need for models larger than a single loop: building them in code, adding your own calculations, carrying
vectors on one wire, and dividing a large diagram into parts.

## Models in Julia code

To build a model, create it, add blocks by name, and connect their ports:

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

Code is a good choice for models with a regular structure, for tests, and for studies that build many variants. For most other models, a
diagram is easier to read.

### A model of the workspace in the editor

`open_editor(model)` shows a model that you made in code. There is no need to save it first.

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

`save_model` and the editor write a readable text file in the TOML format, which works well with version control. A file can be loaded
as a model, or simulated directly with other values for its variables:

```julia
examples = joinpath(pkgdir(Embody), "examples")     # the models that come with the package
file = joinpath(examples, "motor_speed.toml")

model = load_model(file; Kp = 3)
out = simulate(file; stop = 5, parameters = (Kp = 3,))
```

A signal is named `block.port`, or just `block` where that is clear. You can also [give it a name](editor.md#signal-names).
Where a signal jumps, the time appears twice in the result, with the values before and after the jump.

## Your own calculations

Choose the simplest way that does the job:

| You want to add | Use |
|---|---|
| One line of maths | A `Formula` block, such as `0.5 * rho * V^2 * S` with the inputs `rho, V, S` |
| A longer calculation, or several outputs | A Julia function, named in a `JuliaFunction` block |
| Something you have already drawn | A [subsystem](#subsystems) or a [model reference](#using-a-model-in-many-places) |
| A new block with states of its own | [Your own type of block](#your-own-type-of-block) |

A `JuliaFunction` block works like the MATLAB Function block. Its inputs become the arguments of the function, and a tuple gives
several outputs:

```julia
function lift(V, alpha)
    q = 0.5 * 1.225 * V^2
    return 16 * q * 5.7 * alpha, q      # two outputs: L, q
end
```

The function stays in your own Julia session or file. A model stores only its name, so opening a model from someone else never runs
code that came with it.

### Your own type of block

For a model with states, build it from existing blocks, or write a new type of block in Julia. There are two kinds:

- **From equations:** give the block its states and their rates of change, and the solver of Embody does the rest.
  See [15_new_block.jl](../../examples/features/15_new_block.jl).
- **Around a simulator with its own solver**, such as a model from another package: make a sampled block that calls it once per
  period. The block outputs the state at each sample, and the simulator then takes a step with the inputs of that sample. See
  [22_external_simulator.jl](../../examples/features/22_external_simulator.jl), and [park_kite.jl](../../examples/kite/park_kite.jl)
  for a kite.

A block around a simulator has limits. Trimming and linearising do not see the motion inside it, a run cannot go on from
a saved state unless the block restores the simulator, and it cannot be written as C.

## Vectors, matrices and buses

A signal is a number, a vector or a matrix, and one wire carries all of it. Flight dynamics uses this often: a velocity is a
3-vector, and a rotation is a 3×3 matrix. Each port has a fixed size, given by the settings of its block, and two ports can
be connected only if their sizes are the same.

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

A subsystem is a diagram inside a block. It keeps a large model readable: the top diagram shows an aircraft, a controller and
sensors, and the details are one level below.

In the editor, select some blocks and press **Ctrl+G** to put them into a subsystem. Double-click it to go inside, and use the path
above the diagram to come back. In code, build a model with `Inport` and `Outport` blocks and `add!` it to another. Signals inside are
named by their path, such as `out["controller/gain.out"]`.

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

Some parts of a system work only at certain times, such as an autopilot mode that the pilot engages. Select a subsystem and change
**Runs** in the panel on the right. The subsystem then gets one more input, on top, which decides when it runs:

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

A digital controller does not run continuously. It reads its inputs at fixed times, calculates, and holds its outputs until the next
sample. Blocks such as `UnitDelay`, `DiscreteIntegrator`, and `PID` with a sample time behave in the same way: they run every
**Sample time** seconds and hold their outputs in between. A model can mix blocks with different sample times and continuous blocks, so you
can simulate a sampled controller together with the continuous system it controls.

- To read a continuous signal at the rate of a controller, use a `ZeroOrderHold`.
- To make a value depend on the last sample, use a `UnitDelay`.
- With a fixed-step solver, the step must divide every sample time.

MATLAB and Simulink are registered trademarks of The MathWorks, Inc.

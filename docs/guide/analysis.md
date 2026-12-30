# Analysis and control design

Simulation shows what a system does in one case. The tools in this chapter tell you why, and help you to change it. A typical design
goes through these steps:

1. **Trim:** find a steady operating point, such as level flight at 60 m/s.
2. **Linearise:** derive a linear model that describes small motions about that point.
3. **Analyse:** look at its poles, Bode plot and step response.
4. **Tune:** find gains for the controller.
5. **Check:** simulate the full model with those gains, also at other operating points.

In the editor, the first three are under **Trim / linearise** in the toolbar.

![The Trim and linearise window, with the Bode plot of a motor](../images/trimLinearise.jpg)

## Trim

In a steady state, no state of the model changes. `trim` searches for such a point. You say which signals it may choose, the **free**
signals, and which values must be reached, the **targets**. This example finds what it takes to hold a motor at 90 rad/s:

```julia
examples = joinpath(pkgdir(Embody), "examples")     # the models that come with the package
model = load_model(joinpath(examples, "digital_motor_control.toml"))

point = trim(model; free = ["target.out"], targets = ["motor.speed" => 90])
point["controller.voltage"]                                 # the voltage that holds 90 rad/s
simulate(model; from = point, stop = 2)                     # a run that begins there
```

As a rule, give as many free signals as targets. In an aircraft, for example, the elevator and the throttle are free, and the speed and the altitude
are targets.

## Linearise

Near an operating point, a nonlinear model behaves almost like a linear one. For small changes `x` of the states, `u` of the inputs and `y`
of the outputs:

```text
dx/dt = A x + B u
    y = C x + D u
```

`linearise` calculates the matrices. Name the input, the output and the point:

```julia
plant = linearise(model, "controller.voltage", "motor.speed"; at = point, open_loop = true)
plant.A, plant.poles
```

With `open_loop = true`, the loop is cut at the input, so the result is the motor alone, without its controller. If the model
has sampled blocks, as here, the matrices describe the change from one sample to the next instead: `x[k+1] = A x[k] + B u[k]`.

`Inport` and `Outport` blocks in the top diagram mark the inputs and outputs of the whole model, so that `linearise(model; at = point)`
needs no names. In a run, such an `Inport` is 0 unless trim or your script gives it a value.

A linear model is valid only near its point. Before you rely on it, compare it with a run of the full model after a small change.

## Bode plots and step responses

The editor draws these plots under the linear model. Point at a curve to read it. In code, the numbers come from:

```julia
result = frequency_response(plant)      # result.frequency (rad/s), result.magnitude (dB), result.phase (degrees)
result.magnitude[:, 1, 1]               # first output, first input
s = step_response(plant)                # s.time, s.response
```

The step has a size of 1 in the unit of the input. For an elevator angle in radians, that is far beyond what a linear model can
describe. Scale the result: for a step of 0.01 rad, multiply the curve by 0.01.

[06_bode.jl](../../examples/features/06_bode.jl) also finds the gain and phase margins of a loop.

## Tuning a controller

`tune` searches for controller gains that meet your goals. It works on a model file with everything that matters for the design: the
system, the controller with its limits, and the target it should follow. The gains must be variables of that model.

Two more packages are needed. Install them once with `using Pkg; Pkg.add(["NOMAD", "RobustAndOptimalControl"])`. The rest of
Embody works without them.

This example tunes the speed controller of a motor. The speed should settle within 0.3 seconds, with at most 5% overshoot, and the loop
must keep a disk margin of at least 1. The disk margin measures how much the gain and phase of the loop can change together before it
becomes unstable, and a larger margin is safer.

```julia
using Embody, NOMAD, RobustAndOptimalControl

file = joinpath(pkgdir(Embody), "examples", "digital_motor_control.toml")
result = tune(file, ["Kp" => (0.01, 100), "Ki" => (0.01, 100)];       # lowest and highest value
    goals = [SettlingTime("motor.speed"; max = 0.3, from = 0.1, final = 100),
             Overshoot("motor.speed"; max = 5, from = 0.1, final = 100)],
    hard = [DiskMargin("controller.voltage"; min = 1.0)],
    stop = 0.95)
out = simulate(file; parameters = result.parameters)
```

The search tries about 900 pairs of gains and ends with a report:

```text
Tuning of digital_motor_control.toml: all goals met

  Gain     Value   Range
  ────   ───────   ───────────
  Kp     0.51947   0.01 to 100
  Ki      2.7626   0.01 to 100

  Goal           Signal               Limit           Value        Met   Kind
  ────────────   ──────────────────   ─────────────   ──────────   ───   ────
  SettlingTime   motor.speed          at most 0.3 s   0.060023 s   yes
  Overshoot      motor.speed          at most 5 %     1.0004 %     yes
  DiskMargin     controller.voltage   at least 1      1            yes   hard
```

### Goals

| Goal | Measured on |
|---|---|
| `SettlingTime(signal; max, final, from)` | The run: seconds from `from` until the signal stays within 2% of the step about `final` |
| `RiseTime(signal; max, final, from)` | The run: seconds from 10% to 90% of the step |
| `Overshoot(signal; max, final, from)` | The run: percent of the step |
| `SignalLimit(signal; min, max)` | The run: the lowest and highest value |
| `DiskMargin(signal; min)` | The linear model of the loop, cut at the signal |

Each goal is turned into a score: the value divided by its limit, or for a margin the limit divided by the value. A score of
at most 1 means that the goal is met. The search makes the largest score as small as it can, so it always works on the goal that is
furthest from being met.

### Reading the result

- **Goals and hard goals.** Gains must first meet the `hard` goals. Between those that do, the search makes the
  goal that is furthest from its limit as good as it can. It often ends right at a hard limit, as here, so ask for the
  margin you really want. A goal that cannot be met shows `NO`, and `result.met` is then `false`.
- **Stability.** Gains that make the linear model of the closed loop unstable are never returned. This is checked at one operating point,
  the start of the run unless you give `at`, and a model with several sample periods cannot be checked, so `tune` refuses it.
- **A small error that stays.** A signal that ends within 2% of `final` counts as settled, so `tune` may find that a controller
  needs almost no integral part. If the error must go to zero, ask for a narrower band, such as `settling = 0.002`,
  or start the range of `Ki` higher.
- **Before you rely on the gains,** try them at other operating points, with other loads and with noise. The goals say
  nothing about what they do not name.
- **Several searches** start from different places, so that a bad start does not decide the result: the first from the
  values in the model file, the second from the middle of the ranges, and the third from a random place. Raise `searches`
  or `trials` for many gains. The same `seed` gives the same gains.

[23_tune.jl](../../examples/features/23_tune.jl) is this example as a script.

## Working from a script

For repeated analysis, prepare a model once and do the rest in a script. Such a model is often called a harness: a diagram that holds
your system, with an `Inport` for each input and an `Outport` for each output. Right-click a wire in the editor to mark it as a **linear
analysis point**, so that the script needs no signal names for the linear model.

The script below trims an aircraft for level flight at 60 m/s, linearises it, and flies a small elevator input. It uses the same
workflow as `operspec`, `findop` and `linearize` in MATLAB:

```julia
harness = joinpath(pkgdir(Embody), "examples", "aircraft_trim_harness.toml")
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

The full script is [aircraft_trim.jl](../../examples/aircraft_trim.jl).

[six_dof_aircraft.jl](../../examples/six_dof_aircraft.jl) does the same for a six degree of freedom aircraft built from basic blocks only.
It trims level flight and a banked turn, finds the natural motions of the aircraft, and flies an aileron input. These motions agree with
published values within 1%. The effects of the controls are typical values, not measured ones.

## For MATLAB users

| MATLAB | Embody |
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

Some things differ from MATLAB:

- States, inputs and outputs can be named, not only numbered: `spec.inputs["throttle"]`.
- Before the first and after the last time, an input keeps its nearest value. The
  Simulink software extends the line.
- All signals are recorded, not only the logged ones: `out["aircraft/lift"]`.
- Give the same `parameters` to every call, or set the variables at the Julia prompt if the
  file has no value for them.
- To put a system you already have into a harness, group its blocks with **Ctrl+G**, or in code
  use `add!(harness, "aircraft", load_model("aircraft.toml"))`. That is a copy. To follow later
  changes to the other file, use `ModelReference("aircraft.toml")` instead.

MATLAB and Simulink are registered trademarks of The MathWorks, Inc.

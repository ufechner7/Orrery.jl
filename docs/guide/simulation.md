# Running simulations

`simulate` runs a model and returns its results. It takes a `Model`, or the name of a model file:

```julia
file = joinpath(pkgdir(Embody), "examples", "motor_speed.toml")

out = simulate(file; stop = 5)
slower = simulate(file; stop = 5, parameters = (Kp = 1,))       # another value for one variable
```

This chapter explains how to choose a solver, how to work with the results, and how to run many cases. `file`, `out` and `slower` are
used in the examples below.

## Choosing a solver

A solver steps through time and works out how the states change. The default solver chooses the length of its steps itself, to
stay within an error tolerance. Where the model changes slowly it takes long steps, and where a signal switches it stops exactly at
the switch. Keep this solver unless you have a reason to change it.

There are two common reasons:

**The run is slow.** A model that mixes very fast and very slow parts, such as a quick actuator on a slow aircraft, is called stiff. The
default solver then needs very short steps all the time. Choose **Variable: stiff** in the toolbar, or in code:

```julia
simulate(model; stop = 5, method = "stiff")
```

On such a model it can be 100 times faster, and on others it is slower. Try both if you are unsure. It is comparable to the Simulink®
solvers `ode15s` and `ode23t`.

**You need steps of equal length,** for example to compare with other software. Choose a fixed solver and a step in the toolbar, or in
code:

```julia
simulate(model; stop = 5, step = 0.001, method = "rk4")     # or "heun", "euler"
```

With fixed steps, nothing controls the error. Run again with half the step, and check that the results stay the same.

## Working with results

A result holds every signal at every step of the solver. `out.time` is the time, and `out["motor"]` a signal. At the prompt, leave
out the `;` to see a summary. A `SimulationResult` lists its signals, a model its blocks and connections,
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

These functions measure and compare signals. They work on any result, whether it comes from `simulate` or from the editor:

```julia
s = step_info(out, "motor"; from = 0.5)           # the step is at 0.5 s
s.rise_time, s.settling_time, s.overshoot

signal_statistics(out, "motor"; from = 2)         # minimum, maximum, mean, rms, std, peak_to_peak
signal_at(out, "motor", 1.234)                    # between two steps too
even = resample_signals(out, 0.01)                # the same result, every 0.01 s
f = spectrum(out, "motor"; from = 2)              # f.frequency in Hz, f.amplitude

compare_results(out, slower, "motor").largest     # the largest difference
```

`step_info` also takes a linear model, as in `step_info(linearise(model))`.

The solver records only its own steps, and takes long ones where little happens. Averages allow for that, but a fast signal needs enough
points. For a spectrum or a precise peak, give `simulate` a small `maxstep`, about a twentieth of the shortest period you care
about. The editor records at least 500 points in a run with a variable step.

### Plots

`plot_signals` opens the same window as **Plot signals** in the editor:

```julia
plot_signals(out, "motor", "voltage_limit"; layout = "separate")
plot_signals(["Kp = 4" => out, "Kp = 1" => slower], "motor")          # two runs in one plot
```

For figures in a report, install the package [Plots](https://docs.juliaplots.org) once with `using Pkg; Pkg.add("Plots")`. It can plot
results of Embody directly, and also one signal against another, such as a flight path:

```
using Plots
plot(out, "motor", "voltage_limit")
plot(out["motor"], out["voltage_limit"])        # one against the other
savefig("motor.pdf")
```

### Keeping and saving signals

A long run of a large model can use a lot of memory. `simulate(model; stop = 5, save = ["x.out"])` keeps only the signals you name.
`save_csv("run.csv", out)` writes a result to a file. A `ToWorkspace` block stores a signal in a variable of its own after each run.

## Stopping, saving and going on

A result remembers the full state of the model at its end, so another run can go on from there. The settings of the blocks may be
different in the second run:

```julia
part1 = simulate(model; stop = 10)
part2 = simulate(model; from = part1, stop = 20)
whole = vcat(part1, part2)

save_state("cruise.toml", part1)                              # for another day
part2 = simulate(model; from = load_state("cruise.toml"), stop = 20)
```

The parts together equal one long run, including delays, noise and sampled blocks. In the editor, **Stop** keeps the results
so far and **Continue** goes on to the stop time, or after that, for as long again. The model must keep the same
blocks. This state is more than an operating point from [trim](analysis.md#trim), which starts a new run at 0 s.

## Many runs in parallel

Studies of several gains, masses or wind speeds need many runs that do not depend on each other. They can run at the same time, each on
its own core of the processor. Julia's standard library `Distributed` does this, and Embody needs nothing extra for it. This
example finds the overshoot of a motor for six pairs of gains:

```julia
using Distributed
addprocs(4; exeflags = "--project=$(Base.active_project())")      # four more Julia processes
@everywhere using Embody

motor = joinpath(pkgdir(Embody), "examples", "digital_motor_control.toml")
cases = [(; Kp, Ki) for Kp in (0.1, 0.3, 0.6) for Ki in (1.0, 3.0)]
overshoots = pmap(cases) do parameters
    result = simulate(motor; parameters, stop = 0.95)
    step_info(result, "motor.speed"; from = 0.1).overshoot        # percent
end
```

- `pmap` returns the answers in the order of the cases. `trim` and `linearise` can be used inside it in the same way.
- Return only the numbers you need. A whole result must be copied from one process to another, which takes time.
- Starting the processes takes some seconds, so this pays off for many runs or long ones.
- If a case fails, `pmap` stops with its error. Give it `on_error = identity` to get the error as that case's answer and go on.

MATLAB and Simulink are registered trademarks of The MathWorks, Inc.

"""
    simulate(model; stop, start = 0.0, pace = 0, reltol = 1e-6, abstol = 1e-8,
             maxstep = nothing, save = nothing, from = nothing)
    simulate(model; stop, method = "stiff", ...)
    simulate(model; stop, step, method = "rk4", ...)

Simulate `model` from `start` to `stop` seconds and return a
[`SimulationResult`](@ref) holding every signal at every solver step.

Sampled blocks run at `start` and then at every multiple of their period after it.
Between samples their outputs stay constant.

The step size adapts to meet the relative and absolute error tolerances, and
never exceeds `maxstep`. The usual `maxstep` is 1/50 of the run, or a tenth of a cycle of the fastest
[`Sine`](@ref) if that is shorter. Give a smaller one for smoother plots, or if the solver
could step over a brief change. The model itself is not modified.

`save` is a list of the signals to keep, such as `["x.out", "scope.in"]`. By default
every signal is kept, which can use much memory in a large model or a long run.

When a block switches, such as a `Saturation` reaching its limit, the solver finds
the time and restarts there. If blocks switch back and forth without end, it takes
short steps of `maxstep / 20` instead.

`method = "stiff"` uses a solver for models that mix very fast and very slow parts, such as a
quick actuator on a slow aircraft. The usual one, `"variable"`, must then take tiny
steps throughout. In other models `"variable"` is normally faster.

With `step`, every step has that length instead, in seconds. A run then takes a fixed
amount of work and gives the same numbers each time, as in a real-time program, but
the error is not controlled: compare with a shorter step. `method` is `"euler"`,
`"heun"` or `"rk4"`, using 1, 2 or 4 evaluations per step. The step must divide the
sample periods of the model. Switches take effect at the next step.

`from` is an [`OperatingPoint`](@ref) to begin at, found by [`findop`](@ref),
[`trim`](@ref) or [`operating_point`](@ref). It can also be an earlier result, or a saved
[`SimulationState`](@ref): the run then goes on where that one stopped, with sampled blocks, delays and noise as if
it had never stopped. Settings of blocks may have changed in between. `vcat` joins the two results:

```julia
first = simulate(model; stop = 10)
later = simulate(model; from = first, stop = 20)
whole = vcat(first, later)
```

With `pace = 1` the run keeps to real time, with `pace = 0.5` it takes twice as long, and with the usual `pace = 0` it goes as
fast as it can. This is for flying with a [`Joystick`](@ref), or working with other programs. Windows and other
usual systems can interrupt a program for some milliseconds, so it does not suit hardware that needs exact timing.

`inputs` drives the `Inport` blocks of the top diagram. It is either

- a matrix whose first column is time, with the inputs after it in the order of their blocks;
- or pairs, such as `["elevator" => (t, u), "gust" => t -> sin(2t), "flaps" => 0.1]`. For
  a vector input, `u` has one row for each time.

Values are joined by straight lines, or held until the next time with
`interpolate = false`. A time given twice makes a jump. Before the first time and after the
last, the nearest value is used. These are whole values, not changes: they replace what an
operating point says about the same input. Any other `Inport` keeps the value of the operating
point, or 0.

`after_step` is a function called after every solver step. It can stop the run
early by throwing an exception, or by returning `:stop`, which gives the result so far.
"""
simulate(model::Model; options...) = first(run_simulation(model; options...))

# One run while it goes on: the model, its links to the outside, and what is recorded.
mutable struct Simulation{F}
    const compiled::CompiledModel
    const live::LiveRun
    const links::Vector{Tuple{BlockRunner, Any}}    # blocks that exchange data with the outside
    const afterStep::F
    const driven::Vector{String}                    # the inputs that have data
    const start::Float64
    const stop::Float64
    const origin::Float64                           # sample times count from here
    const saved::Union{Nothing, Vector{Int}}        # where the signals to keep are; `nothing` for all
    const slots::Dict{String, SignalSlot}
    const given::Dict{String, String}               # names given to signals
    const ticks::Vector{Int}                        # when sampled blocks run, and at which times
    const tickTimes_s::Vector{Float64}
    nextTick::Int
    const jumps::Vector{Float64}                    # the times at which a signal may jump
    const time::Vector{Float64}                     # as recorded so far
    const values::Vector{Float64}
end

# Returns the result, the compiled model as it is at the end, and the inputs that had data.
function run_simulation(model::Model; live::Union{Nothing, LiveRun} = nothing, pace::Real = 0, options...)
    live === nothing && (live = LiveRun(pace))
    links = Tuple{BlockRunner, Any}[]
    try
        return run_linked(model, live, links; options...)
    finally
        foreach(((runner, link),) -> close_link(runner.block, link), links)
    end
end

function run_linked(model::Model, live::LiveRun, links; stop::Real,
        from = nothing, start::Real = start_of(from), reltol::Real = 1e-6,
        abstol::Real = 1e-8, maxstep::Union{Nothing, Real} = nothing,
        usual_maxstep::Real = (stop - start) / 50, save = nothing,     # the first is the user's choice
        step::Union{Nothing, Real} = nothing, method::Union{Nothing, AbstractString} = nothing,
        inputs = nothing, interpolate::Bool = true, after_step = () -> nothing)
    state = from isa SimulationResult ? final_state(from) :
            from isa SimulationState ? from : nothing
    method = something(method, step === nothing ? "variable" : "rk4")
    check_run_options(start, stop, maxstep, step, method, state)

    driven, knots = String[], Float64[]         # knots: where the slope of an input changes
    if inputs !== nothing
        model, driven = connect_inputs(model, inputs, interpolate)
        knots = filter(t -> start < t < stop, input_times(model))
    end
    compiled = compile(model)
    given = named_signals(model)
    saved, slots = choose_signals(compiled.slots, save, given)
    filter!(((_, key),) -> haskey(slots, key), given)

    t0, t1 = Float64(start), Float64(stop)
    origin = state === nothing ? t0 : state.origin
    ticks, tickTimes_s = sample_ticks(compiled.base_s, compiled.multiples, origin, t1, t0)
    # A signal may jump when a source switches, and when sampled blocks run.
    jumps = sort!(union(filter(t -> t0 < t <= t1, compiled.switchTimes_s),
        filter(>(t0), tickTimes_s)))
    simulation = Simulation(compiled, live, links, after_step, driven, t0, t1, origin,
        saved, slots, given, ticks, tickTimes_s, 1, jumps, Float64[], Float64[])

    open_links!(simulation)
    lock(live.lock) do
        live.time, live.values = simulation.time, simulation.values
        live.slots, live.names = slots, given
    end
    maxstep = something(maxstep, min(usual_maxstep, compiled.usualStep_s))
    x = state === nothing ? begin_run!(simulation, from) : continue_run!(simulation, state)
    keep_pace!(live, t0) || return finish_run(simulation, x, t0)
    return step === nothing ?
           run_variable_steps!(simulation, x, knots, method; reltol, abstol, maxstep) :
           run_fixed_steps!(simulation, x, step, method)
end

function check_run_options(start, stop, maxstep, step, method, state)
    isfinite(start) && isfinite(stop) && start < stop || throw(ArgumentError(
        "`stop` must be later than `start`, and both finite; got $start and $stop"))
    state === nothing || start == state.time ||
        throw(ArgumentError(
            "the run goes on from $(state.time) s, so it cannot start at $start s"))
    maxstep === nothing || maxstep > 0 ||
        throw(ArgumentError("`maxstep` must be positive, got $maxstep"))
    step === nothing && !(method in VARIABLE_METHODS) &&
        throw(ArgumentError(method in FIXED_METHODS ?
                            "method `$method` needs a `step`" :
                            "unknown method `$method`; use one of $(quoted_list([VARIABLE_METHODS; FIXED_METHODS]))"))
    return nothing
end

function open_links!(simulation::Simulation)
    # The package is compiled with a few runs, which should not reach other programs.
    installing = ccall(:jl_generating_output, Cint, ()) != 0
    installing && return nothing
    for runner in simulation.compiled.runners
        link = open_link(runner.block, simulation.live)
        link === nothing || push!(simulation.links, (runner, link))
    end
    return nothing
end

# Start from the initial states of the blocks, or from the operating point `from`. Returns the states.
function begin_run!(simulation::Simulation, from)
    compiled, t0 = simulation.compiled, simulation.start
    from === nothing || restore_point!(compiled, from, t0; except = simulation.driven)
    set_due!(compiled, 0)
    start_states!(compiled, t0)
    x = copy(compiled.x)
    conditions_changed!(compiled, x, t0, :decide)
    copyto!(compiled.wasOn, compiled.on)
    record_jump!(simulation, x, t0)
    return x
end

# Go on where an earlier run stopped. Returns the states.
function continue_run!(simulation::Simulation, state::SimulationState)
    compiled, t0 = simulation.compiled, simulation.start
    restore_run_state!(compiled, state; except = simulation.driven)
    set_due!(compiled, nothing)
    x = copy(compiled.x)
    # Settings that were changed since then count from now on.
    changed = conditions_changed!(compiled, x, t0)
    keep_row!(simulation, t0)
    if changed
        settle!(compiled, x, t0)
        record!(simulation, x, t0)
        finish_moment!(compiled)
    end
    return x
end

function finish_run(simulation::Simulation, x, t)
    (; compiled, time, values) = simulation
    copyto!(compiled.x, x)
    result = SimulationResult(time, reshape(values, :, length(time)), simulation.slots,
        simulation.given, capture_state(compiled, t, simulation.origin))
    return result, compiled, simulation.driven
end

# ---- Recording ----

# Add the signals, as they are now, to the result.
function keep_row!(simulation::Simulation, t)
    (; compiled, live, saved, time, values) = simulation
    lock(live.lock) do
        push!(time, t)
        append!(values, saved === nothing ? compiled.signals :
                        view(compiled.signals, saved))
        live.started = true
    end
    return nothing
end

# Evaluate the model and record it at time `t`. Just before a jump, blocks see an earlier time.
function record!(simulation::Simulation, x, t, seenByBlocks = t)
    compiled = simulation.compiled
    evaluate_outputs!(compiled, x, seenByBlocks)
    keep_row!(simulation, t)
    foreach(runner -> run_accept!(runner, t), compiled.runners)
    keep_signals!(compiled)
end

# Handle conditions that have changed. An event may change `x`, which may set off
# another, so repeat; a chain of more than a few would never end.
function settle!(compiled::CompiledModel, x, t)
    for _ in 1:10
        conditions_changed!(compiled, x, t, :decide)
        run_events!(compiled)
        compiled.x == x && return nothing   # an event or an enabled subsystem may have changed it
        copyto!(x, compiled.x)
    end
    return nothing
end

# Evaluate the model just after a jump, running the sampled blocks that are due.
function record_jump!(simulation::Simulation, x, t)
    (; compiled, links, ticks, tickTimes_s, nextTick) = simulation
    due = nextTick <= length(ticks) && tickTimes_s[nextTick] == t
    if due
        set_due!(compiled, ticks[nextTick])
        for (runner, link) in links
            runner.due[] && receive!(runner.z, runner.block, link, t)
        end
    end
    settle!(compiled, x, t)
    record!(simulation, x, t)
    if due
        for (runner, link) in links
            runner.due[] && runner.gate.active && send!(runner.block, link, runner.u, t)
        end
        update_states!(compiled)
        set_due!(compiled, nothing)
        simulation.nextTick += 1
    end
    finish_moment!(compiled)
end

# Whether to go on after a step to time `t`.
function carry_on(simulation::Simulation, t)
    simulation.afterStep() !== :stop && keep_pace!(simulation.live, t)
end

function start_of(from)
    from isa SimulationResult ? final_state(from).time :
    from isa SimulationState ? from.time : 0.0
end

# Where to find the chosen signals, and their new places when only those are kept.
choose_signals(slots, ::Nothing, given) = nothing, slots
function choose_signals(slots, names, given)
    saved, kept = Int[], Dict{String, SignalSlot}()
    for name in names
        key = haskey(given, name) ? given[name] : signal_key(slots, name)
        key === nothing && throw(ArgumentError(
            "cannot save `$name`: there is no such signal; the model has $(quoted_list(sort!(collect(keys(slots)))))"))
        slot = slots[key]
        kept[name] = SignalSlot(length(saved) .+ (1:length(slot.range)), slot.size)
        append!(saved, slot.range)
    end
    return saved, kept
end

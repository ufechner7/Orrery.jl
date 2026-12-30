# Linear models of a diagram near an operating point: docs/design/001-engine.md, section 8.

"""
    LinearModel

A linear model from [`linearise`](@ref), with the matrices `A`, `B`, `C` and `D`, the names
of its `states`, `inputs` and `outputs`, and its `poles`. All values are changes from the
operating point. `period` is 0 for a continuous model:

    x' = A x + B u            x[k+1] = A x[k] + B u[k]      (sampled every `period` s)
    y  = C x + D u            y[k]   = C x[k] + D u[k]

`StateSpace(model)` makes a block of it. [`frequency_response`](@ref) and
[`step_response`](@ref) give the numbers for plots. For control design, pass the
matrices to ControlSystems.jl: `ss(l.A, l.B, l.C, l.D)`, or with `l.period` as well.
`notes` lists anything that may make the model a poor description.
"""
struct LinearModel
    A::Matrix{Float64}
    B::Matrix{Float64}
    C::Matrix{Float64}
    D::Matrix{Float64}
    period::Float64
    states::Vector{String}
    inputs::Vector{String}
    outputs::Vector{String}
    notes::Vector{String}
end

Base.propertynames(::LinearModel) = (fieldnames(LinearModel)..., :poles)
function Base.getproperty(system::LinearModel, name::Symbol)
    name === :poles ? (isempty(system.A) ? ComplexF64[] : complex(eigvals(system.A))) :
    getfield(system, name)
end

# A pole on the edge, such as that of an integrator, does not count as stable. Rounding
# can put it on either side.
"Whether all poles are stable: left of the imaginary axis, or within the unit circle if sampled."
function is_stable(system::LinearModel)
    all(
        pole -> system.period == 0 ? real(pole) < -1e-9 * max(1, abs(pole)) :
                abs(pole) < 1 - 1e-9,
        system.poles)
end

function StateSpace(system::LinearModel)
    isempty(system.A) &&
        throw(ArgumentError("this linear model has no states; use `Gain(system.D)`"))
    return system.period == 0 ? StateSpace(system.A, system.B, system.C, system.D) :
           DiscreteStateSpace(system.A, system.B, system.C, system.D, system.period)
end

function Base.show(io::IO, system::LinearModel)
    print(io, "LinearModel(", length(system.states), " states)")
end
function Base.show(io::IO, ::MIME"text/plain", system::LinearModel)
    kind = system.period == 0 ? "continuous" : "sampled every $(neat(system.period)) s"
    lines = ["Linear model, $kind: " * join(
        (counted(length(system.states), "state"),
            counted(length(system.inputs), "input"),
            counted(length(system.outputs), "output")), ", ")]
    for (name, rows, columns) in (("A", system.states, system.states), (
        "B", system.states, system.inputs),
        ("C", system.outputs, system.states), ("D", system.outputs, system.inputs))
        matrix = getfield(system, Symbol(name))
        isempty(matrix) && continue
        if get(io, :limit, false) && maximum(size(matrix)) > 30
            push!(lines, "", "  $name: $(size(matrix, 1)) × $(size(matrix, 2)) matrix")
        else
            append!(lines, matrix_lines(name, matrix, rows, columns; width = room(io)[2]))
        end
    end
    if !isempty(system.A)
        append!(lines,
            ["", pole_lines(system; most = most_rows(io))..., "",
                is_stable(system) ? "  Stable" : "  Not stable"])
    end
    foreach(note -> push!(lines, "", "  Note: " * note), system.notes)
    print_lines(io, lines)
end

# The poles with their damping and frequency, like `damp` in MATLAB. A pair is one row.
function pole_lines(system::LinearModel; most)
    rows = map(filter(pole -> imag(pole) >= 0, system.poles)) do pole
        exponent = system.period == 0 ? pole :
                   iszero(pole) ? complex(-Inf) : log(pole) / system.period
        frequency_radps = abs(exponent)
        [
            iszero(imag(pole)) ? neat(real(pole)) :
            "$(neat(real(pole))) ± $(neat(imag(pole)))i",
            frequency_radps < 1e-9 ? "" :
            isfinite(frequency_radps) ? neat(-real(exponent) / frequency_radps) : "1", neat(frequency_radps)]
    end
    return table_lines(["Poles", "Damping", "Frequency (rad/s)"], rows; right = 2:3, most)
end

"""
    linearise(model, point = nothing)
    linearise(model, io, point = nothing)
    linearise(model, inputs, outputs; at = nothing, open_loop = false)

The [`LinearModel`](@ref) that describes small changes in the outputs caused by small
changes in the inputs. `linearize` is the same function.

By default, the inputs and outputs are the linear analysis points marked in the model. If
none is an input, the `Inport` blocks of the top diagram are used, and if none is an output,
the `Outport` blocks. `io` is a list of [`linio`](@ref) to use instead of the marked ones.

`point` says where: an [`OperatingPoint`](@ref) from [`findop`](@ref) or [`trim`](@ref), a
time to simulate to, or nothing for the start. Linear models are most meaningful at a
steady point.

The last form is a shortcut that takes the names of signals.

A change is added to the signal on an input's wire, wherever the wire leads. Feedback
stays connected, so this gives the closed loop. With `open_loop = true` the wire is cut
instead, and the input replaces what was on it: cut the controller's output to get the
plant, for example.

```julia
point = trim(model; time = 2)
plant = linearise(model, "controller.voltage", "motor.speed"; at = point, open_loop = true)
plant.poles
```

If the model has sampled blocks, they must all have the same period. The result is then
also sampled: it gives exactly what the linear parts do from one sample to the next, with
the inputs constant in between.

A `TimeDelay` is replaced by a second-order approximation, a `RateLimiter` by a plain
wire, and `Noise` by its mean. A switch, limit or comparison counts as staying as it is. States that do not connect
an input to an output are left out, and listed in `notes`.
"""
function linearise(model::Model, inputs, outputs; at = nothing, open_loop::Bool = false)
    names(value) = value isa AbstractString ? [String(value)] :
                   String[String(x) for x in value]
    inputs, outputs = names(inputs), names(outputs)
    (isempty(inputs) || isempty(outputs)) &&
        throw(ArgumentError("name at least one input and one output"))
    return linear_model(
        model, [linio.(inputs, open_loop ? "openinput" : "input");
                linio.(outputs, "output")], at)
end

function linearise(model::Model; at = nothing)
    linear_model(model, with_ports(model, model.points), at)
end
linearise(model::Model, at::Union{Nothing, Real, OperatingPoint}) = linearise(model; at)
function linearise(model::Model, io::Union{LinearPoint, AbstractVector{LinearPoint}},
        at::Union{Nothing, Real, OperatingPoint} = nothing)
    linear_model(model, with_ports(model, io isa LinearPoint ? [io] : io), at)
end

const linearize = linearise

is_input(point::LinearPoint) = POINT_TYPES[point.type].add
function is_output(point::LinearPoint)
    POINT_TYPES[point.type].before || POINT_TYPES[point.type].after
end

# Use the ports of the top diagram where the points name no input, or no output.
function with_ports(model, points)
    ports(kind, port, type) = [linio("$name.$port", type)
                               for (name, block) in zip(model.names, model.blocks)
                               if block isa kind]
    any(is_input, points) || (points = [ports(Inport, "out", "input"); points])
    any(is_output, points) || (points = [points; ports(Outport, "in", "output")])
    any(is_input, points) && any(is_output, points) ||
        throw(ArgumentError("there is no input or no output: mark " *
                            "linear analysis points, name the signals, or add `Inport` and `Outport` blocks to the top diagram"))
    return points
end

# A model at an operating point, with the points on its signals between which it is made linear.
struct LinearSetup
    compiled::CompiledModel
    time::Float64
    x0::Vector{Float64}                     # continuous and sampled states at the operating point
    z0::Vector{Float64}
    inputs::Vector{String}
    inputSlots::Vector{SignalSlot}
    inputCount::Int                         # numbers in all the inputs together
    outputs::Vector{String}
    outputSlots::Vector{SignalSlot}
    readFirst::Vector{Bool}                 # whether each output is measured before the changes
    cut::Vector{SignalSlot}                 # wires that are cut, and the values they stay at
    cutValues::Vector{Vector{Float64}}
    changes::Vector{Vector{SignalChange}}   # those of the operating point, for each runner
    firstChange::Dict{UnitRange{Int}, Any}  # signal => the first change that a point makes to it
end

function LinearSetup(model::Model, compiled::CompiledModel, points, time)
    given = named_signals(model)
    slots = [find_signal(compiled, get(given, point.signal, point.signal))
             for point in points]
    inputSlots = slots[is_input.(points)]
    allunique(slot.range for slot in inputSlots) ||
        throw(ArgumentError("the same signal is an input twice"))
    # Two points on one signal act together, such as an open input and an open output.
    cut = unique(slot
    for (point, slot) in zip(points, slots) if POINT_TYPES[point.type].cut)
    # A plain output is measured first if a cut would otherwise leave nothing to measure.
    readFirst = [POINT_TYPES[point.type].before || (slot in cut && !(slot in inputSlots))
                 for (point, slot) in zip(points, slots) if is_output(point)]
    return LinearSetup(compiled, time, copy(compiled.x), sampled_states(compiled),
        [point.signal for point in points if is_input(point)], inputSlots,
        sum(slot -> length(slot.range), inputSlots; init = 0),
        [point.signal for point in points if is_output(point)], slots[is_output.(points)],
        readFirst, cut, [compiled.signals[slot.range] for slot in cut],
        [copy(runner.changes) for runner in compiled.runners], Dict{UnitRange{Int}, Any}())
end

# Cut the wires, and add `u` to the inputs, from the next evaluation on.
function set_inputs!(setup::LinearSetup, u)
    (; compiled, firstChange) = setup
    for (runner, own) in zip(compiled.runners, setup.changes)
        resize!(runner.changes, length(own))
        copyto!(runner.changes, own)
    end
    empty!(firstChange)
    for (slot, value) in zip(setup.cut, setup.cutValues)
        firstChange[slot.range] = change_signal!(compiled, slot, value; replace = true)
    end
    from = 0
    for slot in setup.inputSlots
        part = view(u, from .+ (1:length(slot.range)))
        made = change_signal!(compiled, slot, part; replace = false)
        get!(firstChange, slot.range, made)
        from += length(slot.range)
    end
    return nothing
end

function read_outputs(setup::LinearSetup)
    values = Float64[]
    for (slot, first) in zip(setup.outputSlots, setup.readFirst)
        append!(values,
            first ? [change.before for change in setup.firstChange[slot.range]] :
            setup.compiled.signals[slot.range])
    end
    return values
end

# Neighbouring ranges of these lengths, from 1 on.
function split_ranges(lengths...)
    ends = cumsum(lengths)
    return map((stop, length) -> (stop - length + 1):stop, ends, lengths)
end

"""
The matrices `A`, `B`, `C` and `D` with all states, the sample period, or 0 if there is none, and the
numbers of the states and inputs that are exactly where something switches.
"""
function linear_matrices(setup::LinearSetup)
    (; compiled, time, x0, z0, inputCount) = setup
    conditions() = current_conditions(compiled)

    # At a sample, all blocks run: states and inputs give the outputs, the values that
    # sampled blocks hold until the next sample, and their next states.
    held = reduce(vcat,
        (findall(==(k), compiled.owner)
        for (k, runner) in enumerate(compiled.runners) if runner.every > 0);
        init = Int[])
    xPart, zPart, uPart = split_ranges(length(x0), length(z0), inputCount)
    function sample(trial)
        set_sampled_states!(compiled, view(trial, zPart))
        set_inputs!(setup, view(trial, uPart))
        set_due!(compiled, 0)
        evaluate_derivatives!(similar(x0), compiled, trial[xPart], time)
        return [compiled.dx; compiled.signals[held]; next_sampled_states(compiled);
                read_outputs(setup)]
    end
    slopes, switching = jacobian(sample, [x0; z0; zeros(inputCount)], conditions)
    rateRows, heldRows, nextRows, _ = split_ranges(length(x0), length(held), length(z0), 0)
    outputRows = (last(nextRows) + 1):size(slopes, 1)
    state, input = 1:(length(x0) + length(z0)), uPart
    C, D = slopes[outputRows, state], slopes[outputRows, input]

    if isempty(sampled_runners(compiled))
        A, B, period_s = slopes[rateRows, state], slopes[rateRows, input], 0.0
    else
        period_s = Float64(compiled.base_s * only(compiled.multiples))
        E, G, K = motion_between_samples(setup, held, period_s, conditions)
        moved = [E zeros(length(x0), length(z0)) K] + G * slopes[heldRows, :]
        A = [moved[:, state]; slopes[nextRows, state]]
        B = [moved[:, input]; slopes[nextRows, input]]
    end
    all(isfinite, slopes) && all(isfinite, A) ||
        throw(ArgumentError("a signal is infinite or undefined at this operating point"))
    return A, B, C, D, period_s, switching
end

# Between samples, only the continuous states move, while the rest is constant. Returns how their values at
# the next sample depend on those at this one, on the signals that are held, and on the inputs.
function motion_between_samples(setup::LinearSetup, held, period_s, conditions)
    (; compiled, time, x0, inputCount) = setup
    heldValues = compiled.signals[held]
    xPart, heldPart, uPart = split_ranges(length(x0), length(held), inputCount)
    function between(trial)
        set_inputs!(setup, view(trial, uPart))
        compiled.signals[held] = view(trial, heldPart)
        set_due!(compiled, nothing)
        evaluate_derivatives!(similar(x0), compiled, trial[xPart], time)
        return compiled.dx
    end
    F, _ = jacobian(between, [x0; heldValues; zeros(inputCount)], conditions)
    # The matrix exponential gives the motion over one period exactly.
    whole = exp([F * period_s; zeros(length(held) + inputCount, size(F, 2))])
    return whole[xPart, xPart], whole[xPart, heldPart], whole[xPart, uPart]
end

# Bring a model to an operating point, ready to be made linear between the points.
function LinearSetup(model::Model, points, at::Union{Nothing, Real, OperatingPoint})
    compiled = compile(model; form = linear_form)
    length(compiled.multiples) <= 1 ||
        throw(ArgumentError("the model has sampled blocks with different periods, " *
                            "$(join(Float64.(compiled.base_s .* compiled.multiples), ", ")) s, so it has no single linear model; linearise a model of one part at a time"))
    point = at isa Real ? operating_point(model; time = at) : at
    time = point === nothing ? 0.0 : Float64(point.time)
    point === nothing || restore_point!(compiled, point, time; saved = true)
    set_due!(compiled, 0)
    evaluate_outputs!(compiled, copy(compiled.x), time)
    return LinearSetup(model, compiled, points, time)
end

function linear_model(model::Model, points, at::Union{Nothing, Real, OperatingPoint})
    setup = LinearSetup(model, points, at)
    compiled = setup.compiled
    A, B, C, D, period_s, switching = linear_matrices(setup)
    states = [continuous_names(compiled); sampled_names(compiled)]
    inputs = signal_names(setup.inputs, setup.inputSlots)
    outputs = signal_names(setup.outputs, setup.outputSlots)
    notes = unique("`$name` is exactly where something switches, so this may describe one side only"
    for name in [states; inputs][switching])

    # Leave out states that do not lie between an input and an output.
    after = spread(vec(any(!iszero, B; dims = 2)), A)
    before = spread(vec(any(!iszero, C; dims = 1)), A')
    keep = after .& before
    # A state that nothing changes is only storage, such as a reset flag.
    moves(k) = k <= length(setup.x0) || any(!iszero, A[k, :])
    unused = [states[k] for k in eachindex(states) if !keep[k] && moves(k)]
    isempty(unused) ||
        push!(notes, "left out, with no effect from input to output: $(join(unused, ", "))")
    any(runner -> runner.block isa SmoothDelay, compiled.runners) &&
        push!(notes, "time delays are approximated, which is good only for slow changes")
    return LinearModel(A[keep, keep], B[keep, :], C[:, keep], D,
        period_s, states[keep], inputs, outputs, notes)
end

# Everything reached from the marked states, where A[i, k] ≠ 0 leads from k to i.
function spread(marked, A)
    while true
        more = marked .|
               [any(k -> marked[k] && !iszero(A[i, k]), axes(A, 2)) for i in axes(A, 1)]
        more == marked && return marked
        marked = more
    end
end

function signal_names(names, slots)
    reduce(vcat,
        (slot.size == () ? [name] :
         ["$name[$(join(Tuple(k), ", "))]" for k in vec(CartesianIndices(slot.size))]
        for (name, slot) in zip(names, slots));
        init = String[])
end

# A number added to an element of a signal, or put in its place, right after it is
# computed. Trimming and linearising use this to act on a wire.
mutable struct SignalChange
    const index::Int
    const value::Float64
    const replace::Bool
    before::Float64                 # the signal without this change
end

# One block with views of everything it reads and writes. Keeping the views and
# the clock here lets a block run without allocating memory.
#
# Evaluating a model has a `mode`, which matters only for blocks that a `Gate` can stop:
#   :step    no gate changes, as within a solver step
#   :decide  gates follow their signals, and blocks notice that they stop, start or go on
#   :follow  gates follow their signals, without any memory of it, for trimming and linearising
struct BlockRunner{B <: AbstractBlock, Y, X, Z, U, C}
    block::B
    y::Y
    dx::X
    x::X
    z::Z
    znext::Z
    u::U
    clock::Base.RefValue{Float64}
    every::Int                      # ticks between samples, 0 if continuous, -1 if at each trigger
    on::C                           # its conditions now
    due::Base.RefValue{Bool}        # whether to run now; always true unless sampled
    signals::Vector{Float64}        # the storage that `y` is part of
    changes::Vector{SignalChange}   # made to the outputs, normally none
    gate::Gate                      # whether it runs at all
    range::UnitRange{Int}           # its outputs in the storage
    kept::Vector{Float64}           # all signals as last recorded
    starting::Base.RefValue{Bool}   # it has not run yet, or not since a reset
    fresh::Base.RefValue{Bool}      # its conditions have not been evaluated since
end

# A block that does not run keeps its last outputs, which stay in storage.
function run_outputs!(runner::BlockRunner, mode::Symbol)
    if !runner.gate.active
        if is_reset_output(runner.block) && !runner.gate.on
            fill!(view(runner.signals, runner.range), 0)
        elseif mode === :follow
            copyto!(runner.signals, first(runner.range), runner.kept,
                first(runner.range), length(runner.range))
            change_outputs!(runner)
        end
        return nothing
    end
    runner.due[] || return nothing
    compute_outputs!(runner)
    if mode === :decide && runner.starting[]
        start!(runner.x, runner.z, runner.block, runner.u, runner.clock[])
        compute_outputs!(runner)
        runner.starting[], runner.fresh[] = false, true
    end
    return nothing
end

function compute_outputs!(runner::BlockRunner)
    outputs!(runner.y, runner.block, runner.x, runner.z, runner.u, runner.clock[])
    change_outputs!(runner)
end
function change_outputs!(runner::BlockRunner)
    for change in runner.changes
        change.before = runner.signals[change.index]
        runner.signals[change.index] = change.replace ? change.value :
                                       change.before + change.value
    end
    return nothing
end

# This runs before every block that the gate controls.
function run_outputs!(runner::BlockRunner{GateControl}, mode::Symbol)
    mode === :step && return nothing
    gate, outer, positive = runner.block.gate, runner.gate.active, runner.u[1][] > 0
    if mode === :follow
        gate.on = positive && !is_triggered(gate)
        gate.active = outer && gate.on
        return nothing
    end
    wasActive = gate.active
    if outer && is_triggered(gate)
        gate.on = !gate.first && positive != gate.before &&
                  (gate.runs === :either || gate.runs === (positive ? :rising : :falling))
    elseif outer
        # States from an operating point are not reset when a run begins.
        positive && !gate.on && !gate.first && gate.resetsStates && reset_members!(gate)
        gate.on, gate.first = positive, false
    end
    gate.active = outer && gate.on
    if gate.active && !wasActive
        timeOff_s = runner.clock[] - gate.stopped_s
        timeOff_s > 0 && foreach(member -> resume_block!(member, timeOff_s), gate.members)
    elseif wasActive && !gate.active
        gate.stopped_s = runner.clock[]
        # The solver may have tried values since the last time that counted.
        foreach(
            member -> copyto!(
                member.signals, first(member.range), member.kept,
                first(member.range), length(member.range)), gate.members)
    end
    return nothing
end

resume_block!(runner::BlockRunner, timeOff_s) = resume!(runner.z, runner.block, timeOff_s)

reset_members!(gate::Gate) = foreach(reset_block!, gate.members)
function reset_block!(runner::BlockRunner)
    copyto!(runner.x, initial_continuous(runner.block))
    z = initial_discrete(runner.block)
    length(z) == length(runner.z) || resize!(runner.z, length(z))
    copyto!(runner.z, z)
    runner.starting[] = true
    return nothing
end
function reset_block!(runner::BlockRunner{GateControl})
    gate = runner.block.gate
    gate.on, gate.active, gate.first = false, false, true
    reset_members!(gate)
end

function run_derivatives!(runner::BlockRunner)
    (
        runner.gate.active && derivatives!(
            runner.dx, runner.block, runner.x, runner.z, runner.u, runner.clock[]);
        nothing)
end

# Values of a block that does not run stay constant, so they have no turns.
function run_turning!(runner::BlockRunner, values)
    fill!(values, 0)
    runner.gate.active &&
        turning_values!(values, runner.block, runner.z, runner.u, runner.clock[])
    return nothing
end

# Nothing happens in a block that does not run, nor when it starts.
function run_conditions!(runner::BlockRunner, wasOn, mode)
    runner.gate.active || return (copyto!(runner.on, wasOn); nothing)
    conditions!(runner.on, runner.block, runner.x, runner.z, runner.u, runner.clock[])
    if mode === :decide && runner.fresh[]
        copyto!(wasOn, runner.on)
        runner.fresh[] = false
    end
    return nothing
end
function run_event!(runner::BlockRunner, k)
    (event!(runner.x, runner.block, k, runner.on[k], runner.z, runner.u, runner.clock[]);
        nothing)
end
function run_trial!(runner::BlockRunner, wasOn)
    (runner.gate.active && trial_state!(runner.x, runner.block, wasOn); nothing)
end
function run_accept!(runner::BlockRunner, t)
    (
        runner.every == 0 && runner.gate.active &&
            accept!(runner.z, runner.block, runner.x, runner.u, t);
        nothing)
end

function run_update!(runner::BlockRunner)
    runner.every != 0 && runner.due[] && runner.gate.active || return nothing
    update!(runner.znext, runner.block, runner.x, runner.z, runner.u, runner.clock[])
    copyto!(runner.z, runner.znext)
    return nothing
end

# Where a port's signal is stored.
struct SignalSlot
    range::UnitRange{Int}
    size::Dims
end

# A model prepared for simulation: docs/design/001-engine.md, section 3.
struct CompiledModel
    runners::Vector{BlockRunner}      # in execution order
    signals::Vector{Float64}          # every block output
    x::Vector{Float64}                # continuous states of all blocks
    dx::Vector{Float64}
    clock::Base.RefValue{Float64}
    slots::Dict{String, SignalSlot}    # "block.port" => storage
    switchTimes_s::Vector{Float64}   # sorted
    base_s::Rational{Int}             # seconds per tick
    multiples::Vector{Int}            # the different sample periods, in ticks
    on::Vector{Bool}                  # conditions of all blocks, as last evaluated
    wasOn::Vector{Bool}              # the same, after the last event
    watchers::Vector{Tuple{BlockRunner, UnitRange{Int}}}   # blocks with conditions
    turning::Vector{Float64}          # values whose turns matter, as last evaluated
    turners::Vector{Tuple{BlockRunner, UnitRange{Int}}}    # blocks with such values
    largestStep_s::Float64
    usualStep_s::Float64              # the longest one if the user does not choose
    names::Vector{String}             # of the block of each runner
    owner::Vector{Int}                # the runner that computes each signal
    kept::Vector{Float64}             # all signals as last recorded
    controls::Vector{BlockRunner}     # those of the gates, outer ones first
    usualMode::Symbol                # see `BlockRunner`
end

# `form` is applied to every block: `linear_form` when trimming or linearising.
function compile(model::Model; form = identity)
    check_model(model)
    model, aliases = flatten(model)
    if form !== identity
        model = copy(model)
        map!(form, model.blocks, model.blocks)
    end
    periods = unique(sample_time(block).period
    for block in model.blocks if sample_time(block) isa Periodic)
    base_s, multiples = common_ticks(periods)

    # Assign storage for outputs and states, in the order blocks were added.
    outputSlots = Dict{PortIndex, SignalSlot}()
    signalCount = 0
    for (i, block) in enumerate(model.blocks), (j, port) in enumerate(outports(block))

        outputSlots[(i, j)] = SignalSlot(signalCount .+ (1:prod(port.size)), port.size)
        signalCount += prod(port.size)
    end
    signals = zeros(signalCount)

    x = Float64[]
    stateRanges = map(model.blocks) do block
        firstState = length(x) + 1
        append!(x, initial_continuous(block))
        firstState:length(x)
    end
    dx = zero(x)
    on = Bool[]
    conditionRanges = map(model.blocks) do block
        firstCondition = length(on) + 1
        append!(on, fill(false, condition_count(block)))
        firstCondition:length(on)
    end
    clock = Ref(0.0)

    runners = BlockRunner[]
    watchers = Tuple{BlockRunner, UnitRange{Int}}[]
    turning, turners = Float64[], Tuple{BlockRunner, UnitRange{Int}}[]
    order, owner = sorted_blocks(model), zeros(Int, signalCount)
    kept, always = zero(signals), always_on()
    for i in order
        block, range = model.blocks[i], stateRanges[i]
        y = ntuple(j -> port_view(signals, outputSlots[(i, j)]), length(outports(block)))
        u = ntuple(j -> port_view(signals, outputSlots[model.sources[(i, j)]]), length(inports(block)))
        rate, z = sample_time(block), copy(initial_discrete(block))
        every = rate isa Periodic ? multiples[findfirst(==(rate.period), periods)] :
                rate isa Triggered ? -1 : 0
        gate = haskey(model.gates, i) ? model.blocks[model.gates[i]].gate : always
        ranges = [outputSlots[(i, j)].range for j in eachindex(outports(block))]
        push!(runners,
            BlockRunner(block, y, view(dx, range), view(x, range),
                z, copy(z), u, clock, every,
                view(on, conditionRanges[i]), Ref(every <= 0), signals, SignalChange[], gate,
                isempty(ranges) ? (1:0) : first(ranges[1]):last(ranges[end]), kept, Ref(true), Ref(false)))
        gate === always || push!(gate.members, runners[end])
        foreach(j -> owner[outputSlots[(i, j)].range] .= length(runners), eachindex(outports(block)))
        isempty(conditionRanges[i]) || push!(watchers, (runners[end], conditionRanges[i]))
        if every == 0 && turn_count(block) > 0
            append!(turning, zeros(turn_count(block)))
            push!(turners, (
                runners[end], (length(turning) - turn_count(block) + 1):length(turning)))
        end
    end

    # An input is stored where its source is. If a block has an input and an
    # output of the same name, the output takes the name.
    slots = Dict{String, SignalSlot}()
    for (i, block) in enumerate(model.blocks)
        for (j, port) in enumerate(inports(block))
            slots["$(model.names[i]).$(port.name)"] = outputSlots[model.sources[(i, j)]]
        end
        for (j, port) in enumerate(outports(block))
            slots["$(model.names[i]).$(port.name)"] = outputSlots[(i, j)]
        end
    end

    for (name, source) in aliases
        slots[name] = outputSlots[source]
    end

    times = Float64[t for block in model.blocks for t in switch_times(block)]
    return CompiledModel(
        runners, signals, x, dx, clock, slots, sort!(unique!(times)), base_s, multiples,
        on, copy(on), watchers, turning, turners,
        minimum(largest_step, model.blocks; init = Inf),
        minimum(usual_step, model.blocks; init = Inf),
        model.names[order], owner, kept, filter(runner -> runner.block isa GateControl, runners),
        form === identity ? :step : :follow)
end

port_view(signals, slot::SignalSlot) = port_view(signals, slot.range, slot.size)
port_view(signals, range, ::Tuple{}) = view(signals, first(range))
port_view(signals, range, ::Dims{1}) = view(signals, range)
port_view(signals, range, size::Dims{2}) = reshape(view(signals, range), size)

function evaluate_outputs!(compiled::CompiledModel, x, t, mode = compiled.usualMode)
    copyto!(compiled.x, x)
    compiled.clock[] = t
    for runner in compiled.runners
        run_outputs!(runner, mode)
    end
    return nothing
end

# With `trying`, `x` is only a guess inside a step, made before any event is handled.
function evaluate_derivatives!(dx, compiled::CompiledModel, x, t; trying = false)
    evaluate_outputs!(compiled, x, t)
    if trying
        for (runner, range) in compiled.watchers
            run_trial!(runner, view(compiled.wasOn, range))
        end
    end
    fill!(compiled.dx, 0)
    foreach(run_derivatives!, compiled.runners)
    copyto!(dx, compiled.dx)
    return nothing
end

# Let blocks set their states from the first inputs. Needs all sampled blocks to be due.
function start_states!(compiled::CompiledModel, t)
    foreach(runner -> runner.block.gate.stopped_s = t, compiled.controls)
    evaluate_outputs!(compiled, copy(compiled.x), t, :decide)
end

# Remember the signals, so that a subsystem that stops can keep the last ones.
function keep_signals!(compiled::CompiledModel)
    (isempty(compiled.controls) || copyto!(compiled.kept, compiled.signals); nothing)
end

# Called when all is done at a moment when a gate may have changed. A triggered subsystem
# ran just for this moment, so its blocks now get their next state, and it stops.
function finish_moment!(compiled::CompiledModel)
    any(runner -> is_triggered(runner.block.gate), compiled.controls) || return
    foreach(runner -> runner.every < 0 && run_update!(runner), compiled.runners)
    for runner in compiled.controls
        gate = runner.block.gate
        runner.gate.active && ((gate.before, gate.first) = (runner.u[1][] > 0, false))
    end
    for runner in compiled.controls
        gate = runner.block.gate
        is_triggered(gate) && (gate.on = false)
        wasActive, gate.active = gate.active, runner.gate.active && gate.on
        wasActive && !gate.active && (gate.stopped_s = compiled.clock[])
    end
end

# Change the elements of a signal from the next evaluation on. Returns the changes.
function change_signal!(compiled::CompiledModel, slot::SignalSlot, values; replace)
    return map(slot.range, values) do i, value
        change = SignalChange(i, value, replace, 0.0)
        push!(compiled.runners[compiled.owner[i]].changes, change)
        change
    end
end

function find_signal(compiled::CompiledModel, name)
    key = signal_key(compiled.slots, name)
    key === nothing && throw(ArgumentError(
        "no signal named `$name`; the model has $(quoted_list(sort!(collect(keys(compiled.slots)))))"))
    return compiled.slots[key]
end

# Evaluate the model and all conditions. Returns whether any has changed.
function conditions_changed!(compiled::CompiledModel, x, t, mode = compiled.usualMode)
    evaluate_outputs!(compiled, x, t, mode)
    return current_conditions(compiled, mode) != compiled.wasOn
end

# Evaluate the model and the values whose turns matter.
function turning_values!(compiled::CompiledModel, x, t)
    evaluate_outputs!(compiled, x, t)
    foreach(((runner, range),) -> run_turning!(runner, view(compiled.turning, range)), compiled.turners)
    return compiled.turning
end

# All conditions, now. The model must have been evaluated.
function current_conditions(compiled::CompiledModel, mode = compiled.usualMode)
    for (runner, range) in compiled.watchers
        run_conditions!(runner, view(compiled.wasOn, range), mode)
    end
    return compiled.on
end

# Tell blocks about conditions that changed. Returns whether any did.
function run_events!(compiled::CompiledModel)
    for (runner, range) in compiled.watchers, (k, i) in enumerate(range)

        compiled.on[i] == compiled.wasOn[i] || run_event!(runner, k)
    end
    changed = compiled.on != compiled.wasOn
    copyto!(compiled.wasOn, compiled.on)
    return changed
end

# Choose which sampled blocks run at this tick, or none of them for `nothing`.
function set_due!(compiled::CompiledModel, tick)
    for runner in compiled.runners
        runner.every > 0 && (runner.due[] = tick !== nothing && tick % runner.every == 0)
    end
end

# Give all due blocks their next state. They read only signals and their own state,
# neither of which changes here, so the order of blocks does not matter.
function update_states!(compiled::CompiledModel)
    foreach(runner -> runner.every > 0 && run_update!(runner), compiled.runners)
end

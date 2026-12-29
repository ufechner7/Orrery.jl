# The contract between blocks and the engine: docs/design/001-engine.md, section 1.

"""
    AbstractBlock

Supertype of all blocks. A block is an immutable struct holding its parameters.

To write a block, extend the functions it needs: `inports`, `outports`,
`feedthrough`, `sample_time`, `initial_continuous`, `initial_discrete`,
`switch_times`, `outputs!`, `derivatives!` and `update!`. Blocks that switch or need
the past can also use `condition_count`, `conditions!`, `event!`, `turn_count`,
`turning_values!`, `start!`, `accept!`, `resume!`, `largest_step` and `usual_step`. They are not exported, so extend them
as `SimulationLink.outputs!(...) = ...`. Use [`check_block`](@ref) to test the result.
"""
abstract type AbstractBlock end

"""
    Port(name; size = (), unit = "", frame = "", bus = "")

An input or output of a block. `size` is `()` for a scalar, `(3,)` for a
3-vector, `(3, 3)` for a matrix. An empty `unit`, `frame` or `bus` means undeclared.
`bus` lists the signals joined in a vector, as written by [`BusCreator`](@ref).
"""
struct Port{N}
    name::Symbol
    size::Dims{N}
    unit::String
    frame::String
    bus::String

    function Port(
            name::Symbol; size::Dims{N} = (), unit = "", frame = "", bus = "") where {N}
        N <= 2 || throw(ArgumentError(
            "port `$name` has $N dimensions; signals are scalars, vectors or matrices"))
        all(>(0), size) || throw(ArgumentError(
            "port `$name` has size $size; every dimension must be at least 1"))
        return new{N}(name, size, unit, frame, bus)
    end
end

describe_size(::Tuple{}) = "scalar"
describe_size(dims::Dims{1}) = "$(dims[1])-element vector"
describe_size(dims::Dims) = "$(join(dims, '×')) matrix"

abstract type SampleTime end

"Sample time of a block that is evaluated continuously."
struct Continuous <: SampleTime end

"""
    Periodic(period)

Sample time of a block that runs every `period` seconds. The period is stored as
an exact fraction, so `Periodic(0.01)` means exactly `1//100`.
"""
struct Periodic <: SampleTime
    period::Rational{Int}

    function Periodic(period::Real)
        isfinite(period) && period > 0 || throw(ArgumentError(
            "sample period must be positive and finite, got $period"))
        exact = period isa AbstractFloat ? rationalize(Int, period) : Rational{Int}(period)
        exact > 0 || throw(ArgumentError("sample period $period is too small"))
        return new(exact)
    end
end

"""
    Triggered()

Sample time of a block that runs once each time the triggered [`Subsystem`](@ref) around it does.
"""
struct Triggered <: SampleTime end

# As in the settings of a block, where 0 means at each trigger.
periodic_or_triggered(period::Real) = iszero(period) ? Triggered() : Periodic(period)
period_of(rate::Periodic) = Float64(rate.period)
period_of(::SampleTime) = 0.0

"Input ports of a block, as a tuple of [`Port`](@ref)."
inports(::AbstractBlock) = ()

"Output ports of a block, as a tuple of [`Port`](@ref)."
outports(::AbstractBlock) = ()

"""
For each input, whether any output depends on it immediately. `outputs!` must not
read an input marked `false`. The default, `true` for all, is always safe.
"""
feedthrough(block::AbstractBlock) = map(_ -> true, inports(block))

"When a block runs: [`Continuous`](@ref), [`Periodic`](@ref) or [`Triggered`](@ref)."
sample_time(::AbstractBlock) = Continuous()

"Starting continuous state, as a vector."
initial_continuous(::AbstractBlock) = Float64[]

"Starting discrete state, as a vector."
initial_discrete(::AbstractBlock) = Float64[]

"""
Times, in seconds, at which the outputs jump or change formula, as a tuple. The
solver stops at each one, so that the change happens exactly on time.
"""
switch_times(::AbstractBlock) = ()

"""
    outputs!(y, block, x, z, u, t)

Write the outputs. `y` and `u` hold one array per port; a scalar port is a
zero-dimensional array, read and written as `u[1][]`. `x` and `z` are the
continuous and discrete states. Must have no side effects.
"""
outputs!(y, ::AbstractBlock, x, z, u, t) = nothing

"""
    derivatives!(dx, block, x, z, u, t)

Write the rate of change of the continuous state. Must have no side effects.
"""
derivatives!(dx, ::AbstractBlock, x, z, u, t) = nothing

"""
    update!(znext, block, x, z, u, t)

Write the next discrete state. Keeps the current one by default.
"""
update!(znext, ::AbstractBlock, x, z, u, t) = (copyto!(znext, z); nothing)

# ---- Events ----

"""
Number of conditions a block watches. An event happens whenever one changes: the
solver finds the time, stops there and restarts. Blocks whose outputs jump or bend
should watch the reason, so that the solver does not step across it.
"""
condition_count(::AbstractBlock) = 0

"""
    conditions!(on, block, x, z, u, t)

Write whether each condition holds, as a `Bool`. It may read any input.
"""
conditions!(on, ::AbstractBlock, x, z, u, t) = nothing

"""
    event!(x, block, k, on, z, u, t)

Called when condition `k` has changed to `on`. May change the continuous state `x`.
"""
event!(x, ::AbstractBlock, k, on, z, u, t) = nothing

"""
Number of values a block watches for a turn. The solver also stops where one of them has a highest or lowest
point within a step. For blocks that remember how far their input went.
"""
turn_count(::AbstractBlock) = 0

"""
    turning_values!(values, block, z, u, t)

Write the values whose turns matter. They must change smoothly between events.
"""
turning_values!(values, ::AbstractBlock, z, u, t) = nothing

# ---- The start, and the past ----

"""
    start!(x, z, block, u, t)

Called once when the run starts, to set states that depend on the first inputs. Only
feedthrough inputs may be read. In an enabled or triggered [`Subsystem`](@ref) it is called when
that first runs, and again whenever its states are reset.
"""
start!(x, z, ::AbstractBlock, u, t) = nothing

"""
    accept!(z, block, x, u, t)

Called for a continuous block after every step the solver has completed, and on both
sides of every jump. It may change `z`, and even its length, to remember the past.
"""
accept!(z, ::AbstractBlock, x, u, t) = nothing

"""
    resume!(z, block, time_off)

Called when the enabled [`Subsystem`](@ref) around a block runs again, after `time_off` seconds. A
block that remembers times must move them on by that much, as if no time had passed.
"""
resume!(z, ::AbstractBlock, timeOff_s) = nothing

"""
    linear_form(block)

The block to use in place of this one when a model is trimmed or linearised. Blocks
that depend on the past need one without that memory.
"""
linear_form(block::AbstractBlock) = block

"""
    keep_state(block, x, z, y, u)

The states `(x, z)` that `linear_form(block)` has when this block has these states,
outputs and inputs.
"""
keep_state(::AbstractBlock, x, z, y, u) = copy(x), copy(z)

"""
    restore_state!(x, z, block, saved_x, saved_z, t)

The opposite of `keep_state`, for a run that begins at time `t`.
"""
function restore_state!(x, z, ::AbstractBlock, savedX, savedZ, t)
    copyto!(x, savedX)
    copyto!(z, savedZ)
    return nothing
end

"""
How many of the discrete states mean something to a user. Any others come after them.
"""
main_states(block::AbstractBlock) = length(initial_discrete(block))

"Move states to the nearest ones allowed, such as within the limits of an integrator."
limit_state!(x, ::AbstractBlock) = nothing

# Change a state that the solver is only trying, where it would look like an event that
# has not been handled yet. `wasOn` has the block's conditions after the last event.
trial_state!(x, ::AbstractBlock, wasOn) = nothing

# ---- The world outside the model ----

"""
    open_link(block, live)

Called when a run starts, for a sampled block that exchanges data with something outside the model. Returns
what the block needs for that, such as a socket, or `nothing` if it has no link.
"""
open_link(::AbstractBlock, live) = nothing

"Called with what `open_link` returned when the run ends, also after an error."
close_link(::AbstractBlock, link) = nothing

"""
    receive!(z, block, link, t)

Called once at each sample, before the outputs. Writes what has arrived to the discrete state `z`.
"""
receive!(z, ::AbstractBlock, link, t) = nothing

"""
    send!(block, link, u, t)

Called once at each sample, when all signals are known. Sends the inputs `u`.
"""
send!(::AbstractBlock, link, u, t) = nothing

"The longest step, in seconds, the solver may take because of this block."
largest_step(::AbstractBlock) = Inf

"""
The longest step, in seconds, that shows the signal of this block well. It limits the usual `maxstep`, but
not one that the user gives, nor a fixed `step`.
"""
usual_step(::AbstractBlock) = Inf

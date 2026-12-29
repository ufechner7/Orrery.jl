# Parameters are stored as floating point, and arrays are copied so that later
# changes to the caller's array cannot alter the block.
parameter(value::Real) = float(value)
parameter(value::AbstractArray{<:Real}) = float.(value)

"""
    Constant(value)

Outputs `value`, a scalar, vector or matrix.

Ports: output `out`, the size of `value`.
"""
struct Constant{V} <: AbstractBlock
    value::V

    function Constant(value::Union{Real, AbstractArray{<:Real}})
        converted = parameter(value)
        return new{typeof(converted)}(converted)
    end
end

outports(block::Constant) = (Port(:out; size = size(block.value)),)

outputs!(y, block::Constant, x, z, u, t) = (y[1] .= block.value; nothing)

"""
    Gain(k; size = ())
    Gain(K; size = (n,))

Multiplies its input by a constant.

- A scalar `k` multiplies every element of an input of the given `size`.
- An `m × n` matrix `K` gives the matrix product `K * u`. The input is an
  `n`-element vector unless `size = (n, p)` makes it a matrix.

To scale each element of a vector differently, use a diagonal matrix:
`Gain(Diagonal([1, 2, 3]))`, with `Diagonal` from `LinearAlgebra`.

Ports: input `in` and output `out`.
"""
struct Gain{K, N} <: AbstractBlock
    k::K
    insize::Dims{N}
    outsize::Dims{N}

    function Gain(k::Real; size::Dims{N} = ()) where {N}
        converted = parameter(k)
        return new{typeof(converted), N}(converted, size, size)
    end

    function Gain(k::AbstractMatrix{<:Real}; size::Dims{N} = (Base.size(k, 2),)) where {N}
        rows, columns = Base.size(k)
        N in (1, 2) && size[1] == columns || throw(ArgumentError(
            "a $(describe_size((rows, columns))) gain cannot multiply a " *
            "$(describe_size(size)) input; the input needs $columns row(s)"))
        converted = parameter(k)
        return new{typeof(converted), N}(converted, size, (rows, Base.tail(size)...))
    end
end

function Gain(::AbstractVector; options...)
    throw(ArgumentError(
        "a gain must be a scalar or a matrix; to scale each element of a vector, use `Gain(Diagonal(k))`"))
end

inports(block::Gain) = (Port(:in; size = block.insize),)
outports(block::Gain) = (Port(:out; size = block.outsize),)

outputs!(y, block::Gain{<:Real}, x, z, u, t) = (y[1] .= block.k .* u[1]; nothing)
function outputs!(y, block::Gain{<:AbstractMatrix}, x, z, u, t)
    (mul!(y[1], block.k, u[1]); nothing)
end

"""
    Integrator(x0 = 0.0; lower = -Inf, upper = Inf, reset = "none")

Integrates its input over time, element by element, starting from `x0`.

The output stays between `lower` and `upper`, and leaves a limit as soon as the input
changes sign, so there is no windup.

`reset` adds an input that sets the output back to `x0`: when it `"rising"` becomes
positive, `"falling"` stops being positive, or `"either"`.

Ports: input `in` and output `out`, both the size of `x0`, and the scalar input
`reset` if used.
"""
struct Integrator{V} <: AbstractBlock
    x0::V
    lower::Float64
    upper::Float64
    reset::Symbol

    function Integrator(x0::Union{Real, AbstractArray{<:Real}} = 0.0; lower::Real = -Inf,
            upper::Real = Inf, reset::Union{Symbol, AbstractString} = "none")
        converted = parameter(x0)
        check_limits(converted, lower, upper)
        return new{typeof(converted)}(converted, lower, upper, check_reset(reset))
    end
end

function check_limits(x0, lower, upper)
    lower < upper ||
        throw(ArgumentError("the lower limit must be below the upper limit; got $lower and $upper"))
    all(value -> lower <= value <= upper, x0) || throw(ArgumentError(
        "the starting value must be within the limits, $lower to $upper"))
end

const RESETS = ["none", "rising", "falling", "either"]
function check_reset(reset)
    string(reset) in RESETS ? Symbol(reset) :
    throw(ArgumentError("`reset` must be one of $(quoted_list(RESETS)); got `$reset`"))
end

function limit_state!(x, block::Integrator)
    (has_limits(block) && clamp!(x, block.lower, block.upper); nothing)
end
has_limits(block::Integrator) = isfinite(block.lower) || isfinite(block.upper)
has_reset(block) = block.reset !== :none
# Whether a reset signal that has just become positive, or stopped, causes a reset.
function resets(block, positive)
    block.reset === :either || block.reset === (positive ? :rising : :falling)
end

reset_ports(block) = has_reset(block) ? (Port(:reset),) : ()
inports(block::Integrator) = (Port(:in; size = size(block.x0)), reset_ports(block)...)
outports(block::Integrator) = (Port(:out; size = size(block.x0)),)
feedthrough(block::Integrator) = map(_ -> false, inports(block))
initial_continuous(block::Integrator) = [value for value in vec(collect(block.x0))]

function outputs!(y, block::Integrator, x, z, u, t)
    (
        has_limits(block) ? map!(value -> clamp(value, block.lower, block.upper), y[1], x) :
        copyto!(y[1], x);
        nothing)
end

function derivatives!(dx, block::Integrator, x, z, u, t)
    copyto!(dx, u[1])
    has_limits(block) || return nothing
    for k in eachindex(x)
        held(block, x[k], dx[k]) && (dx[k] = 0)
    end
    return nothing
end

# Whether the input pushes against a limit. `event!` puts the state exactly on the
# limit. Beyond it, the solver is only trying a step, and must see the smooth motion to
# find when the limit was reached.
function held(block::Integrator, x, rate)
    x == block.upper && rate > 0 || x == block.lower && rate < 0
end

# So a step that is being tried and happens to land exactly on a limit must go just past it.
# Otherwise the motion would seem to stop suddenly, and the solver would creep up to the limit.
function trial_state!(x, block::Integrator, wasOn)
    has_limits(block) || return nothing
    for k in eachindex(x)
        x[k] == block.lower && !wasOn[3k - 2] && (x[k] = prevfloat(block.lower))
        x[k] == block.upper && !wasOn[3k - 1] && (x[k] = nextfloat(block.upper))
    end
    return nothing
end

# Conditions for each element: at its lower limit, at its upper limit, and held there.
# Then the reset signal.
limit_conditions(block::Integrator) = has_limits(block) ? 3 * length(block.x0) : 0
condition_count(block::Integrator) = limit_conditions(block) + has_reset(block)

function conditions!(on, block::Integrator, x, z, u, t)
    if has_limits(block)
        for k in eachindex(x)
            on[3k - 2], on[3k - 1], on[3k] = x[k] <= block.lower, x[k] >= block.upper,
            held(block, x[k], u[1][k])
        end
    end
    has_reset(block) && (on[end] = u[end][] > 0)
    return nothing
end

function event!(x, block::Integrator, k, on, z, u, t)
    if k > limit_conditions(block)
        resets(block, on) && copyto!(x, block.x0)
    elseif on && k % 3 != 0      # land exactly on the limit
        x[(k + 2) ÷ 3] = k % 3 == 1 ? block.lower : block.upper
    end
    return nothing
end

"""
    Step(; time = 1.0, before = 0.0, after = 1.0)

Outputs `before` until `time` seconds, then `after`. Both can be scalars,
vectors or matrices, and must have the same size.

Ports: output `out`, the size of `before`.
"""
struct Step{V, W} <: AbstractBlock
    time::Float64
    before::V
    after::W

    function Step(; time::Real = 1.0, before::Union{Real, AbstractArray{<:Real}} = 0.0,
            after::Union{Real, AbstractArray{<:Real}} = 1.0)
        isfinite(time) || throw(ArgumentError("step time must be finite, got $time"))
        size(before) == size(after) || throw(ArgumentError(
            "`before` and `after` have different sizes, $(size(before)) and $(size(after))"))
        first, last = parameter(before), parameter(after)
        return new{typeof(first), typeof(last)}(time, first, last)
    end
end

outports(block::Step) = (Port(:out; size = size(block.before)),)
switch_times(block::Step) = (block.time,)

function outputs!(y, block::Step, x, z, u, t)
    if t < block.time
        y[1] .= block.before
    else
        y[1] .= block.after
    end
    return nothing
end

"""
    Clock()

Outputs the time in seconds.

Ports: output `out`, a scalar.
"""
struct Clock <: AbstractBlock end

outports(::Clock) = (Port(:out),)
outputs!(y, ::Clock, x, z, u, t) = (y[1][] = t; nothing)

"""
    Sine(; amplitude = 1.0, frequency = 1.0, phase = 0.0, bias = 0.0)

Outputs `amplitude * sin(frequency * t + phase) + bias`. The frequency is in
radians per second (use `2π * f` for `f` in hertz) and the phase in radians.

Unless `simulate` is given a `maxstep` or a `step`, no step is longer than a tenth of a cycle.

Ports: output `out`, a scalar.
"""
struct Sine{T <: Real} <: AbstractBlock
    amplitude::T
    frequency::T
    phase::T
    bias::T

    function Sine(; amplitude::Real = 1.0, frequency::Real = 1.0, phase::Real = 0.0,
            bias::Real = 0.0)
        values = promote(map(parameter, (amplitude, frequency, phase, bias))...)
        return new{eltype(values)}(values...)
    end
end

outports(::Sine) = (Port(:out),)

function outputs!(y, block::Sine, x, z, u, t)
    y[1][] = block.amplitude * sin(block.frequency * t + block.phase) + block.bias
    return nothing
end
# A constant has no cycle.
function usual_step(block::Sine)
    block.amplitude == 0 ? Inf : 0.1 * 2π / abs(Float64(block.frequency))
end

"""
    Scope(; size = ())
    Scope(n; size = (), layout = "overlay", labels = "")
    Scope(sizes...; layout = "overlay", labels = "")

Marks signals to look at together. `Scope(3)` takes three, and `Scope((3,), ())` a 3-vector and a
scalar. In the editor its window shows them in one plot, or with `layout = "separate"` in one below
the other. `labels` names them, as in `"target, speed"`; without it they have the names of the
signals connected.

Read them from a result as `result["name.in"]`, or `result["name.in2"]` if there are several.
Every signal is recorded, so a scope is a convenience, not a requirement.

Ports: input `in`, or inputs `in1`, `in2`, … if there are several.
"""
struct Scope{S <: Tuple} <: AbstractBlock
    sizes::S
    layout::String
    labels::Vector{String}

    function Scope(sizes::Dims...; layout::AbstractString = "overlay", labels::AbstractString = "")
        layout in LAYOUTS ||
            throw(ArgumentError("`layout` must be one of $(quoted_list(LAYOUTS)); got `$layout`"))
        names = isempty(strip(labels)) ? String[] :
                String[strip(name) for name in split(labels, ',')]
        length(names) in (0, length(sizes)) || throw(ArgumentError(
            "give one label for each input, separated by commas: there are $(length(names)) for $(length(sizes)) input(s)"))
        return new{typeof(sizes)}(sizes, layout, names)
    end
end
function Scope(count::Integer; size::Dims = (), options...)
    count >= 1 || throw(ArgumentError("a scope needs at least one input"))
    return Scope(ntuple(_ -> size, count)...; options...)
end
Scope(; size::Dims = (), options...) = Scope(size; options...)

const LAYOUTS = ["overlay", "separate"]

function inports(block::Scope)
    length(block.sizes) == 1 ? (Port(:in; size = only(block.sizes)),) :
    numbered_ports(:in, block.sizes)
end

"""
    ToWorkspace(variable; size = ())

Marks a signal to keep. After a run in the editor, the Julia workspace has a variable
of this name holding `time` and `values`, replacing any earlier value. In code, read
the signal from the result instead.

Ports: input `in`, of the given `size`.
"""
struct ToWorkspace{N} <: AbstractBlock
    variable::String
    size::Dims{N}

    function ToWorkspace(variable::AbstractString; size::Dims{N} = ()) where {N}
        Base.isidentifier(variable) ||
            throw(ArgumentError("$(repr(variable)) is not a valid variable name"))
        return new{N}(variable, size)
    end
end

inports(block::ToWorkspace) = (Port(:in; size = block.size),)

# Test signals, noise, and the imperfections of real sensors and actuators.

const WAVES = ["sine", "square", "triangle", "sawtooth"]

"""
    SignalGenerator(wave = "square"; amplitude = 1.0, frequency = 1.0, width = 0.5, bias = 0.0)

Outputs a repeating `"sine"`, `"square"`, `"triangle"` or `"sawtooth"` wave of `frequency` cycles per
second, between `bias - amplitude` and `bias + amplitude`. All but the square wave start at `bias` and
rise. `width` is the share of each cycle for which a square wave is high.

Ports: output `out`, a scalar.
"""
struct SignalGenerator <: AbstractBlock
    wave::Symbol
    amplitude::Float64
    frequency::Float64
    width::Float64
    bias::Float64

    function SignalGenerator(wave::AbstractString = "square"; amplitude::Real = 1.0,
            frequency::Real = 1.0, width::Real = 0.5, bias::Real = 0.0)
        wave in WAVES ||
            throw(ArgumentError("unknown wave `$wave`; use one of $(quoted_list(WAVES))"))
        isfinite(frequency) && frequency > 0 ||
            throw(ArgumentError("the frequency must be positive, got $frequency"))
        0 < width < 1 ||
            throw(ArgumentError("the width must be between 0 and 1, got $width"))
        return new(Symbol(wave), amplitude, frequency, width, bias)
    end
end

outports(::SignalGenerator) = (Port(:out),)

# How far into a cycle it is, from 0 to 1. Each wave has its corners at 0 and `high_part`.
function cycle_part(block::SignalGenerator, t)
    early = block.wave === :triangle ? 0.25 : block.wave === :sawtooth ? 0.5 : 0.0
    return mod(block.frequency * t + early, 1.0)
end
high_part(block::SignalGenerator) = block.wave === :square ? block.width : 0.5

function outputs!(y, block::SignalGenerator, x, z, u, t)
    part = cycle_part(block, t)
    shape = block.wave === :sine ? sinpi(2part) :
            block.wave === :square ? (part < block.width ? 1.0 : -1.0) :
            block.wave === :triangle ? 1 - 4 * abs(part - 0.5) : 2part - 1
    y[1][] = block.bias + block.amplitude * shape
    return nothing
end

condition_count(block::SignalGenerator) = block.wave === :sine ? 0 : 1
function conditions!(on, block::SignalGenerator, x, z, u, t)
    block.wave === :sine || (on[1] = cycle_part(block, t) < high_part(block))
    return nothing
end
# Short enough to meet every corner.
function largest_step(block::SignalGenerator)
    share = block.wave === :sine ? 0.1 : min(high_part(block), 1 - high_part(block)) / 2
    return share / block.frequency
end

"""
    Noise(deviation = 1.0, period = 0.1; mean = 0.0, kind = "normal", seed = 1, size = ())

Outputs a new random number every `period` seconds, and holds it in between. `deviation` is the
standard deviation. `kind` is `"normal"` or `"uniform"`. The same `seed` always gives the same numbers,
so runs can be compared; give each source of noise its own.

A sensor's noise density `N`, in units per √Hz, corresponds to a deviation of `N / sqrt(2 * period)`.

Ports: output `out`, of the given `size`, whose elements are independent.
"""
struct Noise{N} <: AbstractBlock
    deviation::Float64
    rate::Periodic
    mean::Float64
    uniform::Bool
    seed::Int
    size::Dims{N}

    function Noise(deviation::Real = 1.0, period::Real = 0.1; mean::Real = 0.0,
            kind::AbstractString = "normal", seed::Integer = 1, size::Dims{N} = ()) where {N}
        isfinite(deviation) && deviation >= 0 ||
            throw(ArgumentError("the deviation must be 0 or more, got $deviation"))
        kind in NOISES ||
            throw(ArgumentError("unknown kind `$kind`; use one of $(quoted_list(NOISES))"))
        seed >= 0 || throw(ArgumentError("the seed must be 0 or more, got $seed"))
        return new{N}(deviation, Periodic(period), mean, kind == "uniform", seed, size)
    end
end
const NOISES = ["normal", "uniform"]

outports(block::Noise) = (Port(:out; size = block.size),)
sample_time(block::Noise) = block.rate

# The state is that of the random numbers, in pieces that fit a Float64 exactly, and then the output.
const NOISE_PARTS = 4
function draw!(z, block::Noise, generator)
    for k in 1:prod(block.size)
        shape = block.uniform ? sqrt(12) * (rand(generator) - 0.5) : randn(generator)
        z[NOISE_PARTS + k] = block.mean + block.deviation * shape
    end
    for k in 1:NOISE_PARTS
        z[k] = (generator.state >> (32 * (k - 1))) % UInt32
    end
    return z
end
function initial_discrete(block::Noise)
    draw!(zeros(NOISE_PARTS + prod(block.size)), block, StableRNG(block.seed))
end
main_states(::Noise) = 0
function outputs!(y, block::Noise, x, z, u, t)
    (copyto!(y[1], 1, z, NOISE_PARTS + 1, prod(block.size)); nothing)
end
function update!(znext, block::Noise, x, z, u, t)
    generator = StableRNG(0)
    generator.state = sum(k -> UInt128(z[k]) << (32 * (k - 1)), 1:NOISE_PARTS)
    draw!(znext, block, generator)
    return nothing
end

"""
    Quantiser(interval = 0.1; size = ())

Rounds its input to the nearest multiple of `interval`, like a converter with a limited number of
bits: 10 bits over 5 V is an interval of `5 / 1024`.

Ports: input `in` and output `out`, both of the given `size`.
"""
struct Quantiser{N} <: AbstractBlock
    interval::Float64
    size::Dims{N}

    function Quantiser(interval::Real = 0.1; size::Dims{N} = ()) where {N}
        isfinite(interval) && interval > 0 ||
            throw(ArgumentError("the interval must be positive, got $interval"))
        return new{N}(interval, size)
    end
end
inports(block::Quantiser) = (Port(:in; size = block.size),)
outports(block::Quantiser) = (Port(:out; size = block.size),)
function outputs!(y, block::Quantiser, x, z, u, t)
    (y[1] .= block.interval .* round.(u[1] ./ block.interval); nothing)
end
condition_count(block::Quantiser) = prod(block.size)
function conditions!(on, block::Quantiser, x, z, u, t)
    foreach(k -> on[k] = isodd(finite_or_zero(round(u[1][k] / block.interval))), eachindex(on))
end
finite_or_zero(value) = isfinite(value) ? value : zero(value)

"""
    Relay(on_point = 1.0, off_point = 0.0; on_value = 1.0, off_value = 0.0, size = ())

A switch that turns on when its input rises to `on_point`, and off when it falls to `off_point`. In
between it stays as it was, and it begins switched off there.

Ports: input `in` and output `out`, both of the given `size`.
"""
struct Relay{N} <: AbstractBlock
    on_point::Float64
    off_point::Float64
    on_value::Float64
    off_value::Float64
    size::Dims{N}

    function Relay(onPoint::Real = 1.0, offPoint::Real = 0.0; on_value::Real = 1.0,
            off_value::Real = 0.0, size::Dims{N} = ()) where {N}
        offPoint < onPoint || throw(ArgumentError(
            "the switch-off point must be below the switch-on point; got $offPoint and $onPoint"))
        return new{N}(onPoint, offPoint, on_value, off_value, size)
    end
end
inports(block::Relay) = (Port(:in; size = block.size),)
outports(block::Relay) = (Port(:out; size = block.size),)
relay_value(block, on) = on ? block.on_value : block.off_value

# Whether each element is on is a continuous state that only events change. The discrete state says
# whether that came from an operating point, and so holds when the block starts.
initial_continuous(block::Relay) = zeros(prod(block.size))
initial_discrete(::Relay) = [0.0]
function starts_on(block::Relay, input, wasOn)
    input >= block.on_point || (wasOn && input > block.off_point)
end
function start!(x, z, block::Relay, u, t)
    foreach(k -> x[k] = starts_on(block, u[1][k], z[1] > 0 && x[k] > 0.5), eachindex(x))
    z[1] = 0
    return nothing
end
function outputs!(y, block::Relay, x, z, u, t)
    (foreach(k -> y[1][k] = relay_value(block, x[k] > 0.5), eachindex(x)); nothing)
end
condition_count(block::Relay) = 2 * prod(block.size)
function conditions!(on, block::Relay, x, z, u, t)
    for k in eachindex(x)
        on[2k - 1], on[2k] = u[1][k] >= block.on_point, u[1][k] <= block.off_point
    end
end
event!(x, ::Relay, k, on, z, u, t) = (on && (x[(k + 1) ÷ 2] = isodd(k)); nothing)

"""
    Backlash(width = 1.0; size = ())

The play in gears or a linkage. The output stays where it is until its input has moved through the gap,
`width` in all, and is then pushed along at half of `width` behind it. It starts in the middle of the gap.

Ports: input `in` and output `out`, both of the given `size`.
"""
struct Backlash{N} <: AbstractBlock
    width::Float64
    size::Dims{N}

    function Backlash(width::Real = 1.0; size::Dims{N} = ()) where {N}
        isfinite(width) && width >= 0 ||
            throw(ArgumentError("the width must be 0 or more, got $width"))
        return new{N}(width, size)
    end
end
inports(block::Backlash) = (Port(:in; size = block.size),)
outports(block::Backlash) = (Port(:out; size = block.size),)

# Memory, for each element: its output, and how it was being pushed: 1 for up, -1 for down, or 0.
initial_discrete(block::Backlash) = zeros(2 * prod(block.size))
function start!(x, z, block::Backlash, u, t)
    foreach(k -> (z[2k - 1], z[2k]) = (u[1][k], 0), 1:prod(block.size))
end
function pushed_to(block::Backlash, z, k, u)
    clamp(z[2k - 1], u[1][k] - block.width / 2, u[1][k] + block.width / 2)
end
function outputs!(y, block::Backlash, x, z, u, t)
    (foreach(k -> y[1][k] = pushed_to(block, z, k, u), 1:prod(block.size)); nothing)
end
# Two conditions for each element, pushed up and pushed down, so that the solver also stops where
# one follows the other within a step.
condition_count(block::Backlash) = 2 * prod(block.size)
function push_direction(block::Backlash, z, k, u)
    y, low, high = z[2k - 1], u[1][k] - block.width / 2, u[1][k] + block.width / 2
    return y < low || (y == low && z[2k] > 0) ? 1 :
           y > high || (y == high && z[2k] < 0) ? -1 : 0
end
function conditions!(on, block::Backlash, x, z, u, t)
    for k in 1:prod(block.size)
        direction = push_direction(block, z, k, u)
        on[2k - 1], on[2k] = direction > 0, direction < 0
    end
end
# The output stays at the furthest point that the input pushed it to.
turn_count(block::Backlash) = prod(block.size)
function turning_values!(values, ::Backlash, z, u, t)
    (foreach(k -> values[k] = u[1][k], eachindex(values)); nothing)
end
function accept!(z, block::Backlash, x, u, t)
    for k in 1:prod(block.size)
        direction = push_direction(block, z, k, u)
        z[2k - 1], z[2k] = pushed_to(block, z, k, u), direction
    end
end

# ---- Forms without memory, for trimming and linearising ----

linear_form(block::Union{Quantiser, Backlash}) = Gain(1; block.size)

# A relay as it would start. Its discrete states, which nothing changes, say which elements were on.
struct RelayStart{N} <: AbstractBlock
    relay::Relay{N}
end
initial_discrete(block::RelayStart) = zeros(prod(block.relay.size))
linear_form(block::Relay) = RelayStart(block)
inports(block::RelayStart) = inports(block.relay)
outports(block::RelayStart) = outports(block.relay)
function outputs!(y, block::RelayStart, x, z, u, t)
    for k in eachindex(z)
        y[1][k] = relay_value(block.relay, starts_on(block.relay, u[1][k], z[k] > 0.5))
    end
end
keep_state(::Relay, x, z, y, u) = Float64[], copy(x)
restore_state!(x, z, ::Relay, savedX, savedZ, t) = (copyto!(x, savedZ); z[1] = 1; nothing)

# Noise at its mean. It keeps the state of the random numbers, for a run from the operating point.
struct NoiseMean{N} <: AbstractBlock
    noise::Noise{N}
end
linear_form(block::Noise) = NoiseMean(block)
outports(block::NoiseMean) = outports(block.noise)
initial_discrete(block::NoiseMean) = initial_discrete(block.noise)
outputs!(y, block::NoiseMean, x, z, u, t) = (y[1] .= block.noise.mean; nothing)

keep_state(::Union{Quantiser, Backlash}, x, z, y, u) = Float64[], Float64[]
restore_state!(x, z, ::Union{Quantiser, Backlash}, savedX, savedZ, t) = nothing     # `start!` does this

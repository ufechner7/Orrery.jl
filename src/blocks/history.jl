# Continuous blocks that depend on how their input has changed.

"""
    Derivative(filter = 0.01; size = ())

The rate of change of its input. An exact derivative would need the future and
magnifies noise, so this one lags behind by about `filter` seconds, like
`s / (filter * s + 1)`. A smaller value is closer to exact, but slower to simulate.

Where possible, avoid it: the input of an [`Integrator`](@ref) is already the exact
derivative of its output.

Ports: input `in` and output `out`, both of the given `size`.
"""
struct Derivative{N} <: AbstractBlock
    filter::Float64
    size::Dims{N}

    function Derivative(filter::Real = 0.01; size::Dims{N} = ()) where {N}
        isfinite(filter) && filter > 0 ||
            throw(ArgumentError("the filter time must be positive, got $filter"))
        return new{N}(filter, size)
    end
end

inports(block::Derivative) = (Port(:in; size = block.size),)
outports(block::Derivative) = (Port(:out; size = block.size),)
initial_continuous(block::Derivative) = zeros(prod(block.size))
start!(x, z, ::Derivative, u, t) = (copyto!(x, u[1]); nothing)   # no jump at the start

function slope!(result, block::Derivative, x, u)
    for k in eachindex(x)
        result[k] = (u[1][k] - x[k]) / block.filter
    end
end
outputs!(y, block::Derivative, x, z, u, t) = (slope!(y[1], block, x, u); nothing)
derivatives!(dx, block::Derivative, x, z, u, t) = (slope!(dx, block, x, u); nothing)

"""
    RateLimiter(falling, rising; size = ())

Follows its input, but changes by no more than `rising` and no less than `falling`
per second. `falling` is normally negative: `RateLimiter(-2, 2)`.

Ports: input `in` and output `out`, both of the given `size`.
"""
struct RateLimiter{N} <: AbstractBlock
    falling::Float64
    rising::Float64
    size::Dims{N}

    function RateLimiter(falling::Real, rising::Real; size::Dims{N} = ()) where {N}
        falling <= 0 <= rising || throw(ArgumentError(
            "the falling rate must be 0 or less and the rising rate 0 or more; got $falling and $rising"))
        return new{N}(falling, rising, size)
    end
end

inports(block::RateLimiter) = (Port(:in; size = block.size),)
outports(block::RateLimiter) = (Port(:out; size = block.size),)

# Memory: the time of the last step, then for each element its output and how it was being
# limited: 1 while rising, -1 while falling, or 0.
initial_discrete(block::RateLimiter) = zeros(1 + 2 * prod(block.size))

function start!(x, z, block::RateLimiter, u, t)
    z[1] = t
    for k in 1:prod(block.size)
        z[2k], z[2k + 1] = u[1][k], 0
    end
end

# The range the output can reach by time t.
function reach(block::RateLimiter, z, k, t)
    passed_s = max(t - z[1], 0)
    # An infinite rate means no limit, even when no time has passed.
    limit(rate) = isinf(rate) ? rate : z[2k] + rate * passed_s
    return limit(block.falling), limit(block.rising)
end

function outputs!(y, block::RateLimiter, x, z, u, t)
    for k in 1:prod(block.size)
        y[1][k] = clamp(u[1][k], reach(block, z, k, t)...)
    end
    return nothing
end

resume!(z, ::RateLimiter, timeOff_s) = (z[1] += timeOff_s; nothing)

# Two conditions for each element, limited while rising and while falling, so that the solver
# also stops where one follows the other within a step.
condition_count(block::RateLimiter) = 2 * prod(block.size)
function limited(block::RateLimiter, z, k, u, t)
    t > z[1] || return Int(z[2k + 1])      # no time has passed, so nothing has changed
    low, high = reach(block, z, k, t)
    return u[1][k] > high ? 1 : u[1][k] < low ? -1 : 0
end
function conditions!(on, block::RateLimiter, x, z, u, t)
    for k in 1:prod(block.size)
        direction = limited(block, z, k, u, t)
        on[2k - 1], on[2k] = direction > 0, direction < 0
    end
end

# Limiting begins where the input starts to change faster than a rate. There, the distance between the
# input and a line with that slope turns.
turn_count(block::RateLimiter) = 2 * prod(block.size)
function turning_values!(values, block::RateLimiter, z, u, t)
    for k in 1:prod(block.size), (j, rate) in enumerate((block.falling, block.rising))

        values[2k - 2 + j] = isinf(rate) ? 0.0 : u[1][k] - rate * (t - z[1])
    end
end

function accept!(z, block::RateLimiter, x, u, t)
    for k in 1:prod(block.size)
        direction = limited(block, z, k, u, t)
        z[2k] = clamp(u[1][k], reach(block, z, k, t)...)
        z[2k + 1] = direction
    end
    z[1] = t
    return nothing
end

"""
    TimeDelay(delay; x0 = 0.0)

Outputs what its input was `delay` seconds earlier, and `x0` until then. `x0` also sets
the signal size. For a delay in a sampled controller, use [`UnitDelay`](@ref).

The solver takes no step longer than `delay`, so a very short delay is slow to simulate.

Ports: input `in` and output `out`, both the size of `x0`.
"""
struct TimeDelay{V} <: AbstractBlock
    delay::Float64
    x0::V

    function TimeDelay(delay::Real; x0::Union{Real, AbstractArray{<:Real}} = 0.0)
        isfinite(delay) && delay > 0 ||
            throw(ArgumentError("the delay must be positive, got $delay"))
        value = parameter(x0)
        return new{typeof(value)}(delay, value)
    end
end

inports(block::TimeDelay) = (Port(:in; size = size(block.x0)),)
outports(block::TimeDelay) = (Port(:out; size = size(block.x0)),)
feedthrough(::TimeDelay) = (false,)
largest_step(block::TimeDelay) = block.delay

# Memory: a list of entries, each holding a time, the number of jumps so far, and the
# input. A jump has two entries with the same time.
entry_length(block::TimeDelay) = 2 + length(block.x0)
entry_time(block, z, k) = z[(k - 1) * entry_length(block) + 1]
entry_jumps(block, z, k) = z[(k - 1) * entry_length(block) + 2]
entry_value(block, z, k, i) = z[(k - 1) * entry_length(block) + 2 + i]

function accept!(z, block::TimeDelay, x, u, t)
    entryCount = length(z) ÷ entry_length(block)
    if entryCount >= 2 &&
       entry_time(block, z, entryCount) == entry_time(block, z, entryCount - 1) == t
        copyto!(z, length(z) - length(block.x0) + 1, u[1], 1, length(block.x0))
        return nothing
    end
    jumps = entryCount == 0 ? 1.0 :
            entry_jumps(block, z, entryCount) + (entry_time(block, z, entryCount) == t)
    push!(z, t, jumps)
    append!(z, vec(u[1]))
    return nothing
end

function resume!(z, block::TimeDelay, timeOff_s)
    for k in 1:entry_length(block):length(z)
        z[k] += timeOff_s
    end
end

# The last entry at or before time t, or 0.
function last_entry(block::TimeDelay, z, t)
    low, high = 0, length(z) ÷ entry_length(block) + 1
    while high - low > 1
        middle = (low + high) ÷ 2
        entry_time(block, z, middle) <= t ? (low = middle) : (high = middle)
    end
    return low
end

function outputs!(y, block::TimeDelay, x, z, u, t)
    past = t - block.delay
    k, entryCount = last_entry(block, z, past), length(z) ÷ entry_length(block)
    if k == 0
        y[1] .= block.x0
        return nothing
    end
    # A smooth curve through up to two entries on each side, but never across a jump.
    same(j) = 1 <= j <= entryCount && entry_jumps(block, z, j) == entry_jumps(block, z, k)
    from = to = k           # with nothing later to draw a line to, hold the value
    if same(k + 1)
        # Entries very close together would magnify rounding errors.
        gap = entry_time(block, z, k + 1) - entry_time(block, z, k)
        apart(j) = entry_time(block, z, j + 1) - entry_time(block, z, j) > gap / 100
        from = same(k - 1) && apart(k - 1) ? k - 1 : k
        to = same(k + 2) && apart(k + 1) ? k + 2 : k + 1
    end
    for i in 1:length(block.x0)
        total = zero(eltype(y[1]))
        for j in from:to
            weight = 1.0
            for other in from:to
                other == j || (weight *= (past - entry_time(block, z, other)) /
                           (entry_time(block, z, j) - entry_time(block, z, other)))
            end
            # Adding differences keeps a constant signal exactly constant.
            total += weight * (entry_value(block, z, j, i) - entry_value(block, z, k, i))
        end
        y[1][i] = entry_value(block, z, k, i) + total
    end
    return nothing
end

# A jump in the input comes out again after the delay, so the solver must stop there.
condition_count(::TimeDelay) = 1
function conditions!(on, block::TimeDelay, x, z, u, t)
    k = last_entry(block, z, t - block.delay)
    on[1] = k > 0 && isodd(entry_jumps(block, z, k))
    return nothing
end

# ---- Forms without memory, for trimming and linearising ----

# While it is not limiting, a rate limiter passes its input on unchanged.
linear_form(block::RateLimiter) = Gain(1; block.size)
keep_state(::RateLimiter, x, z, y, u) = Float64[], Float64[]
restore_state!(x, z, ::RateLimiter, savedX, savedZ, t) = nothing    # `start!` does this

# A delay of T seconds, approximated by (6 - 2Ts) / (6 + 4Ts + T²s²). This is close for
# signals slower than about 1/T radians per second. Each element has two states, the
# output y and w, which in a steady state is 6y/T.
struct SmoothDelay{V} <: AbstractBlock
    delay::Float64
    x0::V
end

linear_form(block::TimeDelay) = SmoothDelay(block.delay, block.x0)
inports(block::SmoothDelay) = (Port(:in; size = size(block.x0)),)
outports(block::SmoothDelay) = (Port(:out; size = size(block.x0)),)
feedthrough(::SmoothDelay) = (false,)
function initial_continuous(block::SmoothDelay)
    [value for y in block.x0 for value in (y, 6y / block.delay)]
end

function outputs!(y, ::SmoothDelay, x, z, u, t)
    for k in eachindex(y[1])
        i = LinearIndices(y[1])[k]
        y[1][k] = x[2i - 1]
    end
end
function derivatives!(dx, block::SmoothDelay, x, z, u, t)
    T = block.delay
    for i in 1:length(block.x0)
        y, rate, input = x[2i - 1], x[2i], u[1][i]
        dx[2i - 1] = rate - (4y + 2input) / T
        dx[2i] = 6 * (input - y) / T^2
    end
end

function keep_state(block::TimeDelay, x, z, y, u)
    [value for (now, input) in zip(y[1], u[1])
     for value in (now, (4now + 2input) / block.delay)],
    Float64[]
end

# One entry in the memory: the output as it was when the run began.
function restore_state!(x, z, block::TimeDelay, savedX, savedZ, t)
    resize!(z, 0)
    append!(z, t - block.delay, 0.0, savedX[1:2:end])
    return nothing
end

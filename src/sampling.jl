# When sampled blocks run: docs/design/001-engine.md, section 4.
#
# Time is counted in whole ticks of a base period that divides every sample period,
# so blocks at different rates never drift apart.

const MOST_SAMPLES = 10_000_000

"The base period of some sample periods, and each period as a number of ticks."
function common_ticks(periods)
    isempty(periods) && return 1 // 1, Int[]
    try
        base_s = reduce(gcd, periods)
        return base_s, [Int(period // base_s) for period in periods]
    catch err
        err isa Union{OverflowError, InexactError} || rethrow()
        throw(ArgumentError("the sample periods $(join(Float64.(periods), ", ")) s have no " *
                            "practical common period; use simpler values, such as multiples of 0.001"))
    end
end

"""
Ticks from `t0` to `t1` at which some block runs, and their times. Every block runs at `t0`. For a run that goes
on from an earlier one, `now` is where it goes on, and only later ticks are given.
"""
function sample_ticks(base_s, multiples, t0, t1, now = t0)
    total = sum(multiple -> (t1 - now) / (multiple * Float64(base_s)), multiples; init = 0.0)
    total <= MOST_SAMPLES ||
        throw(ArgumentError("this run needs about $(round(total; sigdigits = 2)) " *
                            "samples, and the limit is $MOST_SAMPLES; use a shorter run or longer sample periods"))
    ticks = Int[]
    for multiple in multiples
        append!(ticks, multiple .* tick_numbers(multiple * Float64(base_s), t0, t1, now))
    end
    sort!(unique!(ticks))
    now == t0 || filter!(k -> tick_time(base_s, k, t0, t1) > now + 16eps(now), ticks)
    return ticks, [tick_time(base_s, k, t0, t1) for k in ticks]
end

# How far apart two times can be from rounding alone, such as 0.3 and 0.1 + 0.2.
rounding(t0, t1) = 16eps(max(abs(t0), abs(t1)))

# The ticks of a period from `now` to `t1`, counted from `t0`. The first may be just before `now`.
function tick_numbers(period_s, t0, t1, now)
    firstTick = now == t0 ? 0 : max(0, floor(Int, (now - t0) / period_s) - 1)
    return firstTick:floor(Int, (t1 - t0 + rounding(t0, t1)) / period_s)
end

# One rounding only, so that tick 3 of 0.1 s is exactly 0.3. A tick that differs from the end of the
# run only by rounding is at the end, so that the last step and the last sample are at the same time.
function tick_time(base_s, k, t0, t1)
    t = t0 + Float64(Int128(k) * numerator(base_s)) / denominator(base_s)
    return t1 - t <= rounding(t0, t1) ? t1 : t
end

"Times from `t0` to `t1` every `step` seconds, which must fit the sample periods. The last step may be shorter."
function step_times(step, base_s, multiples, t0, t1, now = t0)
    stepLength_s = Periodic(step).period
    isempty(multiples) || isinteger(base_s // stepLength_s) ||
        throw(ArgumentError("the step of $(Float64(stepLength_s)) s does not " *
                            "fit the sample times; use $(Float64(base_s)) s divided by a whole number"))
    count = (t1 - now) / Float64(stepLength_s)
    count <= MOST_SAMPLES || throw(ArgumentError(
        "this run needs about $(round(count; sigdigits = 2)) steps, and the limit is $MOST_SAMPLES; use a longer step"))
    times = [tick_time(stepLength_s, k, t0, t1)
             for k in tick_numbers(Float64(stepLength_s), t0, t1, now)]
    now == t0 || (times = [now; filter(>(now + 16eps(now)), times)])
    last(times) < t1 && push!(times, t1)
    return times
end

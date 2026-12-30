# Finding gains that meet goals. The packages that search and that calculate the disk margin
# are loaded by the user, and reached through ext/TuningExt.jl.

"What the gains found by [`tune`](@ref) must achieve. A goal is met if its score is at most 1."
abstract type TuningGoal end

# A goal on a step response of the simulation.
abstract type StepGoal <: TuningGoal end

for (name, field, unit, meaning, extra) in (
    (:SettlingTime, :settling_time, "s",
    "The time until a signal stays within a band about its `final` value, in seconds from `from`.",
    " `settling` is the half width of the band as a share of the step."),
    (:RiseTime, :rise_time, "s",
    "The time in which a signal goes from 10% to 90% of the way to its `final` value, in seconds.", ""),
    (:Overshoot, :overshoot, "%",
    "How far a signal goes past its `final` value, in percent of the step.",
    " A signal that never gets there has no overshoot, so use it together with a [`SettlingTime`](@ref)."))
    band = name === :SettlingTime
    options = band ? "from, to, initial, settling = 0.02" : "from, to, initial"
    text = """
        $name(signal; max, final, $options)

    A goal for [`tune`](@ref). $meaning It must be at most `max`.

    The step begins at the time `from`, or else at the start of the run, and only the run until `to` counts.
    `final` is the value that the signal should reach, and `initial` is by default its value at `from`.$extra
    The numbers are those of [`step_info`](@ref).
    """
    @eval begin
        @doc $text struct $name <: StepGoal
            signal::String
            max::Float64
            final::Float64
            from::Union{Nothing, Float64}
            to::Union{Nothing, Float64}
            initial::Union{Nothing, Float64}
            settling::Float64
        end
        function $name(signal::AbstractString; max::Real, final::Real, from = nothing,
                to = nothing, initial = nothing, $((band ? [Expr(:kw, :settling, 0.02)] :
                                                    [])...))
            isfinite(max) && max > 0 ||
                throw(ArgumentError($("the `max` of `$name` must be a positive number, got ") *
                                    string(max)))
            isfinite(final) || throw(ArgumentError("`final` must be a number, got $final"))
            return $name(signal, max, final, from, to, initial, $(band ? :settling : 0.02))
        end
        step_field(::$name) = $(QuoteNode(field))
        limit_text(goal::$name) = $"at most " * neat(goal.max) * $(" " * unit)
        value_text(::$name, value) = isnan(value) ? "not reached" :
                                     neat(value) * $(" " * unit)
    end
end

"""
    SignalLimit(signal; min, max, from, to)

A goal for [`tune`](@ref). A signal must stay between `min` and `max`, or on the right side of
the one that is given, from the time `from` until `to`, by default during the whole run.
"""
struct SignalLimit <: TuningGoal
    signal::String
    min::Float64
    max::Float64
    from::Union{Nothing, Float64}
    to::Union{Nothing, Float64}
end
function SignalLimit(signal::AbstractString; min::Real = -Inf, max::Real = Inf,
        from = nothing, to = nothing)
    min < max && (isfinite(min) || isfinite(max)) ||
        throw(ArgumentError("`SignalLimit` needs a `min`, a `max`, or both with `min` below `max`"))
    return SignalLimit(signal, min, max, from, to)
end
function limit_text(goal::SignalLimit)
    isfinite(goal.min) && isfinite(goal.max) ? "$(neat(goal.min)) to $(neat(goal.max))" :
    isfinite(goal.max) ? "at most $(neat(goal.max))" : "at least $(neat(goal.min))"
end
value_text(::SignalLimit, value) = neat(value)

"""
    DiskMargin(signal; min)

A goal for [`tune`](@ref). The disk margin of the feedback loop, cut at `signal`, must be at
least `min`. It tells how much the gain and the phase may change at the same time before the loop
becomes unstable. A margin of 1 allows a gain between 1/3 and 3 times the present one, or 53 degrees
of phase. The linear model of the loop is used, at the operating point `at` of `tune`.
"""
struct DiskMargin <: TuningGoal
    signal::String
    min::Float64
end
function DiskMargin(signal::AbstractString; min::Real)
    isfinite(min) && min > 0 ||
        throw(ArgumentError("the `min` of `DiskMargin` must be a positive number, got $min"))
    return DiskMargin(signal, min)
end
limit_text(goal::DiskMargin) = "at least $(neat(goal.min))"
value_text(::DiskMargin, value) = isnan(value) ? "no loop" : neat(value)

# ---- How well a goal is met: the value, and the score, at most 1 if it is met ----

# A vector has a different answer for each element, such as the target and the speed.
function goal_part(goal, result)
    slot = signal_slot(result, goal.signal)
    slot.size == () || throw(ArgumentError(
        "`$(goal.signal)` is a $(describe_size(slot.size)), and a goal needs a single number; name the signal of one part, or add a `Selector`"))
    return part_of(result.time, view(result.values, first(slot.range), :), goal.from, goal.to)
end

function measure_goal(goal::StepGoal, result::SimulationResult)
    time, values = goal_part(goal, result)
    initial = something(goal.initial, first(values))
    change = goal.final - initial
    abs(change) > 1e-12 * max(abs(initial), abs(goal.final)) || throw(ArgumentError(
        "`$(goal.signal)` is already at `final` = $(neat(goal.final)) when the step begins, so there is no step to measure; check `from`, `initial` and `final`"))
    value = getfield(step_numbers(time, values; initial, goal.final, goal.settling), step_field(goal))
    isnan(value) || return value, value / goal.max
    # Not reached. Count how far away the end is, so that the search knows which way to go.
    missing_share = abs(last(values) - goal.final) / abs(change)
    return NaN, max(1, (last(time) - first(time)) / goal.max) + missing_share
end

function measure_goal(goal::SignalLimit, result::SimulationResult)
    low, high = extrema(last(goal_part(goal, result)))
    scale(limit) = isfinite(goal.min) && isfinite(goal.max) ? (goal.max - goal.min) / 2 :
                   iszero(limit) ? 1.0 : abs(limit)
    above = isfinite(goal.max) ? 1 + (high - goal.max) / scale(goal.max) : -Inf
    below = isfinite(goal.min) ? 1 + (goal.min - low) / scale(goal.min) : -Inf
    return above >= below ? (high, above) : (low, below)
end

function measure_goal(goal::DiskMargin, model::Model, at)
    loop = linear_model(model, [linio(goal.signal, "looptransfer")], at)
    length(loop.inputs) == 1 || throw(ArgumentError(
        "`$(goal.signal)` has $(length(loop.inputs)) elements, and `DiskMargin` needs a loop with one"))
    # Without feedback nothing can become unstable, but that is not a loop with a good margin.
    isempty(loop.A) && all(iszero, loop.D) && return NaN, Inf
    value = disk_margin(loop)
    return value, goal.min / value
end

# Defined in ext/TuningExt.jl.
function disk_margin end
function search_cube end

# How fast the fastest unstable motion of the closed loop grows, per second, or 0. All states
# count, also those that no goal looks at. A pole on the edge, such as that of a position that
# adds up a speed, is allowed.
function growth_rate(model::Model, at)
    A, _, _, _, period_s, _ = linear_matrices(LinearSetup(model, LinearPoint[], at))
    isempty(A) && return 0.0
    poles = eigvals(A)
    period_s == 0 ||
        return (size = maximum(abs, poles); size > 1 + 1e-7 ? log(size) / period_s : 0.0)
    return maximum(pole -> real(pole) > 1e-7 * max(1, abs(pole)) ? real(pole) : 0.0, poles)
end

# ---- One trial ----

struct TuningProblem
    path::String
    names::Vector{String}
    lower::Vector{Float64}
    upper::Vector{Float64}
    goals::Vector{TuningGoal}
    hard::Vector{Bool}                      # for each goal
    at::Union{Nothing, Real, OperatingPoint}
    parameters::NamedTuple
    workspace::Union{Nothing, Module}
    options::NamedTuple                     # for `simulate`
end

# Values at a place in the cube from 0 to 1. A range on one side of 0 is divided by its
# ratios, so that 0.01 to 0.1 gets as much room as 10 to 100.
function gains_at(problem::TuningProblem, place)
    map(place, problem.lower, problem.upper) do share, low, high
        value = low * high > 0 ?
                sign(low) * exp((1 - share) * log(abs(low)) + share * log(abs(high))) :
                (1 - share) * low + share * high
        clamp(value, low, high)
    end
end

# The place of the values in the model file. A value outside its range moves to the nearest end, and
# without a number in the file, the middle of the range is taken.
function place_in_file(problem::TuningProblem)
    values = read_variables(read_document(problem.path), problem.parameters, Problem[])
    return map(problem.names, problem.lower, problem.upper) do name, low, high
        value = get(values, name, nothing)
        value isa Real && isfinite(value) || return 0.5
        value = clamp(value, low, high)
        low * high > 0 ? log(value / low) / log(high / low) : (value - low) / (high - low)
    end
end

function all_parameters(problem::TuningProblem, gains)
    merge(problem.parameters, NamedTuple{Tuple(Symbol.(problem.names))}(Tuple(gains)))
end

struct Trial
    score::Float64
    values::Vector{Float64}                 # for each goal, NaN if there is none
    scores::Vector{Float64}
    problem::String                         # why the gains cannot be used, or ""
end

# These are far above any score of a goal, so that the search first leaves the worst behind.
const UNSTABLE_SCORE, BROKEN_SCORE, HARD_SCORE, LARGEST_SCORE = 1e6, 1e5, 1e4, 1e3

# Try gains. The linear models come first, being faster than a run. Unless `complete`, a run
# that can no longer matter is left out.
function try_gains(problem::TuningProblem, gains; complete = false)
    (; goals, hard, at, path, workspace) = problem
    parameters = all_parameters(problem, gains)
    values, scores = fill(NaN, length(goals)), fill(Inf, length(goals))
    model = first(read_model(path, parameters, workspace))

    growth_per_s = growth_rate(model, at)
    growth_per_s > 0 &&
        return Trial(UNSTABLE_SCORE * (1 + growth_per_s / (1 + growth_per_s)),
            values, scores, "the linear model is unstable")
    for (k, goal) in enumerate(goals)
        goal isa DiskMargin && ((values[k], scores[k]) = measure_goal(goal, model, at))
    end
    lost = any(k -> hard[k] && goals[k] isa DiskMargin && !(scores[k] <= 1), eachindex(goals))

    if any(goal -> !(goal isa DiskMargin), goals) && (complete || !lost)
        result = try
            # The solver warns about each run that goes to infinity, and a search has many.
            with_logger(complete ? current_logger() : NullLogger()) do
                simulate(path; parameters, workspace, problem.options...)
            end
        catch err
            # Other errors, such as a wrong name, are not the fault of the gains.
            err isa ErrorException || rethrow()
            return Trial(BROKEN_SCORE, values, scores, err.msg)
        end
        for (k, goal) in enumerate(goals)
            goal isa DiskMargin || ((values[k], scores[k]) = measure_goal(goal, result))
        end
    end
    # Hard goals come before all others. After that, the goal that is furthest from its limit counts.
    largest(which) = min(LARGEST_SCORE, maximum(scores[which]; init = -Inf))
    worstHard = largest(hard)
    return Trial(
        worstHard > 1 ? HARD_SCORE + worstHard :
        all(hard) ? worstHard : largest(.!hard),
        values, scores, "")
end

# ---- The result ----

"""
    TuningResult

What [`tune`](@ref) found. `result["Kp"]` is a gain, and `result.parameters` has all of them,
with the other `parameters` given to `tune`, to pass on:

```julia
simulate(path; parameters = result.parameters)
```

`met` tells whether all goals are met, and `hard_met` whether the hard ones are. `goals` lists each goal with its
`value` and whether it is `met`. `trials` counts the gains tried, and `notes` lists what to look at.
"""
struct TuningResult
    path::String
    gains::Vector{Pair{String, Float64}}
    ranges::Vector{Tuple{Float64, Float64}}
    parameters::NamedTuple
    goals::Vector{@NamedTuple{goal::TuningGoal, hard::Bool, value::Float64, met::Bool}}
    trials::Int
    notes::Vector{String}
end

Base.propertynames(::TuningResult) = (fieldnames(TuningResult)..., :met, :hard_met)
function Base.getproperty(result::TuningResult, name::Symbol)
    name === :met ? all(row -> row.met, result.goals) :
    name === :hard_met ? all(row -> row.met || !row.hard, result.goals) :
    getfield(result, name)
end
Base.keys(result::TuningResult) = first.(result.gains)
Base.haskey(result::TuningResult, name) = string(name) in keys(result)
function Base.getindex(result::TuningResult, name::Union{AbstractString, Symbol})
    k = findfirst(==(string(name)), keys(result))
    k === nothing &&
        throw(ArgumentError("`$name` was not tuned; the gains are $(quoted_list(keys(result)))"))
    return last(result.gains[k])
end

function Base.show(io::IO, result::TuningResult)
    print(io, "TuningResult(",
        join(("$name = $(neat(value))" for (name, value) in result.gains), ", "),
        result.met ? "" : ", goals not met", ")")
end
function Base.show(io::IO, ::MIME"text/plain", result::TuningResult)
    outcome = result.met ? "all goals met" :
              result.hard_met ? "not all goals met" :
              "failed, because a hard goal is not met"
    gains = [[name, neat(value), "$(neat(low)) to $(neat(high))"]
             for ((name, value), (low, high)) in zip(result.gains, result.ranges)]
    goals = [[string(nameof(typeof(row.goal))), row.goal.signal, limit_text(row.goal),
                 value_text(row.goal, row.value), row.met ? "yes" : "NO", row.hard ?
                                                                          "hard" : ""]
             for row in result.goals]
    lines = ["Tuning of $(basename(result.path)): $outcome"; "";
             table_lines(["Gain", "Value", "Range"], gains; right = 2:2); "";
             table_lines(["Goal", "Signal", "Limit", "Value", "Met", "Kind"], goals)]
    foreach(note -> push!(lines, "", "  Note: " * note), result.notes)
    print_lines(io, lines)
end

# ---- The search ----

"""
    tune(path, ranges; goals = [], hard = [], stop, options...)

Find values of variables in the model file `path`, such as the gains of a controller, that meet goals.
It needs two more packages, which must be installed and loaded:

```julia
using Embody, NOMAD, RobustAndOptimalControl

path = joinpath(pkgdir(Embody), "examples", "digital_motor_control.toml")
result = tune(path, ["Kp" => (0.01, 100), "Ki" => (0.01, 100)];
    goals = [SettlingTime("motor.speed"; max = 0.3, from = 0.1, final = 100),
             Overshoot("motor.speed"; max = 5, from = 0.1, final = 100)],
    hard = [DiskMargin("controller.voltage"; min = 1.0)],
    stop = 0.95)
result["Kp"]
simulate(path; parameters = result.parameters)
```

`ranges` gives each variable its lowest and highest value. The goals are [`SettlingTime`](@ref),
[`RiseTime`](@ref), [`Overshoot`](@ref), [`SignalLimit`](@ref) and [`DiskMargin`](@ref). Those on signals are
measured in a run of the full model, with its limits and other nonlinear parts, and the margin on the linear model.

Each goal counts by its value divided by its limit, and the search makes the largest of these as small as it
can. So it goes on after all goals are met, to get further away from their limits. The goals in `hard`
come first: the others only choose between gains that meet these, which may be right at a hard limit. Look at the
[`TuningResult`](@ref) to see which goals are met. A goal that cannot be met is reported, not an error.

Gains for which the linear model of the whole closed loop is unstable are never returned. If there are no others, `tune`
ends with an error. This is checked at one operating point: `at` is a time in the run or an
[`operating_point`](@ref), as in [`linearise`](@ref), and by default the start of the run.
Check the gains at other points, and with other loads, before you rely on them.

- `parameters`, `workspace`, `stop`, `from`, `inputs` and other options are as in [`simulate`](@ref).
- `searches = 3` is how many searches to make. The first starts from the values in the model file, the second from the
  middle of the ranges, and others from random places. More searches find the best gains more reliably.
- `trials` is the most gains to try in each search, by default 150 for each variable.
- `seed = 1` chooses the random numbers. The same seed gives the same gains, with the same versions of the packages.

The model file is not changed.
"""
function tune(path::AbstractString, ranges; goals = TuningGoal[], hard = TuningGoal[],
        at::Union{Nothing, Real, OperatingPoint} = nothing, parameters = (;),
        workspace::Union{Nothing, Module} = Main, searches::Integer = 3,
        trials::Integer = 150 * length(ranges), seed::Integer = 1, options...)
    isempty(methods(search_cube)) && throw(ArgumentError(
        "`tune` needs two more packages. Install them once with " *
        "`using Pkg; Pkg.add([\"NOMAD\", \"RobustAndOptimalControl\"])`, " *
        "then load them with `using NOMAD, RobustAndOptimalControl`"))
    problem = TuningProblem(
        path, ranges, goals, hard, at, parameters, workspace, (; options...))
    searches >= 1 && trials >= 10 ||
        throw(ArgumentError("`searches` must be at least 1 and `trials` at least 10"))

    best, bestPlace, count = Ref{Union{Nothing, Trial}}(nothing), Float64[], 0
    function score(place)
        trial = try_gains(problem, gains_at(problem, place))
        count += 1
        if best[] === nothing || trial.score < best[].score
            best[] = trial
            bestPlace = copy(place)
        end
        return trial.score
    end
    rng = StableRNG(mod(seed, 2^31))
    for k in 1:searches
        start = k == 1 ? place_in_file(problem) :
                k == 2 ? fill(0.5, length(problem.names)) : rand(rng, length(problem.names))
        Base.invokelatest(search_cube, score, start, trials, seed + k - 1)
    end
    isempty(best[].problem) || error(
        "none of the $count gains tried can be used. For the best of them, $(best[].problem). " *
        "Try other ranges, or check the model and the sign of its feedback")

    gains = gains_at(problem, bestPlace)
    # Where a hard margin is missed, the search left out the run.
    final = best[].score > HARD_SCORE ? try_gains(problem, gains; complete = true) : best[]
    rows = [(; goal, hard, value, met = score <= 1)
            for (goal, hard, value, score) in zip(problem.goals, problem.hard, final.values, final.scores)]
    return TuningResult(
        path, problem.names .=> gains, tuple.(problem.lower, problem.upper),
        all_parameters(problem, gains), rows, count, tuning_notes(problem, bestPlace, final))
end

function TuningProblem(path, ranges, goals, hard, at, parameters, workspace, options)
    both = TuningGoal[goals...; hard...]
    isempty(both) && throw(ArgumentError("give at least one goal, in `goals` or `hard`"))
    limits = [string(name) => limit
              for (name, limit) in (ranges isa NamedTuple ? pairs(ranges) : ranges)]
    isempty(limits) &&
        throw(ArgumentError("name at least one variable, as in [\"Kp\" => (0.01, 100)]"))
    names = first.(limits)
    allunique(names) || throw(ArgumentError("a variable is named twice"))
    for (name, limit) in limits
        length(limit) == 2 && all(isfinite, limit) && first(limit) < last(limit) ||
            throw(ArgumentError("the range of `$name` must be two numbers, the lower one first, got $limit"))
    end
    fixed = (; (Symbol(name) => value for (name, value) in pairs(parameters))...)
    twice = filter(name -> haskey(fixed, Symbol(name)), names)
    isempty(twice) || throw(ArgumentError(
        "$(quoted_list(twice)) cannot be both tuned and given in `parameters`"))
    return TuningProblem(path, names, [Float64(first(limit)) for (_, limit) in limits],
        [Float64(last(limit)) for (_, limit) in limits], both,
        [k > length(goals) for k in eachindex(both)], at, fixed, workspace, options)
end

function tuning_notes(problem::TuningProblem, place, trial::Trial)
    notes = String[]
    for (name, share) in zip(problem.names, place)
        0.01 < share < 0.99 ||
            push!(notes, "`$name` is at the end of its range, so a wider range may give better gains")
    end
    for (goal, value) in zip(problem.goals, trial.values)
        goal isa DiskMargin && isnan(value) &&
            push!(notes,
                "a change of `$(goal.signal)` does not come back around a loop at this operating point; check the signal, and `at`")
    end
    return notes
end

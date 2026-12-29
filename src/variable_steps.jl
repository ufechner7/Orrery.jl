# Steps of a length that the solver chooses, with events found to the exact time.
#
# The run is split into segments at the times where a signal may jump. Within a segment, blocks
# never see its end time, only the instant before. Otherwise the solver would use values from after
# the jump too early.

const VARIABLE_METHODS = ["variable", "stiff"]

# The times that blocks may see now: from the start of the segment to just before its end, or
# before an event inside it.
mutable struct TimeWindow
    since_s::Float64
    limit_s::Float64
end
seen(window::TimeWindow, t) = clamp(t, window.since_s, window.limit_s)
limit_to!(window::TimeWindow, t) = (window.limit_s = max(window.since_s, prevfloat(t)))

# A run with a solver that chooses its steps, and the search for the event it is at.
mutable struct VariableRun{S <: Simulation, I}
    const simulation::S
    const compiled::CompiledModel
    const solver::I
    const window::TimeWindow
    const hasStates::Bool           # without any, the solver has one that means nothing
    const between::Vector{Float64}  # the states at a time within the last step
    const knots::Vector{Float64}    # where the slope of an input changes
    const longest_s::Float64        # step, in seconds
    const usualSmallest_s::Float64  # step that the solver may take
    eventTime_s::Float64            # where the step being repeated should end, or Inf
    repeats::Int                    # of the same step
    lastCrossing_s::Float64         # the time of the last event found
    closeCrossings::Int             # found in a row, very close together, also while repeating a step
    quietSteps::Int                 # in a row, without an event
end

function VariableRun(
        simulation::Simulation, x, stops, knots, method; reltol, abstol, maxstep)
    (; compiled, start, stop) = simulation
    window = TimeWindow(start, prevfloat(first(segment_ends(simulation))))
    rate!(dx, x, parameters, t) = evaluate_derivatives!(
        dx, compiled, x, seen(window, t); trying = true)
    no_rate!(dx, x, parameters, t) = (fill!(dx, 0); nothing)

    hasStates = !isempty(compiled.x)
    stiff = method == "stiff" && hasStates
    jac, tgrad = stiff ? rate_slopes(compiled, t -> seen(window, t)) : (nothing, nothing)
    longest_s = min(Float64(maxstep), compiled.largestStep_s, live_step(simulation.live))
    problem = ODEProblem(
        ODEFunction{true}(hasStates ? rate! : no_rate!; jac, tgrad),
        hasStates ? x : [0.0], (start, stop))
    solver = init(problem, stiff ? Rodas5P() : Tsit5();
        reltol, abstol, dtmax = longest_s, tstops = sort!([stops; knots]),
        maxiters = typemax(Int), calck = true,
        save_everystep = false, save_start = false, save_end = false, dense = false)
    return VariableRun(
        simulation, compiled, solver, window, hasStates, copy(compiled.x), knots,
        longest_s, Float64(solver.opts.dtmin), Inf, 0, -Inf, 0, 0)
end

function run_variable_steps!(simulation::Simulation, x, knots, method; options...)
    ends = segment_ends(simulation)
    stops = solver_stops(ends, simulation.start)
    # Times when an input's slope changes are only places to end a step.
    filter!(t -> t - simulation.start > 16eps(t) && is_apart(t, stops), knots)
    run = VariableRun(simulation, x, stops, knots, method; options...)
    (; solver, window) = run

    nextStop, going = 1, true
    for (k, segmentEnd_s) in enumerate(ends)
        limit_to!(window, segmentEnd_s)
        if nextStop <= length(stops) && stops[nextStop] == segmentEnd_s
            nextStop += 1
            going = run_segment!(run, segmentEnd_s)
            going || solver.t >= segmentEnd_s ||
                return finish_run(simulation, states(run), solver.t)
        end
        if insorted(segmentEnd_s, simulation.jumps)
            record_jump!(simulation, states(run), segmentEnd_s)
        elseif last(simulation.time) < segmentEnd_s
            record!(simulation, states(run), segmentEnd_s)
        end
        going || return finish_run(simulation, states(run), segmentEnd_s)
        window.since_s = segmentEnd_s
        # The derivative the solver saved belongs to the old segment.
        k < length(ends) && derivative_discontinuity!(solver, true)
    end
    return finish_run(simulation, states(run), simulation.stop)
end

function segment_ends(simulation::Simulation)
    (; jumps, stop) = simulation
    return !isempty(jumps) && last(jumps) == stop ? jumps : [jumps; stop]
end

# Times that differ only by rounding, such as 0.3 and 0.1 + 0.2, are too close for
# the solver, so it stops at the first and nothing changes until the second.
function solver_stops(ends, start)
    stops = Float64[]
    for t in ends
        t - (isempty(stops) ? start : last(stops)) > 16eps(t) && push!(stops, t)
    end
    return stops
end

# Whether time `t` differs from all the sorted `others` by more than rounding.
function is_apart(t, others)
    k = searchsortedfirst(others, t)
    return all(j -> !checkbounds(Bool, others, j) || abs(others[j] - t) > 16eps(t), (
        k - 1, k))
end

states(run::VariableRun) = run.hasStates ? run.solver.u : run.compiled.x
states_at(run::VariableRun, t) = run.hasStates ? run.solver(run.between, t) : run.compiled.x

# Whether a condition has changed at time `t`, and nothing has been done about it yet.
function changed_at(run::VariableRun, x, t)
    conditions_changed!(run.compiled, x, seen(run.window, t))
end

# Step to the end of a segment. Returns whether the run should go on.
function run_segment!(run::VariableRun, segmentEnd_s)
    solver = run.solver
    while solver.t < segmentEnd_s
        step!(solver)
        status = check_error(solver)
        status in (ReturnCode.Default, ReturnCode.Success) && all(isfinite, solver.u) ||
            error("simulation failed at t = $(solver.t) s ($status). A signal may be " *
                  "growing without limit, or changing too fast for the tolerances")
        finish_step!(run, segmentEnd_s)
        carry_on(run.simulation, solver.t) || return false
    end
    return true
end

# ---- Events ----

# Record the step just made, unless a condition changed during it. A step across an
# event mixes values from before and after, so find the time of the event, then
# repeat the step to end there. Until then, blocks see only times before the event.
function finish_step!(run::VariableRun, segmentEnd_s)
    (; simulation, solver, window) = run
    changed = changed_at(run, states(run), solver.t)
    before_s, after_s = changed ? find_event(run) : (solver.t, solver.t)
    stop_at_turn!(run, before_s, segmentEnd_s) && return nothing
    if !changed
        record!(simulation, states(run), solver.t, seen(window, solver.t))
        run.repeats = 0
        run.quietSteps += 1
        run.quietSteps > 10 && solver.opts.force_dtmin && allow_errors!(run, false)
        if solver.t >= run.eventTime_s
            run.eventTime_s = Inf
            limit_to!(window, segmentEnd_s)
            changed_at(run, states(run), solver.t) && handle_event!(run, solver.t)
        end
        return nothing
    end

    run.quietSteps = 0
    # Switching back and forth without end, as dry friction or on-off control can.
    # Its error never gets small, so accept that, take short steps, and do not go back.
    isClose = abs(after_s - run.lastCrossing_s) < 1e-4 * run.longest_s
    run.closeCrossings = isClose ? run.closeCrossings + 1 : 0
    run.lastCrossing_s = after_s
    run.closeCrossings > 60 && allow_errors!(run, true)
    if run.repeats < 4 && !solver.opts.force_dtmin &&
       after_s - solver.tprev > 1e-9 * run.longest_s
        run.repeats += 1
        go_back!(run, solver.tprev, segmentEnd_s)
        add_tstop!(solver, after_s)
        run.eventTime_s = after_s
        limit_to!(window, after_s)
        return nothing
    end

    if solver.opts.force_dtmin
        after_s = solver.t
    else
        record!(simulation, states_at(run, before_s), after_s, seen(window, before_s))
        after_s < solver.t && go_back!(run, after_s, segmentEnd_s)
    end
    run.repeats, run.eventTime_s = 0, Inf
    limit_to!(window, segmentEnd_s)
    handle_event!(run, after_s)
    return nothing
end

# The last time in the step before a condition changed, and the first after it.
function find_event(run::VariableRun)
    before_s, after_s = run.solver.tprev, run.solver.t
    while true      # until there is no number between them
        middle_s = before_s + (after_s - before_s) / 2
        before_s < middle_s < after_s || return before_s, after_s
        changed_at(run, states_at(run, middle_s), middle_s) ? (after_s = middle_s) :
        (before_s = middle_s)
    end
end

# If a value that a block watches turned during the step, before `limit_s`, repeat the step to end there. Then
# the block has seen the highest or lowest point. Returns whether the step is repeated.
function stop_at_turn!(run::VariableRun, limit_s, segmentEnd_s)
    (; compiled, solver) = run
    (isempty(compiled.turners) || solver.opts.force_dtmin || run.repeats >= 4) &&
        return false
    turn_s = find_turn(run, solver.tprev, limit_s)
    turn_s === nothing && return false
    run.repeats += 1
    wasAtEvent = solver.t >= run.eventTime_s
    go_back!(run, solver.tprev, segmentEnd_s)
    wasAtEvent && add_tstop!(solver, run.eventTime_s)
    add_tstop!(solver, turn_s)
    return true
end

const TURN_SAMPLES = 9      # in a step, to look for turns

# The first time between two others where a watched value turns, or `nothing`. A turn counts only if it is
# further than the tolerance from the values on both sides, so one at the end of a step does not.
function find_turn(run::VariableRun, from_s, to_s)
    (; compiled, solver) = run
    values_at(t) = turning_values!(compiled, states_at(run, t), seen(run.window, t))
    times = range(from_s, to_s; length = TURN_SAMPLES)
    allunique(times) || return nothing
    samples = reduce(hcat, copy(values_at(t)) for t in times)
    first_s = nothing
    for (i, row) in enumerate(eachrow(samples))
        tolerance = solver.opts.abstol + solver.opts.reltol * maximum(abs, row)
        maximum(row) - minimum(row) > tolerance || continue
        slopes = sample_slopes(row)
        for k in 1:(TURN_SAMPLES - 1)
            slopes[k] != 0 && slopes[k] * slopes[k + 1] <= 0 || continue
            sign = slopes[k] > 0 ? 1 : -1       # 1 for a highest point
            t = highest_point(t -> sign * values_at(t)[i],
                times[max(k - 1, 1)], times[min(k + 2, TURN_SAMPLES)])
            top = sign * values_at(t)[i]
            isTurn = top - minimum(j -> sign * row[j], 1:k) > tolerance &&
                     top - minimum(j -> sign * row[j], (k + 1):TURN_SAMPLES) > tolerance
            isTurn || continue
            first_s = first_s === nothing ? t : min(first_s, t)
            break
        end
    end
    # Just past the turn. Exactly there, an input and a limit that touch it could change places many times
    # by rounding alone. The value is still the same to about 1e-8 of its change in the step.
    return first_s === nothing ? nothing : min(first_s + 1e-4 * (to_s - from_s), to_s)
end

# The slope at each of some even samples, exact for a parabola.
function sample_slopes(values)
    inner = [(values[k + 1] - values[k - 1]) / 2 for k in 2:(length(values) - 1)]
    return [2 * (values[2] - values[1]) - inner[1]; inner;
            2 * (values[end] - values[end - 1]) - inner[end]]
end

# Where a function that rises and then falls is highest, by golden section.
function highest_point(value, low_s, high_s)
    ratio = (sqrt(5) - 1) / 2
    smallest_s = 1e-5 * (high_s - low_s)
    left_s, right_s = high_s - ratio * (high_s - low_s), low_s + ratio * (high_s - low_s)
    left, right = value(left_s), value(right_s)
    while high_s - low_s > max(smallest_s, 4eps(high_s))
        if left > right
            high_s, right_s, right = right_s, left_s, left
            left_s = high_s - ratio * (high_s - low_s)
            left = value(left_s)
        else
            low_s, left_s, left = left_s, right_s, right
            right_s = low_s + ratio * (high_s - low_s)
            right = value(right_s)
        end
    end
    return (low_s + high_s) / 2
end

# Go back to a time during the last step. It must be a stop again if one was passed.
function go_back!(run::VariableRun, t, stop)
    (; solver, knots) = run
    wasAtStop = solver.t >= stop
    passed = view(knots, searchsortedfirst(knots, nextfloat(t)):searchsortedlast(knots, solver.t))
    change_t_via_interpolation!(solver, t)
    wasAtStop && add_tstop!(solver, stop)
    foreach(knot -> add_tstop!(solver, knot), passed)
    derivative_discontinuity!(solver, true)
end

function handle_event!(run::VariableRun, t)
    settle!(run.compiled, states(run), seen(run.window, t))
    record!(run.simulation, states(run), t, seen(run.window, t))
    finish_moment!(run.compiled)
    derivative_discontinuity!(run.solver, true)
end

function allow_errors!(run::VariableRun, allowed)
    run.solver.opts.dtmin = allowed ? run.longest_s / 20 : run.usualSmallest_s
    run.solver.opts.force_dtmin = allowed
    run.closeCrossings = 0
end

# ---- The stiff solver ----

# How the derivatives change with the states and with time, for the stiff solver, from small
# differences. The solver's own version would also compare values from the two sides of a
# switch, see an almost infinite slope there, and take tiny steps.
function rate_slopes(compiled, seen)
    stateCount = length(compiled.x)
    here, there, trial, on = zeros(stateCount), zeros(stateCount), zeros(stateCount),
    copy(compiled.on)
    function start!(x, t)
        evaluate_derivatives!(here, compiled, x, seen(t))
        copyto!(on, current_conditions(compiled))
        copyto!(trial, x)
    end
    # Fill `column`, given a small change, or return false if that crosses a switch.
    function compare!(column, t, signedChange)
        evaluate_derivatives!(there, compiled, trial, t)
        current_conditions(compiled) == on || return false
        column .= (there .- here) ./ signedChange
        return true
    end
    function by_state!(J, x, parameters, t)
        start!(x, t)
        fill!(J, 0)
        for k in 1:stateCount
            change = sqrt(eps()) * max(1, abs(x[k]))
            for signedChange in (change, -change)
                trial[k] = x[k] + signedChange
                compare!(view(J, :, k), seen(t), trial[k] - x[k]) && break
            end
            trial[k] = x[k]
        end
    end
    function by_time!(slopes, x, parameters, t)
        start!(x, t)
        fill!(slopes, 0)
        now, change = seen(t), sqrt(eps()) * max(1, abs(t))
        for later in (now + change, now - change)
            seen(later) == later && compare!(slopes, later, later - now) && break
        end
    end
    return by_state!, by_time!
end

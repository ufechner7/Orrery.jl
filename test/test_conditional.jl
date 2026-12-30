module ConditionalTests

using Embody, Test

function connect_all!(model, connections...)
    (foreach(connection -> connect!(model, connection), connections); model)
end

# A model with one input `u` and one output `y`, and some blocks between them.
function part(blocks, connections...)
    model = Model("part")
    add!(model, "u", Inport())
    foreach(block -> add!(model, block...), blocks)
    add!(model, "y", Outport())
    return connect_all!(model, connections...)
end
integral(x0 = 0.0) = part(["x" => Integrator(x0)], "u.out" => "x.in", "x.out" => "y.in")

# `inner` with a clock-like input and a control signal.
function with_control(inner, input, control; port = "enable", options...)
    model = Model("m")
    add!(model, "in", input)
    add!(model, "c", control)
    add!(model, "s", inner; options...)
    add!(model, "o", Scope())
    return connect_all!(model, "in.out" => "s.u", "c.out" => "s.$port", "s.y" => "o.in")
end

# A signal given by a function of time, whose jumps the solver is not told about.
struct OfTime <: AbstractBlock
    f::Function
end
Embody.outports(::OfTime) = (Port(:out),)
Embody.outputs!(y, block::OfTime, x, z, u, t) = (y[1][] = block.f(t); nothing)

# On from 1 to 2, from 3 to 4, and so on.
pulse() = OfTime(t -> -sin(pi * t))
# Read a result at any time, on a straight line between the steps.
function at(result, name, t)
    k = findlast(<=(t), result.time)
    k == length(result.time) && return result[name][k]
    share = (t - result.time[k]) / (result.time[k + 1] - result.time[k])
    return result[name][k] + share * (result[name][k + 1] - result[name][k])
end
SOLVERS = ((;), (; method = "stiff"), (; step = 0.01),
    (; step = 0.01, method = "euler"), (; step = 0.01, method = "heun"))

@testset "enabled: $states, $outputs, $solver" for states in ("held", "reset"),
    outputs in ("held", "reset"), solver in SOLVERS
    model = with_control(
        integral(5), Constant(2), pulse(); runs = "enabled", states, outputs)
    result = simulate(model; stop = 4, solver...)        # on from 1 to 2 and from 3 to 4
    fixed = haskey(solver, :step)
    allowed = fixed ? 0.05 : 1e-6
    off = outputs == "held" ? 7 : 0
    @test at(result, "s.y", 0.5) == 0                # it has not run yet
    @test at(result, "s.y", 1.5) ≈ 6 atol = allowed
    @test at(result, "s.y", 2.5) ≈ off atol = allowed
    @test at(result, "s/x.out", 2.5) ≈ 7 atol = allowed
    @test at(result, "s.y", 3.5) ≈ (states == "held" ? 8 : 6) atol = allowed
    @test result["s.y"] == result["s/y.in"] == result["o.in"]
    fixed || @test count(
        k -> result.time[k] == result.time[k - 1] &&
             isapprox(result.time[k], 3; atol = 1e-9), 2:length(result.time)) >= 1
end

@testset "held values are those from before a jump" for solver in SOLVERS
    # The input jumps at the moment the subsystem is switched off, and only a wire is inside.
    wire = part([], "u.out" => "y.in")
    model = with_control(wire, Step(; time = 1, before = 3, after = 9),
        Step(; time = 1, before = 1, after = 0); runs = "enabled")
    result = simulate(model; stop = 2, solver...)
    @test all(==(3), result["s.y"]) && result["in.out"][end] == 9
    # Both follow from the same signal, which has no jump: the time must be found.
    model = Model("m")
    add!(model, "t", Clock())
    add!(model, "half", Constant(0.505))
    add!(model, "later", Compare(">"))
    add!(model, "not", Logic("not"))
    add!(model, "s", wire; runs = "enabled")
    add!(model, "pick", Switch())
    add!(model, "a", Constant(3))
    add!(model, "b", Constant(9))
    connect_all!(model, "t.out" => "later.in1", "half.out" => "later.in2",
        "later.out" => "not.in1", "not.out" => "s.enable",
        "b.out" => "pick.in1", "later.out" => "pick.control", "a.out" => "pick.in2", "pick.out" => "s.u")
    @test all(==(3), simulate(model; stop = 1, solver...)["s.y"])
end

@testset "sampled blocks inside" begin
    counter = part(["sum" => Sum("++"), "z" => UnitDelay(0.1)], "u.out" => "sum.in1",
        "z.out" => "sum.in2", "sum.out" => "z.in", "sum.out" => "y.in")
    for (states, last) in (("held", 20), ("reset", 10))
        # Samples at 0.5 to 1.4, and at 2.5 to 3.4.
        model = with_control(counter, Constant(1),
            OfTime(t -> (t > 0.45 && t < 1.45) || (t > 2.45 && t < 3.45) ? 1 : 0);
            runs = "enabled", states)
        for solver in ((;), (; step = 0.05))
            result = simulate(model; stop = 4, solver..., maxstep = 0.05)
            @test at(result, "s.y", 0.3) == 0 && at(result, "s.y", 1.0) ≈ 6 &&
                  at(result, "s.y", 2) == 10 && result["s.y"][end] == last
        end
    end
end

@testset "blocks that remember times" begin
    # Inside, no time passes while it is off.
    limited = part(["l" => RateLimiter(-1, 1)], "u.out" => "l.in", "l.out" => "y.in")
    result = simulate(
        with_control(limited, Step(; time = 0.5, after = 10), OfTime(t -> cos(pi * t / 2)); runs = "enabled");
        stop = 4)
    @test at(result, "s.y", 2) ≈ 0.5 atol = 1e-6                 # off from 1 to 3
    @test result["s.y"][end] ≈ 1.5 atol = 1e-6
    late = part(["l" => TimeDelay(0.5)], "u.out" => "l.in", "l.out" => "y.in")
    model = with_control(late, Clock(), OfTime(t -> cos(pi * t / 2)); runs = "enabled")
    result = simulate(model; stop = 4, maxstep = 0.02)
    @test at(result, "s.y", 2) ≈ 0.5 atol = 1e-6
    @test at(result, "s.y", 3.25) ≈ 0.75 atol = 0.03             # still what came in before it was off
    @test result["s.y"][end] ≈ 3.5 atol = 1e-6
end

@testset "nested" begin
    # The inner one is on when t < 3, the outer one when 1 < t < 2 or t > 2.5.
    outer = Model("outer")
    add!(outer, "u", Inport())
    add!(outer, "inner_on", Inport())
    add!(outer, "x", Integrator())
    add!(outer, "y", Outport())
    add!(outer, "w", Outport())
    add!(outer, "s", integral(); runs = "enabled")
    connect_all!(outer, "u.out" => "s.u", "inner_on.out" => "s.enable",
        "s.y" => "y.in", "u.out" => "x.in", "x.out" => "w.in")
    model = Model("m")
    add!(model, "one", Constant(1))
    add!(model, "t", Clock())
    add!(model, "a", OfTime(t -> 3 - t))
    add!(model, "b", OfTime(t -> t < 2.25 ? (t-1)*(2-t) : t - 2.5))
    add!(model, "o", outer; runs = "enabled")
    connect_all!(model, "one.out" => "o.u", "a.out" => "o.inner_on", "b.out" => "o.enable")
    for solver in ((;), (; method = "stiff"), (; step = 0.001))
        result = simulate(model; stop = 4, solver...)
        @test result["o.y"][end] ≈ 1.5 atol = 2e-3
        @test result["o.w"][end] ≈ 2.5 atol = 2e-3
        @test at(result, "o.w", 2.4) ≈ 1 atol = 2e-3
    end
    # Enabling the outer one afresh resets the inner one too.
    model.blocks[model.numbers["o"]] = Subsystem(outer; runs = "enabled", states = "reset")
    result = simulate(model; stop = 4)
    @test result["o.y"][end] ≈ 0.5 atol = 1e-6
    @test result["o.w"][end] ≈ 1.5 atol = 1e-6
end

@testset "triggered: $edge" for (edge, times) in ("rising" => [1, 3], "falling" => [2, 4], "either" =>
    [1, 2, 3, 4])
    hold = part([], "u.out" => "y.in")
    count = part(["sum" => Sum("++"), "z" => UnitDelay(0)], "u.out" => "sum.in1",
        "z.out" => "sum.in2", "sum.out" => "z.in", "sum.out" => "y.in")
    for solver in SOLVERS
        allowed = haskey(solver, :step) ? 0.011 : 1e-9
        result = simulate(
            with_control(hold, Clock(), pulse(); port = "trigger", runs = edge);
            stop = 4.5, solver...)
        for t in 0.5:4.4
            @test at(result, "s.y", t) ≈ maximum(filter(<=(t), times); init = 0) atol = allowed
        end
        result = simulate(
            with_control(count, Constant(1), pulse(); port = "trigger", runs = edge);
            stop = 4.5, solver...)
        @test [at(result, "s.y", t) for t in 0.5:4.5] ==
              [Base.count(<=(t), times) for t in 0.5:4.5]
    end
end

@testset "triggered by samples" begin
    # A signal that changes at each sample: on at 0.1, off at 0.2, and so on.
    count = part(["sum" => Sum("++"), "z" => UnitDelay(0; x0 = 10)], "u.out" => "sum.in1",
        "z.out" => "sum.in2", "sum.out" => "z.in", "sum.out" => "y.in")
    model = with_control(count, Constant(1), Constant(0); port = "trigger", runs = "rising")
    add!(model, "z", UnitDelay(0.1))
    add!(model, "not", Logic("not"))
    delete!(model.sources, (model.numbers["s"], 2))
    connect_all!(model, "z.out" => "not.in1", "not.out" => "z.in", "z.out" => "s.trigger")
    @test simulate(model; stop = 1)["s.y"][end] == 15
    @test simulate(model; stop = 1, step = 0.05)["s.y"][end] == 15
    # On from the start is not an edge.
    model = with_control(count, Constant(1), Constant(1); port = "trigger", runs = "either")
    @test simulate(model; stop = 1)["s.y"][end] == 0
end

@testset "one part switches another on at the same moment" begin
    # The trigger stores the time, and that enables the integrator.
    model = Model("m")
    add!(model, "t", Clock())
    add!(model, "wave", pulse())
    add!(model, "one", Constant(1))
    add!(model, "i", integral(); runs = "enabled")
    add!(model, "s", part([], "u.out" => "y.in"); runs = "rising")
    connect_all!(model, "t.out" => "s.u", "wave.out" => "s.trigger",
        "s.y" => "i.enable", "one.out" => "i.u")
    for solver in ((;), (; method = "stiff"))
        result = simulate(model; stop = 2.5, solver...)
        @test result["i.y"][end] ≈ 1.5 atol = 1e-8
    end
end

@testset "operating points and linear models" begin
    lag = part(["g" => TransferFunction([3], [1, 2])], "u.out" => "g.in", "g.out" => "y.in")
    m(on) = with_control(lag, Inport(), Constant(on); runs = "enabled")
    point = trim(m(1); free = ["in.out"], targets = ["s.y" => 6])
    @test point["in.out"] ≈ 4
    result = simulate(m(1); from = point, stop = 1)
    @test all(≈(6), result["s.y"])
    system = linearise(m(1), "in.out", "s.y")
    @test system.A ≈ [-2;;] && (system.C * system.B) ≈ [3;;]
    @test all(iszero, linearise(m(0), "in.out", "s.y").D) &&
          isempty(linearise(m(0), "in.out", "s.y").A)
    # A run can go on from any moment, also one where the outputs are held.
    whole = with_control(
        integral(5), Constant(2), pulse(); runs = "enabled", states = "reset")
    for t in (0.5, 1.5, 2.5)
        point = operating_point(whole; time = t)
        rest = simulate(whole; from = point, start = t, stop = 2.9)
        @test rest["s.y"][end] ≈ 7 atol = 1e-6
    end
    @test operating_point(whole; time = 2.5)["s.y"] ≈ 7 atol = 1e-6
end

@testset "mistakes" begin
    @test_throws "runs" Subsystem(integral(); runs = "sometimes")
    inner = Model("inner")
    add!(inner, "enable", Inport())
    @test_throws "rename the Inport" Subsystem(inner; runs = "enabled")
    @test inner |> Subsystem isa Subsystem
    for (block, reason) in (
        Integrator() => "works continuously", RateLimiter(-1, 1) => "works continuously",
        TimeDelay(1) => "works continuously",
        UnitDelay(0.1) => "own sample time")
        model = with_control(part(["b" => block], "u.out" => "b.in", "b.out" => "y.in"),
            Constant(1), Constant(1); port = "trigger", runs = "rising")
        @test_throws "`s/b`" simulate(model; stop = 1)
        @test_throws reason simulate(model; stop = 1)
    end
    model = with_control(part(["b" => UnitDelay(0)], "u.out" => "b.in", "b.out" => "y.in"),
        Constant(1), Constant(1); runs = "enabled")
    @test_throws "only inside a triggered subsystem" simulate(model; stop = 1)
    model = with_control(integral(), Constant(1), Constant(1); runs = "enabled")
    delete!(model.sources, (model.numbers["s"], 2))
    @test_throws "s.enable" simulate(model; stop = 1)
    # Whether it runs cannot depend on what it then computes.
    connect!(model, "s.y" => "s.enable")
    @test_throws "algebraic loop" simulate(model; stop = 1)
end

end

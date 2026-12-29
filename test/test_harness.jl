module HarnessTests

using SimulationLink, Test
using LinearAlgebra: eigvals

function build(blocks, connections)
    model = Model("test")
    foreach(b -> add!(model, b...), blocks)
    foreach(connection -> connect!(model, connection), connections)
    return model
end
near(a, b; atol = 1e-8) = size(a) == size(b) && isapprox(a, b; atol)

const HARNESS = joinpath(pkgdir(SimulationLink), "examples", "aircraft_trim_harness.toml")

# The aircraft written out by hand: states [path, speed, pitch rate, pitch, altitude].
function flight(x, u; m = 1100, Cma = -0.9)
    g, V, q, theta, h = x
    entry, T = u[1], 3000u[2]
    a = theta - g
    L = 9.8V^2 * (0.3 + 5a + 0.4entry)
    D = 0.294V^2 + 0.054L^2 / (9.8V^2)
    M = 14.7V^2 * (0.04 + Cma * a - 1.2entry - 9q / V)
    return [(L + T * sin(a)) / (m * V) - 9.81cos(g) / V,
        (T * cos(a) - D) / m - 9.81sin(g), M / 1800, q, V * sin(g)]
end
# Exact derivatives, by a tiny step along the imaginary axis.
function exact(f, v)
    reduce(hcat, [imag.(f([v[i] + (i == k) * 1e-30im for i in eachindex(v)])) ./ 1e-30
                  for k in eachindex(v)])
end
function states(point)
    [point["aircraft/$name"]
     for name in ("path", "speed", "pitch_rate", "pitch", "altitude")]
end

function level_flight(; speed = 60, options...)
    spec = operspec(HARNESS; options...)
    spec.states["aircraft/altitude"].known = true
    spec.outputs["speed"].y = speed
    spec.outputs["speed"].known = true
    return spec
end

@testset "trim the aircraft harness" begin
    spec = operspec(HARNESS)
    @test [entry.name for entry in spec.inputs] == ["elevator", "throttle"]
    @test [entry.name for entry in spec.outputs] ==
          ["speed", "alpha", "pitch", "altitude", "climb"]
    @test length(spec.states) == 5 && spec.states["aircraft/speed"].x == 50 &&
          spec.states[1].steady

    for parameters in ((;), (mass = 1300,), Dict("mass" => 900, "Cma" => -0.5))
        point = findop(HARNESS, level_flight(; parameters); parameters)
        values = Dict(Symbol(k) => v for (k, v) in pairs(parameters))
        u = [point["elevator"], point["throttle"]]
        aircraft(x, u) = flight(x, u; m = get(values, :mass, 1100), Cma = get(values, :Cma, -0.9))
        @test point.converged && point["speed"] ≈ 60 && point["altitude"] == 1000
        @test maximum(abs, aircraft(states(point), u)) < 1e-9

        sys = linearise(HARNESS, point; parameters)
        # The marked points: elevator to speed and pitch. Altitude does not matter to them.
        order = [findfirst(==("aircraft/$name"), sys.states)
                 for name in ("path", "speed", "pitch_rate", "pitch")]
        A = exact(x -> aircraft(x, u), states(point))[1:4, 1:4]
        B = exact(u -> aircraft(states(point), u), u)[1:4, 1:1]
        @test near(sys.A[order, order], A; atol = 1e-7) &&
              near(sys.B[order, :], B; atol = 1e-7)
        @test sys.inputs == ["elevator.out"] &&
              sys.outputs == ["aircraft.V", "aircraft.theta"]
        @test near(sys.C[:, order], [0 1 0 0; 0 0 0 1])

        result = simulate(HARNESS; from = point, stop = 5, parameters)
        @test all(≈(60; atol = 1e-6), result["speed"]) &&
              all(≈(1000; atol = 1e-5), result["altitude"])
    end
end

@testset "limits, known values and climbs" begin
    # A steady climb of 3 m/s: the altitude is not steady.
    spec = level_flight()
    spec.states["aircraft/altitude"].steady = false
    climb = spec.outputs["climb"]
    climb.y = 3
    climb.known = true
    point = findop(HARNESS, spec)
    @test point.converged && point["climb"] ≈ 3 && point["speed"] ≈ 60
    @test simulate(HARNESS; from = point, stop = 10)["altitude"][end] ≈ 1030 atol = 1e-4

    # With the throttle limited, the wanted speed cannot be reached.
    spec = level_flight()
    spec.inputs["throttle"].max = 0.3
    point = @test_logs (:warn, r"could not meet every requirement") findop(HARNESS, spec)
    @test !point.converged && point["throttle"] <= 0.3 &&
          occursin("NOT every requirement", point.report)
    # Let the speed go, within limits, and it can.
    spec.outputs["speed"].known = false
    spec.outputs["speed"].min, spec.outputs["speed"].max = 25, 45
    point = findop(HARNESS, spec)
    @test point.converged && 25 - 1e-6 <= point["speed"] <= 45 + 1e-6 &&
          point["throttle"] <= 0.3
    @test maximum(abs, flight(states(point), [point["elevator"], point["throttle"]])) < 1e-6

    # A known input stays, and the speed follows from it.
    spec = operspec(HARNESS)
    spec.states["aircraft/altitude"].known = true
    spec.inputs["elevator"].u = -0.02
    spec.inputs["elevator"].known = true
    point = findop(HARNESS, spec)
    @test point.converged && point["elevator"] == -0.02 &&
          maximum(abs, flight(states(point), [-0.02, point["throttle"]])) < 1e-8

    # A speed sweep, each search starting from the last answer.
    model, point = load_model(HARNESS), nothing
    elevators = map(40:10:80) do speed
        spec = operspec(model; guess = point)
        spec.states["aircraft/altitude"].known = true
        spec.outputs["speed"].y, spec.outputs["speed"].known = speed, true
        point = findop(model, spec)
        @test point.converged
        point["elevator"]
    end
    @test issorted(elevators)          # faster needs the nose further down

    # From far away: nearly stopped, much too fast, or pointing the wrong way.
    for (speed, pitch, path) in ((3, 0, 0), (400, 0.5, -1), (100, -1.5, 1.4), (
        20, 1.5, -1.4))
        spec = level_flight()
        spec.states["aircraft/speed"].x = speed
        spec.states["aircraft/pitch"].x = pitch
        spec.states["aircraft/path"].x = path
        spec.inputs["throttle"].min, spec.inputs["throttle"].max = 0, 1
        point = findop(HARNESS, spec)
        @test point.converged && point["speed"] ≈ 60 && abs(point["climb"]) < 1e-6
    end

    # Any other signal can be restricted: at 1 g the lift is close to the weight.
    spec = operspec(model)
    spec.states["aircraft/altitude"].known = true
    lift = addoutputspec!(spec, model, "aircraft/lift")
    lift.y, lift.known = 10700, true
    @test findop(model, spec)["aircraft/lift"] ≈ 10700
end

@testset "specification entries" begin
    model = build(
        ["u" => Inport(size = (2,)),
            "x" => StateSpace([0 1; -2 -3], [1 0; 0 1], [1 0; 0 1]),
            "y" => Outport(size = (2,))],
        ["u.out" => "x.in", "x.out" => "y.in"])
    spec = operspec(model)
    spec.outputs["y"].y = [3, 4]
    spec.outputs[1].known = true
    @test spec.outputs["y"].known == [true, true]
    point = findop(model, spec)
    @test point["u"] ≈ [-4, 18] && point["y"] ≈ [3, 4]
    spec.states["x"].known = [true, false]            # x[1] stays 0, against the target
    @test !(@test_logs (:warn,) findop(model, spec)).converged
    @test_throws "there is no `z` here; there is `y`" spec.outputs["z"]
    @test_throws "has no `x`; it has `y`" spec.outputs["y"].x
    @test_throws "must be one value, or 2" spec.outputs["y"].y = [1, 2, 3]
    @test_throws "true or false" spec.outputs["y"].known = 1
    spec.inputs["u"].min = 5
    spec.inputs["u"].max = 1
    @test_throws "`min` is above `max`" findop(model, spec)
    @test_throws "does not fit" findop(load_model(HARNESS), operspec(model))
    @test occursin("Required", sprint(show, MIME("text/plain"), operspec(model)))

    # Equal limits are the same as a known value.
    spec = operspec(model)
    spec.inputs["u"].min = [-4, -Inf]
    spec.inputs["u"].max = [-4, Inf]
    spec.outputs["y"].y = [3, 4]
    spec.outputs["y"].known = true
    @test (point = findop(model, spec)).converged && point["u"] ≈ [-4, 18]

    # Nothing is defined where the search starts.
    bad = build(
        ["u" => Inport(), "f" => Formula("log(u - 5)"; inputs = "u"), "x" => Integrator()],
        ["u.out" => "f.u", "f.out" => "x.in"])
    @test_throws "infinite or undefined" findop(bad, operspec(bad))
    spec = operspec(bad)
    spec.inputs["u"].u = 5.5
    @test findop(bad, spec)["u"] ≈ 6

    # A sampled integrator is one state, although it stores more.
    model = build(
        ["u" => Inport(), "i" => DiscreteIntegrator(0.1; x0 = 2), "y" => Outport()],
        ["u.out" => "i.in", "i.out" => "y.in"])
    spec = operspec(model)
    @test spec.states["i"].x == 2
    spec.states["i"].x, spec.states["i"].known = 5, true
    point = findop(model, spec)
    @test point["y"] == 5 && abs(point["u"]) < 1e-10
    @test all(==(5), simulate(model; from = point, stop = 1)["y"])
end

@testset "linear analysis points" begin
    # r - x through gain 5 into x' = -x + u: loop gain 5 / (s + 1).
    model = build(
        ["r" => Inport(), "e" => Sum("+-"), "k" => Gain(5),
            "x" => StateSpace(-1, 1, 1), "y" => Outport()],
        ["r.out" => "e.in1", "x.out" => "e.in2",
            "e.out" => "k.in", "k.out" => "x.in", "x.out" => "y.in"])
    G(system, s) = only(system.C * ((s * one(system.A) - system.A) \ system.B) + system.D)
    s = 0.7im
    L = 5 / (s + 1)
    @test G(linearise(model), s) ≈ L / (1 + L)
    @test G(linearise(model, [linio("k", "input"), linio("x", "output")]), s) ≈
          1 / (s + 1) / (1 + L)
    @test G(linearise(model, [linio("k", "openinput"), linio("x", "output")]), s) ≈
          1 / (s + 1)
    @test G(linearise(model, [linio("r", "input"), linio("x", "openoutput")]), s) ≈ L
    @test G(
        linearise(model, [
            linio("e", "input"), linio("k", "output"), linio("x", "loopbreak")]), s) ≈ 5
    @test G(linearise(model, linio("k", "looptransfer")), s) ≈ -L
    @test G(linearise(model, linio("k", "sensitivity")), s) ≈ 1 / (1 + L)
    @test G(linearise(model, linio("k", "compsensitivity")), s) ≈ -L / (1 + L)
    # Two marks on one signal act together.
    @test G(linearise(model, [linio("k", "openinput"), linio("k", "openoutput")]), s) ≈ -L
    # A break leaves the ports of the diagram in use.
    @test G(linearise(model, linio("x", "loopbreak")), s) ≈ L

    setlinio!(model, linio("k", "looptransfer"))
    @test G(linearise(model), s) ≈ -L && G(linearize(model, 1.5), s) ≈ -L
    path = joinpath(mktempdir(), "m.toml")
    save_model(path, model)
    @test getlinio(load_model(path)) == getlinio(model) && G(linearise(path), s) ≈ -L
    @test_throws "unknown type" linio("k", "inputs")
    @test_throws "input twice" linearise(
        model, [linio("k", "input"), linio("x.in", "openinput"), linio("x", "output")])
    write(path, replace(read(path, String), "signal = \"k\"" => "signal = \"kk\""))
    @test_throws "there is no signal `kk`" load_model(path)

    # The same with a sampled controller: the loop is cut at its held output.
    model = build(
        ["r" => Inport(), "e" => Sum("+-"), "h" => ZeroOrderHold(0.1),
            "k" => Gain(3), "x" => StateSpace(-1, 1, 1)],
        ["r.out" => "e.in1", "x.out" => "e.in2",
            "e.out" => "h.in", "h.out" => "k.in", "k.out" => "x.in"])
    z = exp(0.05im)
    L = 3 * (1 - exp(-0.1)) / (z - exp(-0.1))
    for signal in ("h", "k", "e")
        @test G(linearise(model, linio(signal, "looptransfer")), z) ≈ -L
        @test G(linearise(model, linio(signal, "sensitivity")), z) ≈ 1 / (1 + L)
    end
end

@testset "inputs from data" begin
    model = build(
        ["a" => Inport(), "b" => Inport(size = (2,)), "xa" => Integrator(),
            "xb" => Integrator([0, 0]), "ya" => Outport(), "yb" => Outport(size = (2,))],
        ["a.out" => "xa.in", "b.out" => "xb.in", "xa.out" => "ya.in", "xb.out" => "yb.in"])
    # A triangle, whose integral is known exactly at the end and at its peak.
    t, u = [0, 1, 1.25, 1.5, 9], [0, 0, 4, 0, 0]
    result = simulate(model; stop = 10, inputs = ["a" => (t, u)])
    @test result["ya"][end] ≈ 1 atol = 1e-9
    @test maximum(result["a"]) == 4                 # the brief peak is not stepped over
    @test all(==(0), result["yb"])
    # Everything in one matrix, in the order of the blocks. The last value is held.
    result = simulate(model; stop = 4, inputs = [[0, 1, 2] [0, 1, 1] [1, 1, 1] [0, 0, 2]])
    @test result["ya"][end] ≈ 3.5 && result["yb"][end, :] ≈ [4, 5]
    # Jumps: a time given twice, or values that are held.
    result = simulate(model; stop = 2, inputs = Dict("a" => ([0, 1, 1, 2], [1, 1, 3, 3])))
    @test result["ya"][end] ≈ 4 && count(==(1), result.time) == 2
    result = simulate(model; stop = 2, inputs = (a = ([0, 0.5, 1], [1, 2, 3]),), interpolate = false)
    @test result["ya"][end] ≈ 4.5
    @test simulate(model; stop = 2, step = 0.25,
        inputs = (a = ([0, 0.5, 1], [1, 2, 3]),), interpolate = false)["ya"][end] ≈ 4.5
    # Functions and constants.
    result = simulate(model; stop = 2, inputs = ["a" => cos, "b" => [1, 2]])
    @test result["ya"][end] ≈ sin(2) atol = 1e-6
    @test result["yb"][end, :] ≈ [2, 4]
    @test all(==(0), simulate(model; stop = 1)["ya"])                 # the model is unchanged

    @test_throws "no `Inport` named `c`" simulate(model; stop = 1, inputs = ["c" => 1])
    @test_throws "needs 4 columns" simulate(model; stop = 1, inputs = [0 1; 1 1])
    @test_throws "increasing order" simulate(model; stop = 1, inputs = ["a" =>
        ([1, 0], [1, 1])])
    @test_throws "one row of 2 value(s)" simulate(model; stop = 1, inputs = ["b" =>
        ([0, 1], [1, 1])])
    @test_throws "at most twice" simulate(model; stop = 1, inputs = ["a" =>
        ([0, 0, 0], [1, 2, 3])])
    @test_throws "given twice" simulate(model; stop = 1, inputs = ["a" => 1, "a.out" => 2])

    # Data gives whole values, also when starting from an operating point.
    lag = build(["u" => Inport(), "x" => StateSpace(-1, 1, 1), "y" => Outport()],
        ["u.out" => "x.in", "x.out" => "y.in"])
    spec = operspec(lag)
    spec.outputs["y"].y, spec.outputs["y"].known = 3, true
    point = findop(lag, spec)
    @test all(≈(3), simulate(lag; from = point, stop = 2)["y"])
    @test all(≈(3), simulate(lag; from = point, stop = 2, inputs = ["u" => 3])["y"])
    @test simulate(lag; from = point, stop = 2, inputs = ["u" => 0])["y"][end] ≈ 3exp(-2) atol = 1e-5
    # A point reached with data can be left without it, and keeps the input's value.
    later = findop(lag, 40; inputs = ["u" => 7])
    @test later["u"] == 7 &&
          all(≈(7; atol = 1e-5), simulate(lag; from = later, stop = 1)["y"])
end

@testset "a model file by name" begin
    path = joinpath(mktempdir(), "m.toml")
    text = """
    format_version = 1
    name = "m"
    [simulation]
    stop = 2.0
    solver = "euler"
    step = 0.5
    [variables]
    k = 2.0
    [[blocks]]
    name = "u"
    type = "Constant"
    value = { param = "k" }
    [[blocks]]
    name = "x"
    type = "Integrator"
    [[connections]]
    from = "u.out"
    to = "x.in"
    """
    write(path, text)
    result = sim(path)
    @test result.time == 0:0.5:2 && result["x"][end] == 4                 # the file's own settings
    @test sim(path; parameters = (k = 3,), stop = 1)["x"][end] == 3
    @test read(path, String) == text
    @test_throws "no variable `oops`" sim(path; parameters = (oops = 3,))
    @test sim(path; maxstep = 0.1).time != 0:0.5:2
end

@testset "maxstep keeps the solver of the file" begin
    path = joinpath(mktempdir(), "stiff.toml")
    model = Model("stiff")
    add!(model, "s", Step(time = 0.1))
    add!(model, "f", TransferFunction([1], [1e-5, 1]))
    connect!(model, "s.out" => "f.in")
    save_model(path, model)
    write(path, read(path, String) * "\n[simulation]\nstop = 1.0\nsolver = \"stiff\"\n")
    # The usual solver would need tens of thousands of points.
    @test length(sim(path).time) < 3000 && length(sim(path; maxstep = 0.002).time) < 3000
    @test length(sim(path; maxstep = 0.002, method = "variable").time) > 10_000
end

@testset "the example script" begin
    out = joinpath(mktempdir(), "log.txt")
    script = Module(:Script)
    open(out, "w") do io
        redirect_stdout(
            () -> Base.include(script, joinpath(pkgdir(SimulationLink), "examples", "aircraft_trim.jl")),
            io)
    end
    result, point, system = (Base.invokelatest(getglobal, script, name)
    for name in (:out, :trimPoint, :system))
    @test point.converged && length(system.states) == 4 &&
          occursin("Every requirement is met", point.report)
    # Before the pulse nothing happens, and it raises the nose after.
    @test all(≈(60; atol = 1e-5), result["speed"][result.time .< 1])
    @test maximum(result["pitch"]) > point["pitch"] + 0.01
end

end

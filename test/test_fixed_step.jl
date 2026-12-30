module FixedStepTests

using Embody, Test

function build(blocks, connections)
    model = Model("test")
    foreach(block -> add!(model, block...), blocks)
    foreach(connection -> connect!(model, connection), connections)
    return model
end

# x'' = -x, starting at x = 1.
function oscillator()
    build(["v" => Integrator(), "x" => Integrator(1), "k" => Gain(-1)],
        ["v.out" => "x.in", "x.out" => "k.in", "k.out" => "v.in"])
end

@testset "each method has its order of accuracy" begin
    worst(method, step) = (result = simulate(oscillator(); stop = 2, step, method);
        maximum(abs, result["x.out"] .- cos.(result.time)))
    for (method, order) in (("euler", 1), ("heun", 2), ("rk4", 4))
        @test log2(worst(method, 0.02) / worst(method, 0.01)) ≈ order atol = 0.1
    end
    # The first Euler step can be done by hand.
    result = simulate(oscillator(); stop = 0.1, step = 0.1, method = "euler")
    @test result["x.out"] == [1, 1] && result["v.out"] == [0, -0.1]
end

@testset "steps are regular and repeatable" begin
    result = simulate(oscillator(); stop = 1, step = 0.1)
    @test result.time == [k / 10 for k in 0:10]
    @test simulate(oscillator(); stop = 1, step = 0.1).values == result.values
    @test simulate(oscillator(); stop = 0.25, step = 0.1).time == [0, 0.1, 0.2, 0.25]     # a shorter last step
    @test simulate(oscillator(); start = 1, stop = 2, step = 0.25).time ==
          [1, 1.25, 1.5, 1.75, 2]
end

@testset "jumps and samples" begin
    model = build(
        ["s" => Step(time = 0.3), "h" => ZeroOrderHold(0.2),
            "x" => Integrator(), "y" => Integrator()],
        ["s.out" => "x.in", "s.out" => "h.in", "h.out" => "y.in"])
    result = simulate(model; stop = 1, step = 0.1)
    @test result["x.out"][end] ≈ 0.7 && result["y.out"][end] ≈ 0.6
    @test count(==(0.3), result.time) == 2 && count(==(0.4), result.time) == 2

    # The motor demo, compared with the variable-step solver.
    demo = load_model(joinpath(pkgdir(Embody), "examples", "digital_motor_control.toml"))
    fixed, exact = simulate(demo; stop = 2, step = 0.0005),
    simulate(demo; stop = 2, reltol = 1e-10, abstol = 1e-10)
    at(result, t) = result["motor.speed"][findlast(==(t), result.time)]
    @test all(k -> isapprox(at(fixed, k / 100), at(exact, k / 100); atol = 1e-4), 0:200)
end

@testset "limits, resets and delays" begin
    model = build(["c" => Constant(1), "x" => Integrator(; upper = 0.5)], ["c.out" => "x.in"])
    @test maximum(simulate(model; stop = 1, step = 0.03)["x.out"]) == 0.5
    model = build(
        ["c" => Constant(1), "x" => Integrator(; reset = "rising"),
            "full" => Compare(">="), "top" => Constant(0.5)],
        ["c.out" => "x.in", "x.out" => "full.in1",
            "top.out" => "full.in2", "full.out" => "x.reset"])
    result = simulate(model; stop = 1.25, step = 1 / 64)
    @test result["x.out"][end] ≈ 0.25 && maximum(result["x.out"]) ≈ 0.5
    model = build(["t" => Clock(), "d" => TimeDelay(0.25)], ["t.out" => "d.in"])
    result = simulate(model; stop = 1, step = 0.05)
    @test result["d.out"][end] ≈ 0.75 atol = 1e-9
    @test_throws "must not exceed 0.25" simulate(model; stop = 1, step = 0.5)
end

@testset "mistakes" begin
    model = build(["t" => Clock(), "h" => ZeroOrderHold(0.1)], ["t.out" => "h.in"])
    @test_throws "does not fit the sample times" simulate(model; stop = 1, step = 0.03)
    @test simulate(model; stop = 1, step = 0.05).time[end] == 1
    @test_throws "unknown method" simulate(model; stop = 1, step = 0.1, method = "rk5")
    @test_throws "must be positive" simulate(model; stop = 1, step = 0)
    @test_throws "use a longer step" simulate(model; stop = 1, step = 1e-9)
    fast = build(["x" => Integrator(1), "k" => Gain(-1000)], [
        "x.out" => "k.in", "k.out" => "x.in"])
    @test_throws "try a shorter one" simulate(fast; stop = 100, step = 0.1)
end

end

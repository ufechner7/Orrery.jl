module TestPID

using Embody, Test
using LinearAlgebra: I

function build(blocks, connections)
    model = Model("test")
    foreach(block -> add!(model, block...), blocks)
    foreach(connection -> connect!(model, connection), connections)
    return model
end

const METHODS = ("back-calculation", "clamping", "none")

@testset "continuous" begin
    pid = PID(2, 3, 0.5; filter = 20)
    @test check_block(pid)
    result = simulate(build(["e" => Constant(1), "c" => pid], ["e.out" => "c.in"]); stop = 2)
    @test result["c.out"] ≈ (@. 2 + 3 * result.time + 0.5 * 20 * exp(-20 * result.time)) atol = 1e-5
    result = simulate(build(["e" => Clock(), "c" => pid], ["e.out" => "c.in"]); stop = 2)
    @test result["c.out"] ≈
          (@. 2 * result.time + 1.5 * result.time^2 + 0.5 * (1 - exp(-20 * result.time))) atol = 1e-5

    # Parts that are not used have no state, and only P and D act at once.
    states(block) = length(Embody.initial_continuous(block))
    @test map(states, (PID(1), PID(1, 1), PID(1, 0, 1), PID(0, 1, 1))) == (0, 1, 1, 2)
    @test Embody.feedthrough(PID(0, 1)) == (false,) &&
          Embody.feedthrough(PID(0, 0, 1)) == (true,)
end

@testset "sampled" begin
    T, N = 0.1, 15
    errors(t) = sin(3t) + 0.4
    for method in METHODS,
        (Kp, Ki, Kd) in ((2, 3, 0.5), (2, 3, 0), (0, 3, 0.5), (2, 0, 0.5)),
        filter in (N, Inf)
        pid = PID(Kp, Ki, Kd; period = T, filter, lower = -1.5,
            upper = 2, anti_windup = method, tracking = 4)
        @test check_block(pid)
        result = simulate(
            build(["e" => Sine(frequency = 3, bias = 0.4), "c" => pid], ["e.out" => "c.in"]);
            stop = 5)
        # The same controller written as differences between samples.
        integral, slope, before, expected = 0.0, 0.0, 0.0, Float64[]
        for k in 0:49
            difference = errors(k * T)
            share = 1 / (1 + (isinf(filter) ? 0 : 1 / (filter * T)))
            slope = (1 - share) * slope + share * (difference - before) / T
            wanted = Kp * difference + integral + Kd * slope
            out = clamp(wanted, -1.5, 2)
            push!(expected, out)
            pushing = (wanted > 2 && difference > 0) || (wanted < -1.5 && difference < 0)
            Ki == 0 ||
                (integral += T * (method == "clamping" && pushing ? 0 : Ki * difference) +
                             (method == "back-calculation" ? 4T * (out - wanted) : 0))
            before = difference
        end
        @test [result["c.out"][findlast(<=(k * T + 1e-9), result.time)] for k in 0:49] ≈
              expected atol = 1e-9
    end
end

@testset "limits" begin
    # The error is 1, then -1 from t = 3. The output reaches its limit of 2 at t = 1.
    integral = Dict("none" => 3.0, "clamping" => 1.02, "back-calculation" => 2 - exp(-2))
    for method in METHODS, solver in ("variable", "stiff")

        model = build(
            ["e" => Step(time = 3, before = 1, after = -1),
                "c" => PID(1, 1; upper = 2, anti_windup = method)],
            ["e.out" => "c.in"])
        result = simulate(model; stop = 5, method = solver)
        early, late = result.time .< 3, result.time .> 3
        @test result["c.out"][early] ≈ min.(1 .+ result.time[early], 2) atol = 1e-6
        @test result["c.out"][late] ≈ (integral[method] - 1) .- (result.time[late] .- 3) atol = 1e-5
        @test any(t -> isapprox(t, 1; atol = 1e-6), result.time)       # a step ends at the limit
    end

    # The integral must not switch on and off without end at the limit.
    model = build(
        ["e" => Clock(), "neg" => Formula("1 - 0.5*t"; inputs = "t"),
            "c" => PID(4, 4; upper = 1.5, anti_windup = "clamping")],
        ["e.out" => "neg.t", "neg.out" => "c.in"])
    @test length(simulate(model; stop = 5).time) < 500

    # In a loop whose actuator is limited, anti-windup reduces the overshoot.
    function overshoot(method; period = 0)
        model = build(
            ["r" => Constant(1), "e" => Sum("+-"),
                "c" => PID(4, 4; lower = -1.5, upper = 1.5, anti_windup = method, period),
                "p" => TransferFunction([1], [2, 1])],
            ["r.out" => "e.in1", "p.out" => "e.in2", "e.out" => "c.in", "c.out" => "p.in"])
        result = simulate(model; stop = 40)
        @test result["p.out"][end] ≈ 1 atol = 1e-4
        @test all(u -> -1.5 <= u <= 1.5, result["c.out"])
        return maximum(result["p.out"]) - 1
    end
    for period in (0, 0.05)
        @test overshoot("back-calculation"; period) < overshoot("none"; period) / 2
        @test overshoot("clamping"; period) < overshoot("none"; period) / 2
    end
end

@testset "trim and linearise" begin
    model = build(["u" => Inport(), "c" => PID(2, 3, 0.5; filter = 20), "y" => Outport()],
        ["u.out" => "c.in", "c.out" => "y.in"])
    system = linearise(model)
    for s in (0.3im, 4im, 50im)
        @test only(system.C * ((s * I - system.A) \ system.B) + system.D) ≈
              2 + 3 / s + 0.5 * 20s / (s + 20) rtol = 1e-6
    end

    for period in (0, 0.1)
        loop = build(
            ["r" => Constant(3), "e" => Sum("+-"), "c" => PID(2, 1, 0.1; period),
                "p" => TransferFunction([2], [1, 1])],
            ["r.out" => "e.in1", "p.out" => "e.in2", "e.out" => "c.in", "c.out" => "p.in"])
        point = findop(loop, operspec(loop))
        @test point.converged && point["p.out"] ≈ 3 && point["c.out"] ≈ 1.5
        result = simulate(loop; stop = 3, from = point)
        @test all(≈(3), result["p.out"])
    end
end

@testset "vectors" begin
    for period in (0, 0.1)
        model = build(
            ["e" => Constant([1.0, -2.0]),
                "c" => PID(1, 2, 0.1; size = (2,), upper = 3, period),
                "one" => Constant(-2), "c1" => PID(1, 2, 0.1; upper = 3, period)],
            ["e.out" => "c.in", "one.out" => "c1.in"])
        result = simulate(model; stop = 2)
        @test result["c.out"][end, :] ≈ [3, result["c1.out"][end]]
        @test check_block(PID(1, 2, 0.1; size = (2, 2), upper = 3, period))
    end
end

@testset "mistakes" begin
    @test_throws "gains must be finite" PID(Inf)
    @test_throws "filter must be positive" PID(1; filter = 0)
    @test_throws "unless the block is sampled" PID(1, 0, 1; filter = Inf)
    @test_throws "lower limit" PID(1; lower = 2, upper = 1)
    @test_throws "unknown anti-windup" PID(1; anti_windup = "magic")
    @test_throws "`tracking` must be" PID(1; tracking = -1)
    @test_throws "period" PID(1; period = -1)
end

end

module SampledTests

using SimulationLink, Test
using SimulationLink: common_ticks, sample_ticks, step_times, compile, set_due!,
                      update_states!, evaluate_outputs!

function build(blocks, connections)
    model = Model("test")
    foreach(block -> add!(model, block...), blocks)
    foreach(connection -> connect!(model, connection), connections)
    return model
end

# Values just after each sample, given the sample times.
at(result, name, times) = [result[name][findlast(==(t), result.time)] for t in times]
# The number of samples so far, at a recorded time, before and after a jump.
function samples_before_and_after(result, times)
    seen(k) = result.time[k] in times && k < length(result.time) &&
              result.time[k + 1] == result.time[k]
    return [count(<=(result.time[k]), times) - seen(k) for k in eachindex(result.time)]
end

@testset "blocks" begin
    for block in (ZeroOrderHold(0.1), ZeroOrderHold(0.1; size = (2, 3)),
        UnitDelay(0.1), UnitDelay(1; x0 = [
        1, 2]))
        @test check_block(block)
    end
    @test_throws "sample period must be positive" ZeroOrderHold(0)
    @test_throws "sample period must be positive" UnitDelay(-1)
end

@testset "a hold gives an exact staircase" begin
    result = simulate(build(["t" => Clock(), "h" => ZeroOrderHold(0.1)], ["t.out" => "h.in"]); stop = 1)
    times = [k / 10 for k in 0:10]
    @test issubset(times, result.time)                  # exactly, with no rounding
    n = samples_before_and_after(result, times)
    @test result["h.out"] == times[max.(n, 1)]
    @test (first(result.time), last(result.time)) == (0.0, 1.0)
end

@testset "delays" begin
    # Two delays make two samples, whichever is added first: all states change together.
    blocks = [
        "t" => Clock(), "a" => UnitDelay(0.1; x0 = -1), "b" => UnitDelay(0.1; x0 = -2)]
    for order in ([1, 2, 3], [3, 2, 1])
        result = simulate(build(blocks[order], ["t.out" => "a.in", "a.out" => "b.in"]); stop = 0.5)
        times = [k / 10 for k in 0:5]
        @test at(result, "a.out", times) == [-1, 0, 0.1, 0.2, 0.3, 0.4]
        @test at(result, "b.out", times) == [-2, -1, 0, 0.1, 0.2, 0.3]
    end

    # A counter: a loop that is allowed because the delay breaks it.
    counter = build(["one" => Constant(1), "sum" => Sum("++"), "z" => UnitDelay(0.01)],
        ["one.out" => "sum.in1", "z.out" => "sum.in2", "sum.out" => "z.in"])
    result = simulate(counter; stop = 2)
    @test at(result, "z.out", [0, 0.01, 0.5, 2]) == [0, 1, 50, 200]
    @test simulate(counter; stop = 2)["z.out"] == result["z.out"]     # the model is not changed

    model = build(["c" => Constant([1 2; 3 4]), "z" => UnitDelay(1; x0 = zeros(2, 2))], ["c.out" => "z.in"])
    @test simulate(model; stop = 1)["z.out"][end, :, :] == [1 2; 3 4]
end

@testset "a sampled controller on a continuous system" begin
    # x' = -x + u with u = 3 (1 - x) held for T seconds has an exact solution:
    # x[k+1] = e^-T x[k] + (1 - e^-T) u[k].
    for T in (0.1, 0.25, 1 / 3)
        model = build(
            ["target" => Constant(1), "error" => Sum("+-"), "hold" => ZeroOrderHold(T),
                "k" => Gain(3), "plant" => StateSpace(-1, 1, 1)],
            ["target.out" => "error.in1",
                "plant.out" => "error.in2", "error.out" => "hold.in",
                "hold.out" => "k.in", "k.out" => "plant.in"])
        result = simulate(model; stop = 3, reltol = 1e-10, abstol = 1e-12)
        x, exact = 0.0, Float64[]
        for _ in 0:round(Int, 3 / T)
            push!(exact, x)
            x = exp(-T) * x + (1 - exp(-T)) * 3 * (1 - x)
        end
        times = [Float64(k * rationalize(T)) for k in 0:round(Int, 3 / T)]
        @test at(result, "plant.out", times) ≈ exact atol = 1e-9
        # Between samples too: x moves towards the held input.
        n = samples_before_and_after(result, times)
        @test result["plant.out"] ≈ [(k = max(n[i], 1); u = 3 * (1 - exact[k]);
                   u + (exact[k] - u) * exp(-(result.time[i] - times[k])))
               for i in eachindex(n)] atol = 1e-9
    end
end

@testset "different rates stay aligned over a long run" begin
    model = build(
        ["t" => Clock(), "fast" => ZeroOrderHold(0.01), "slow" => ZeroOrderHold(1 / 30),
            "again" => ZeroOrderHold(0.05)],
        ["t.out" => "fast.in", "t.out" => "slow.in", "fast.out" => "again.in"])
    result = simulate(model; stop = 200, maxstep = 1)
    # At every shared sample, all hold exactly the same time.
    shared = [k / 10 for k in 0:2000]
    @test at(result, "fast.out", shared) == at(result, "slow.out", shared) ==
          at(result, "again.out", shared) == shared
    @test length(unique(result["fast.out"])) == 20_001 &&
          length(unique(result["slow.out"])) == 6_001
end

@testset "samples and switches at the same time" begin
    # The sample sees the value after the step. 0.1 + 0.2 is one rounding later than 0.3.
    held(time) = simulate(
        build(["s" => Step(; time), "h" => ZeroOrderHold(0.1), "x" => Integrator()],
            ["s.out" => "h.in", "h.out" => "x.in"]);
        stop = 1)
    @test held(0.3)["x.out"][end] ≈ 0.7 atol = 1e-12
    @test held(0.1 + 0.2)["x.out"][end] ≈ 0.6 atol = 1e-12
    @test held(prevfloat(0.3))["x.out"][end] ≈ 0.7 atol = 1e-12
    @test held(0.31)["x.out"][end] ≈ 0.6 atol = 1e-12

    # The same, for a stop time next to a sample.
    result = simulate(build(["t" => Clock(), "h" => ZeroOrderHold(0.1)], ["t.out" => "h.in"]); stop = 0.1 +
                                                                                                      0.2)
    @test result.time[end] == 0.1 + 0.2 && result["h.out"][end] ≈ 0.3
end

@testset "sampling starts with the run" begin
    model = build(["t" => Clock(), "h" => ZeroOrderHold(0.5)], ["t.out" => "h.in"])
    result = simulate(model; start = 2.2, stop = 4)
    @test unique(result["h.out"]) ≈ [2.2, 2.7, 3.2, 3.7]
    # A run shorter than one period still gets its first sample.
    @test all(==(0), simulate(model; stop = 0.1)["h.out"])
end

@testset "ticks" begin
    @test common_ticks([1 // 100, 1 // 30]) == (1 // 300, [3, 10])
    @test sample_ticks(1 // 10, [2, 3], 0.0, 0.7) ==
          ([0, 2, 3, 4, 6], [0, 0.2, 0.3, 0.4, 0.6])
    @test sample_ticks(1 // 1, Int[], 0.0, 1.0) == (Int[], Float64[])
    @test_throws "no practical common period" common_ticks([
        1 // 3_037_000_507, 1 // 3_037_000_493 // 1009])
    @test_throws "the limit is" simulate(
        build(["t" => Clock(), "h" => ZeroOrderHold(1e-9)], ["t.out" => "h.in"]); stop = 10)
end

@testset "running samples does not allocate" begin
    compiled = compile(build(
        ["c" => Constant([1, 2]), "h" => ZeroOrderHold(0.1; size = (2,)),
            "z" => UnitDelay(0.2; x0 = [0, 0])],
        ["c.out" => "h.in", "h.out" => "z.in"]))
    run(compiled) = (set_due!(compiled, 0); evaluate_outputs!(compiled, compiled.x, 0.0);
        update_states!(compiled); set_due!(compiled, nothing))
    bytes(compiled) = @allocated run(compiled)
    bytes(compiled)
    @test bytes(compiled) == 0
end

@testset "the end of a run differs from a sample only by rounding" begin
    stop = 0.1 + 0.2                                        # not exactly 0.3
    model = build(["t" => Clock(), "h" => ZeroOrderHold(0.1)], ["t.out" => "h.in"])
    for options in ((;), (; step = 0.01), (; step = 0.1))
        result = simulate(model; stop, options...)
        @test result["h.out"][end] == result.time[end] == stop
        # The sample is not made a second time.
        later = simulate(model; from = result, stop = 0.35, options...)
        @test all(==(stop), later["h.out"])
    end
    @test simulate(model; stop = 0.3 - eps(0.3), step = 0.01)["h.out"][end] ≈ 0.3
end

@testset "a late part of a long run" begin
    ticks, times = sample_ticks(1 // 1000, [1], 0.0, 20000.1, 20000.0)
    @test ticks == 20_000_001:20_000_100 && times[end] == 20000.1
    # Only the samples and steps of this part count towards the limit.
    @test length(step_times(0.001, 1 // 1000, [1], 0.0, 20000.1, 20000.0)) == 101
    @test_throws "the limit is" sample_ticks(1 // 1000, [1], 0.0, 20000.0)
    @test_throws "the limit is" step_times(0.001, 1 // 1000, [1], 0.0, 20000.0)
end

end

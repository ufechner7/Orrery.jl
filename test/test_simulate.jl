module SimulateTests

using SimulationLink, Test
using SimulationLink: compile, evaluate_derivatives!

function build(blocks, connections)
    model = Model("test")
    foreach(block -> add!(model, block...), blocks)
    foreach(connection -> connect!(model, connection), connections)
    return model
end

function ramp(step)
    build(["step" => step, "x" => Integrator(), "scope" => Scope()],
        ["step.out" => "x.in", "x.out" => "scope.in"])
end

function decay(; rate = -1, x0 = 1)
    build(["x" => Integrator(x0), "k" => Gain(rate)],
        ["x.out" => "k.in", "k.out" => "x.in"])
end

# Two inputs added together.
struct Add <: AbstractBlock end
SimulationLink.inports(::Add) = (Port(:a), Port(:b))
SimulationLink.outports(::Add) = (Port(:out),)
SimulationLink.outputs!(y, ::Add, x, z, u, t) = (y[1][] = u[1][] + u[2][]; nothing)

struct Square <: AbstractBlock end
SimulationLink.inports(::Square) = (Port(:in),)
SimulationLink.outports(::Square) = (Port(:out),)
SimulationLink.outputs!(y, ::Square, x, z, u, t) = (y[1][] = u[1][]^2; nothing)

struct Clock <: AbstractBlock end
SimulationLink.outports(::Clock) = (Port(:out),)
SimulationLink.outputs!(y, ::Clock, x, z, u, t) = (y[1][] = t; nothing)

@testset "Step and Scope" begin
    @test check_block(Step())
    @test check_block(Step(before = [0, 0], after = [1, 2]))
    @test check_block(Scope(size = (3,)))
    @test_throws "different sizes" Step(before = 0, after = [1, 2])
    @test_throws "finite" Step(time = Inf)
end

@testset "a step into an integrator gives a ramp" begin
    for time in (1.0, 1 / 3, 0.7123)
        result = simulate(ramp(Step(; time, after = 2)); stop = 5)
        @test result["scope.in"] ≈ 2 .* max.(result.time .- time, 0) atol = 1e-12
        @test result["scope.in"] == result["x.out"]
        @test (first(result.time), last(result.time)) == (0.0, 5.0)
        @test issorted(result.time)

        # The jump is recorded exactly on time, from both sides.
        at = findall(==(time), result.time)
        @test length(at) == 2
        @test result["step.out"][at] == [0, 2]
        @test maximum(diff(result.time)) <= 0.1 + 1e-12
    end
end

@testset "steps at the edges of the run" begin
    @test simulate(ramp(Step(time = 0)); stop = 2)["x.out"][end] ≈ 2
    @test simulate(ramp(Step(time = -1)); stop = 2)["x.out"][end] ≈ 2
    @test simulate(ramp(Step(time = 9)); stop = 2)["x.out"][end] == 0
    result = simulate(ramp(Step(time = 2)); stop = 2)
    @test result["x.out"][end] == 0
    @test result["step.out"][(end - 1):end] == [0, 1]
    @test simulate(ramp(Step(time = 3)); start = 2, stop = 5)["x.out"][end] ≈ 2
end

@testset "several steps" begin
    model = build(
        ["s1" => Step(time = 1), "s2" => Step(time = 2.5, after = -3),
            "sum" => Add(), "x" => Integrator()],
        ["s1.out" => "sum.a", "s2.out" => "sum.b", "sum.out" => "x.in"])
    result = simulate(model; stop = 4)
    exact = @. max(result.time - 1, 0) - 3 * max(result.time - 2.5, 0)
    @test result["x.out"] ≈ exact atol = 1e-12
end

@testset "exponential decay" begin
    result = simulate(decay(); stop = 5)
    @test result["x.out"] ≈ exp.(-result.time) atol = 1e-6
    tight = simulate(decay(); stop = 5, reltol = 1e-11, abstol = 1e-13)
    @test tight["x.out"] ≈ exp.(-tight.time) atol = 1e-10
end

@testset "first-order lag driven by a step" begin
    # x' = u - x, with u stepping at an awkward time: checks the solver restart.
    model = build(
        ["u" => Step(time = 1 / 3), "sum" => Add(), "x" => Integrator(), "k" => Gain(-1)],
        ["u.out" => "sum.a", "k.out" => "sum.b", "sum.out" => "x.in", "x.out" => "k.in"])
    result = simulate(model; stop = 4, reltol = 1e-10, abstol = 1e-12)
    exact = [t < 1 / 3 ? 0.0 : 1 - exp(-(t - 1 / 3)) for t in result.time]
    @test result["x.out"] ≈ exact atol = 1e-9
end

@testset "oscillator, whatever order blocks are added in" begin
    blocks = ["v" => Integrator(0), "x" => Integrator(1), "k" => Gain(-4)]
    connections = ["v.out" => "x.in", "x.out" => "k.in", "k.out" => "v.in"]
    for order in ([1, 2, 3], [3, 2, 1], [2, 3, 1])
        result = simulate(build(blocks[order], connections); stop = 10)
        @test result["x.out"] ≈ cos.(2 .* result.time) atol = 1e-4
    end
end

@testset "vector and matrix signals" begin
    x0 = [1.0 2.0; 3.0 4.0]
    model = build(["x" => Integrator(x0), "k" => Gain(-1; size = (2, 2))],
        ["x.out" => "k.in", "k.out" => "x.in"])
    result = simulate(model; stop = 1)
    @test size(result["x.out"]) == (length(result.time), 2, 2)
    @test result["x.out"][1, :, :] == x0
    @test result["x.out"][end, :, :] ≈ x0 .* exp(-1) atol = 1e-5

    model = build(
        ["s" => Step(before = [0, 0], after = [1, 2]), "x" => Integrator([0, 0])],
        ["s.out" => "x.in"])
    @test simulate(model; stop = 3)["x.out"][end, :] ≈ [2, 4]
end

@testset "a model without states" begin
    result = simulate(build(["t" => Clock(), "g" => Gain(3)], ["t.out" => "g.in"]); stop = 2)
    @test result["g.out"] ≈ 3 .* result.time
    @test length(result.time) > 50
end

@testset "a run leaves the model unchanged" begin
    model = decay()
    @test simulate(model; stop = 2)["x.out"] == simulate(model; stop = 2)["x.out"]
end

@testset "results" begin
    result = simulate(decay(); stop = 1)
    @test keys(result) == ["k.in", "k.out", "x.in", "x.out"]
    @test_throws "no signal named `y.out`; the result has `k.in`" result["y.out"]
    @test occursin("from 0.0 to 1.0 s", sprint(show, result))
end

@testset "errors" begin
    @test_throws "`stop` must be later" simulate(decay(); stop = 0)
    @test_throws "`stop` must be later" simulate(decay(); stop = Inf)
    @test_throws "`maxstep` must be positive" simulate(decay(); stop = 1, maxstep = 0)
    @test_throws "unconnected inputs" simulate(build(["x" => Integrator()], []); stop = 1)

    # x' = x^2 from 1 reaches infinity at t = 1.
    blowup = build(["x" => Integrator(1), "sq" => Square()],
        ["x.out" => "sq.in", "sq.out" => "x.in"])
    # The solver warns about it first.
    @test_logs (:warn, r"dt was forced below") @test_throws "simulation failed at t = " simulate(
        blowup; stop = 2)
end

@testset "evaluating a model does not allocate" begin
    bytes(dx, compiled, x) = @allocated evaluate_derivatives!(dx, compiled, x, 0.5)
    matrixModel = build(
        ["x" => Integrator(ones(3, 3)), "k" => Gain(ones(3, 3); size = (3, 3))],
        ["x.out" => "k.in", "k.out" => "x.in"])
    for model in (ramp(Step()), matrixModel)
        compiled = compile(model)
        dx, x = zero(compiled.x), copy(compiled.x)
        bytes(dx, compiled, x)
        @test bytes(dx, compiled, x) == 0
    end
end

end

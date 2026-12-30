module MoreBlockTests

# Sine, Sum, Product, Saturation, Mux and Demux.
using Embody, Test
using Embody: inports, outports, outputs!

# All outputs of a stateless block, for number type T.
function outputs(block, inputs...; t = 0.0, T = Float64)
    @test check_block(block)
    y = map(port -> zeros(T, port.size), outports(block))
    outputs!(y, block, T[], T[], inputs, t)
    return y
end

function build(blocks, connections)
    model = Model("test")
    foreach(block -> add!(model, block...), blocks)
    foreach(c -> connect!(model, c), connections)
    return model
end

portnames(ports) = map(port -> port.name, ports)
const M = [1.0 2.0; 3.0 4.0]

@testset "Sine" begin
    block = Sine(amplitude = 2, frequency = 3, phase = 0.5, bias = 1)
    for t in (0.0, 0.4, 7.0)
        @test outputs(block; t)[1][] ≈ 2sin(3t + 0.5) + 1
    end

    model = build(["s" => Sine(frequency = 2), "x" => Integrator()], ["s.out" => "x.in"])
    result = simulate(model; stop = 10)
    @test result["x.out"] ≈ (1 .- cos.(2 .* result.time)) ./ 2 atol = 1e-5
end

@testset "Sum" begin
    a, block, c = fill(5.0), fill(3.0), fill(1.5)
    @test outputs(Sum(), a, block)[1][] == 8
    @test outputs(Sum("+-"), a, block)[1][] == 2
    @test outputs(Sum("-+-"), a, block, c)[1][] == -3.5
    @test outputs(Sum("+-"; size = (2, 2)), 3M, M)[1] == 2M
    @test portnames(inports(Sum("++-"))) == (:in1, :in2, :in3)
    for bad in ("", "+*", "+ -")
        @test_throws "Sum needs one `+` or `-` per input" Sum(bad)
    end
end

@testset "Product" begin
    a, block, c = fill(6.0), fill(3.0), fill(4.0)
    @test outputs(Product(), a, block)[1][] == 18
    @test outputs(Product("*/"), a, block)[1][] == 2
    @test outputs(Product("/*"), block, a)[1][] ≈ 2
    @test outputs(Product("***"), a, block, c)[1][] == 72
    # Element by element, not a matrix product.
    @test outputs(Product(size = (2, 2)), M, M)[1] == M .* M
    @test outputs(Product("*/"), a, fill(0.0))[1][] == Inf
    @test_throws "Product needs one `*` or `/` per input" Product("+")
end

@testset "Saturation" begin
    block = Saturation(-1, 2)
    @test [outputs(block, fill(v))[1][] for v in (-5.0, -1.0, 0.5, 2.0, 9.0)] ==
          [-1, -1, 0.5, 2, 2]
    @test isnan(outputs(block, fill(NaN))[1][])  # a fault upstream must stay visible
    @test outputs(Saturation(0, Inf; size = (3,)), [-1.0, 0.0, 1e9])[1] == [0, 0, 1e9]
    @test_throws "lower limit" Saturation(2, 1)
    @test_throws "lower limit" Saturation(NaN, 1)
end

@testset "Mux and Demux" begin
    @test outputs(Mux(3), fill(1.0), fill(2.0), fill(3.0))[1] == [1, 2, 3]
    @test outputs(Mux((2,), (), (1,)), [1.0, 2.0], fill(3.0), [4.0])[1] == [1, 2, 3, 4]
    @test map(collect, outputs(Demux(2), [1.0, 2.0])) == (fill(1.0), fill(2.0))
    @test outputs(Demux((2,), ()), [1.0, 2.0, 3.0]) == ([1, 2], fill(3.0))
    @test outputs(Demux(1), [7.0])[1][] == 7
    @test portnames(inports(Mux(2))) == (:in1, :in2)
    @test portnames(outports(Demux(2))) == (:out1, :out2)
    for B in (Mux, Demux)
        @test_throws "at least one part" B(0)
        @test_throws "scalar or a vector" B((2, 2))
    end
end

@testset "other number types pass through" begin
    third = big(1) / 3
    block = fill(third)
    @test outputs(Sum("+-"), block, fill(big(0.0)); T = BigFloat)[1][] == third
    @test outputs(Product(), block, fill(big(1.0)); T = BigFloat)[1][] == third
    @test outputs(Saturation(0, 1), block; T = BigFloat)[1][] == third
    @test outputs(Mux(1), block; T = BigFloat)[1] == [third]
    @test outputs(Demux(1), [third]; T = BigFloat)[1][] == third
end

@testset "feedback loop with a control error" begin
    # x' = 5 (r - x), following a step.
    model = build(
        ["r" => Step(time = 1), "error" => Sum("+-"), "k" => Gain(5), "x" => Integrator()],
        ["r.out" => "error.in1", "x.out" => "error.in2",
            "error.out" => "k.in", "k.out" => "x.in"])
    result = simulate(model; stop = 4)
    @test result["x.out"] ≈ [t < 1 ? 0.0 : 1 - exp(-5(t - 1)) for t in result.time] atol = 1e-5
end

@testset "a nonlinear model" begin
    # x' = -x^2 from 1, so x = 1 / (1 + t).
    model = build(["x" => Integrator(1), "sq" => Product(), "neg" => Gain(-1)],
        ["x.out" => "sq.in1", "x.out" => "sq.in2",
            "sq.out" => "neg.in", "neg.out" => "x.in"])
    result = simulate(model; stop = 5)
    @test result["x.out"] ≈ 1 ./ (1 .+ result.time) atol = 1e-5
end

@testset "a saturated signal in a simulation" begin
    # A ramp limited at 1, integrated: t^2/2 up to t = 1, then t - 1/2.
    model = build(
        ["one" => Constant(1), "ramp" => Integrator(), "sat" => Saturation(-1, 1),
            "x" => Integrator()],
        ["one.out" => "ramp.in", "ramp.out" => "sat.in", "sat.out" => "x.in"])
    result = simulate(model; stop = 3)
    @test result["sat.out"] ≈ min.(result.time, 1)
    @test result["x.out"] ≈ [t < 1 ? t^2 / 2 : t - 1 / 2 for t in result.time] atol = 1e-4
end

@testset "Mux and Demux in a simulation" begin
    model = build(
        ["a" => Constant(1), "b" => Constant(-2), "mux" => Mux(2),
            "x" => Integrator([0, 0]), "demux" => Demux(2)],
        ["a.out" => "mux.in1", "b.out" => "mux.in2",
            "mux.out" => "x.in", "x.out" => "demux.in"])
    result = simulate(model; stop = 3)
    @test result["demux.out1"] ≈ result.time
    @test result["demux.out2"] ≈ -2 .* result.time
end

@testset "evaluation does not allocate" begin
    warm(y, block, u, x) = (
        outputs!(y, block, x, x, u, 0.0); @allocated outputs!(y, block, x, x, u, 0.0))
    for block in (Sine(), Sum("+-+"; size = (3,)), Product("*/"; size = (3,)),
        Saturation(-1, 1; size = (3,)), Mux((3,), (), (2,)), Demux((3,), (), (2,)))
        y, u = map(port -> zeros(port.size), outports(block)),
        map(port -> ones(port.size), inports(block))
        warm(y, block, u, Float64[])
        @test warm(y, block, u, Float64[]) == 0
    end
end

end

module ModelTests

using Embody, Test

# A block with whatever ports a test needs.
struct Ports <: AbstractBlock
    ins::Tuple
    outs::Tuple
end
Embody.inports(block::Ports) = block.ins
Embody.outports(block::Ports) = block.outs

source(; options...) = Ports((), (Port(:out; options...),))
sink(; options...) = Ports((Port(:in; options...),), ())

function example()
    model = Model("example")
    add!(model, "source", Constant(3))
    add!(model, "gain", Gain(2))
    add!(model, "speed", Integrator())
    return model
end

function pair(from, to)
    model = Model("pair")
    add!(model, "a", from)
    add!(model, "b", to)
    return model
end

@testset "a complete model" begin
    model = example()
    @test connect!(model, "source.out" => "gain.in") === model
    connect!(model, "gain.out" => "speed.in")
    @test check_model(model)
    @test model.names == ["source", "gain", "speed"]
    @test model.sources == Dict((2, 1) => (1, 1), (3, 1) => (2, 1))
    @test sprint(show, model) == "Model(\"example\") with 3 block(s) and 2 connection(s)"
    @test check_model(Model("empty"))
end

@testset "fan-out and feedback" begin
    model = example()
    connect!(model, "source.out" => "gain.in")
    connect!(model, "source.out" => "speed.in")
    @test check_model(model)

    model = Model("feedback")
    add!(model, "x", Integrator(1))
    connect!(model, "x.out" => "x.in")
    @test check_model(model)
end

@testset "ports are told apart" begin
    model = pair(Ports((), (Port(:p), Port(:q))), Ports((Port(:r), Port(:s)), ()))
    connect!(model, "a.q" => "b.r")
    connect!(model, "a.p" => "b.s")
    @test model.sources == Dict((2, 1) => (1, 2), (2, 2) => (1, 1))
end

@testset "block names" begin
    model = example()
    add!(model, "θ_dot", Gain(1))
    @test_throws "already has a block named `gain`" add!(model, "gain", Gain(1))
    for bad in ("", "a.b", "a/b", "a b", "1a")
        @test_throws "invalid block name" add!(model, bad, Gain(1))
    end
    @test length(model.blocks) == 4
end

@testset "malformed blocks are rejected" begin
    model = Model("bad")
    @test_throws "unique" add!(model, "b", Ports((Port(:in), Port(:in)), ()))
    @test isempty(model.blocks) && isempty(model.names) && isempty(model.numbers)
end

@testset "bad connections" begin
    model = example()
    connect!(model, "source.out" => "gain.in")
    before = copy(model.sources)
    @test_throws "no block named `gian`; it has `source`, `gain`, `speed`" connect!(
        model, "gian.out" => "speed.in")
    @test_throws "no input named `input`; it has `in`" connect!(model, "gain.out" => "speed.input")
    @test_throws "no output named `x`; it has `out`" connect!(model, "gain.x" => "speed.in")
    @test_throws "it has no inputs" connect!(model, "gain.out" => "source.in")
    @test_throws "`speed.in` is an input, but an output is needed" connect!(model, "speed.in" => "gain.out")
    @test_throws "`speed.out` is an output, but an input is needed" connect!(model, "gain.out" => "speed.out")
    @test_throws "already driven by `source.out`" connect!(model, "speed.out" => "gain.in")
    for bad in ("gain", "gain.", ".out", "a.b.c", "")
        @test_throws "write it as \"block.port\"" connect!(model, bad => "speed.in")
    end
    @test model.sources == before
end

@testset "sizes, units and frames" begin
    @test_throws "scalar and 3-element vector" connect!(
        pair(source(), sink(size = (3,))), "a.out" => "b.in")
    @test_throws "2×3 matrix and 3×2 matrix" connect!(
        pair(source(size = (2, 3)), sink(size = (3, 2))), "a.out" => "b.in")
    @test_throws "units differ, `deg` and `rad`" connect!(
        pair(source(unit = "deg"), sink(unit = "rad")), "a.out" => "b.in")
    @test_throws "frames differ, `body` and `wind`" connect!(
        pair(source(frame = "body"), sink(frame = "wind")), "a.out" => "b.in")

    for (from, to) in (
        (source(unit = "rad", frame = "body"), sink(unit = "rad", frame = "body")),
        (source(unit = "rad", frame = "body"), sink()),
        (source(), sink(unit = "rad", frame = "body")))
        @test check_model(connect!(pair(from, to), "a.out" => "b.in"))
    end
end

@testset "unconnected inputs are all reported" begin
    model = example()
    @test_throws "unconnected inputs: `gain.in`, `speed.in`" check_model(model)
    connect!(model, "source.out" => "gain.in")
    @test_throws "unconnected inputs: `speed.in`" check_model(model)
end

end

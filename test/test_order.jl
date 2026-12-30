module OrderTests

using Embody, Test

# One output and several inputs, each with a chosen feedthrough.
struct Node <: AbstractBlock
    ft::Tuple
end
Embody.inports(block::Node) = ntuple(i -> Port(Symbol(:in, i)), length(block.ft))
Embody.outports(::Node) = (Port(:out),)
Embody.feedthrough(block::Node) = block.ft

function build(blocks, connections)
    model = Model("test")
    foreach(block -> add!(model, block...), blocks)
    foreach(connection -> connect!(model, connection), connections)
    return model
end

@testset "blocks follow what they depend on" begin
    model = build(["b" => Gain(1), "a" => Gain(1), "source" => Constant(1)],
        ["source.out" => "a.in", "a.out" => "b.in"])
    @test execution_order(model) == ["source", "a", "b"]
    @test execution_order(Model("empty")) == String[]
end

@testset "ties keep the order added" begin
    @test execution_order(build([count => Constant(1) for count in ("c", "a", "b")], [])) ==
          ["c", "a", "b"]

    # `late` becomes ready before `z`, but was added after it.
    model = build(
        ["z" => Constant(1), "late" => Gain(1), "s" => Constant(1), "y" => Constant(1)],
        ["s.out" => "late.in"])
    @test execution_order(model) == ["z", "s", "late", "y"]
end

@testset "a block without feedthrough breaks a loop" begin
    model = build(["gain" => Gain(-1), "x" => Integrator(1)],
        ["x.out" => "gain.in", "gain.out" => "x.in"])
    @test execution_order(model) == ["x", "gain"]
    @test check_model(model)
end

@testset "feedthrough is per input" begin
    connections = ["n.out" => "g.in", "g.out" => "n.in2", "s.out" => "n.in1"]
    blocks(ft) = ["g" => Gain(1), "n" => Node(ft), "s" => Constant(1)]
    @test execution_order(build(blocks((true, false)), connections)) == ["s", "n", "g"]
    @test_throws "algebraic loop" execution_order(build(blocks((false, true)), connections))
end

@testset "one block feeding two inputs of another" begin
    model = build(["n" => Node((true, true)), "s" => Constant(1)],
        ["s.out" => "n.in1", "s.out" => "n.in2"])
    @test execution_order(model) == ["s", "n"]
end

@testset "algebraic loops name the blocks in the loop" begin
    model = build(["g" => Gain(1)], ["g.out" => "g.in"])
    @test_throws "algebraic loop: `g` → `g`." execution_order(model)

    # `before` feeds the loop and `after` hangs off it; neither is part of it.
    model = build(
        ["after" => Gain(1), "before" => Constant(1), "a" => Node((true, true)),
            "b" => Gain(1), "c" => Gain(1)],
        ["before.out" => "a.in1", "c.out" => "a.in2", "a.out" => "b.in",
            "b.out" => "c.in", "b.out" => "after.in"])
    @test_throws "algebraic loop: `a` → `b` → `c` → `a`." execution_order(model)
    @test_throws "algebraic loop" check_model(model)
end

@testset "random models" begin
    for _ in 1:100
        count = 20
        rank = sortperm(rand(count))  # connections only go from lower to higher rank
        connections = Pair{String, String}[]
        edges = Tuple{Int, Int}[]
        for i in 1:count, port in 1:3

            j = rand(1:count)
            rank[j] < rank[i] || continue
            push!(connections, "b$j.out" => "b$i.in$port")
            push!(edges, (j, i))
        end
        model = build(["b$i" => Node((true, true, true)) for i in 1:count], connections)
        order = execution_order(model)
        @test sort(order) == sort(model.names)
        position = Dict(name => k for (k, name) in enumerate(order))
        @test all(position["b$j"] < position["b$i"] for (j, i) in edges)
    end
end

@testset "a long chain added backwards" begin
    count = 5000
    model = build(["b$i" => Node((true,)) for i in count:-1:1],
        ["b$i.out" => "b$(i + 1).in1" for i in 1:(count - 1)])
    @test execution_order(model) == ["b$i" for i in 1:count]
end

end

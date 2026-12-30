module TagTests

using Embody, Test

function connect_all!(model, connections...)
    (foreach(connection -> connect!(model, connection), connections); model)
end

# A feedback loop, closed by a wire or by tags.
function loop(tags)
    model = Model("loop")
    add!(model, "ref", Constant(1))
    add!(model, "err", Sum("+-"))
    add!(model, "k", Gain(3))
    add!(model, "x", Integrator())
    connect_all!(model, "ref.out" => "err.in1", "err.out" => "k.in", "k.out" => "x.in")
    tags || return connect!(model, "x.out" => "err.in2")
    add!(model, "send", Goto("speed"))
    add!(model, "receive", From("speed"))
    add!(model, "scope", Scope())
    return connect_all!(model, "x.out" => "send.in", "receive.out" => "err.in2", "receive.out" => "scope.in")
end

@testset "a tag is the same as a wire" begin
    @test check_block(Goto("a")) && check_block(From("a"; size = (3,)))
    a, b = simulate(loop(false); stop = 2), simulate(loop(true); stop = 2)
    @test a.time == b.time && a["x.out"] == b["x.out"]
    @test b["receive.out"] == b["send.in"] == b["scope.in"] == a["x.out"]
    @test "receive" ∉ execution_order(loop(true)) && "send" ∉ execution_order(loop(true))
    p, q = linearise(loop(false), "ref.out", "x.out"),
    linearise(loop(true), "ref.out", "receive.out")
    @test p.A == q.A && p.B == q.B && p.C == q.C
    named = name_signal!(loop(true), "receive.out", "motor speed")
    @test simulate(named; stop = 1)["motor speed"] == simulate(named; stop = 1)["x.out"]
end

@testset "vectors, several receivers and chains" begin
    model = Model("chain")
    add!(model, "c", Constant([1, 2, 3]))
    add!(model, "g1", Goto("a"; size = (3,)))
    add!(model, "f1", From("a"; size = (3,)))
    add!(model, "g2", Goto("b"; size = (3,)))
    add!(model, "f2", From("b"; size = (3,)))
    add!(model, "f3", From("a"; size = (3,)))
    add!(model, "s", Sum("++"; size = (3,)))
    connect_all!(model, "c.out" => "g1.in", "f1.out" => "g2.in",
        "f2.out" => "s.in1", "f3.out" => "s.in2")
    @test simulate(model; stop = 1)["s.out"][end, :] == [2, 4, 6]
end

# A sender inside a subsystem, and a receiver outside and in another one.
function across(scope; options...)
    a = Model("a")
    add!(a, "t", Clock())
    add!(a, "send", Goto("time"; scope))
    connect!(a, "t.out" => "send.in")
    b = Model("b")
    add!(b, "receive", From("time"))
    add!(b, "out", Outport())
    connect!(b, "receive.out" => "out.in")
    model = Model("across")
    add!(model, "a", a; options...)
    add!(model, "b", b)
    add!(model, "x", Scope())
    add!(model, "f", From("time"))
    add!(model, "y", Scope())
    return connect_all!(model, "b.out" => "x.in", "f.out" => "y.in")
end

@testset "scope" begin
    result = simulate(across("global"); stop = 1)
    @test result["x.in"] == result["y.in"] == result["a/t.out"] &&
          result["y.in"] ≈ result.time
    @test_throws "`b/receive`: no Goto block has the tag `time` in this diagram; to use `a/send` from here, set its scope to global" check_model(across("local"))

    # The nearest one is used.
    inner = Model("inner")
    add!(inner, "c", Constant(5))
    add!(inner, "g", Goto("v"))
    add!(inner, "f", From("v"))
    add!(inner, "o", Outport())
    connect_all!(inner, "c.out" => "g.in", "f.out" => "o.in")
    model = Model("near")
    add!(model, "c", Constant(1))
    add!(model, "g", Goto("v"; scope = "global"))
    add!(model, "s", inner)
    add!(model, "f", From("v"))
    add!(model, "sum", Sum("++"))
    connect_all!(model, "c.out" => "g.in", "s.o" => "sum.in1", "f.out" => "sum.in2")
    @test simulate(model; stop = 1)["sum.out"][end] == 6
end

@testset "from a subsystem that is not always on" begin
    for outputs in ("held", "reset")
        model = across("global"; runs = "enabled", outputs)
        add!(model, "on", Step(; time = 1, before = 1, after = 0))
        connect!(model, "on.out" => "a.enable")
        result = simulate(model; stop = 2, step = 0.1)
        @test result["y.in"][6] ≈ 0.5
        @test result["y.in"][end] ≈ (outputs == "held" ? 1 : 0) atol = 0.11
        @test result["y.in"] == result["x.in"]
    end
end

@testset "mistakes" begin
    @test_throws "cannot be blank" Goto(" ")
    @test_throws "single line" From("a\nb")
    @test_throws "`scope` must be one of" Goto("a"; scope = "all")
    model = Model("m")
    add!(model, "f", From("a"))
    add!(model, "s", Scope())
    connect!(model, "f.out" => "s.in")
    @test_throws "block `f`: no Goto block has the tag `a`" check_model(model)
    add!(model, "g", Goto("a"; size = (3,)))
    @test_throws "unconnected inputs: `g.in`" check_model(model)
    add!(model, "c", Constant([1, 2, 3]))
    connect!(model, "c.out" => "g.in")
    @test_throws "but the signal of `g` is" check_model(model)
    add!(model, "g2", Goto("a"; size = (3,)))
    connect!(model, "c.out" => "g2.in")
    @test_throws "`g2`: the tag `a` is also used by `g`" check_model(model)

    circle = Model("circle")
    add!(circle, "g", Goto("a"))
    add!(circle, "f", From("a"))
    connect!(circle, "f.out" => "g.in")
    @test_throws "a wire through Goto and From blocks leads back to itself" check_model(circle)
    direct = Model("direct")
    add!(direct, "k", Gain(2))
    add!(direct, "g", Goto("a"))
    add!(direct, "f", From("a"))
    connect_all!(direct, "k.out" => "g.in", "f.out" => "k.in")
    @test_throws "algebraic loop" check_model(direct)
end

@testset "model files" begin
    mktempdir() do folder
        path = joinpath(folder, "across.toml")
        save_model(path, across("global"))
        @test simulate(load_model(path); stop = 1)["y.in"][end] ≈ 1

        # Tags do not cross into another file.
        part = Model("part")
        add!(part, "f", From("v"))
        add!(part, "o", Outport())
        connect!(part, "f.out" => "o.in")
        add!(part, "c", Constant(7))
        add!(part, "g", Goto("v"; scope = "global"))
        connect!(part, "c.out" => "g.in")
        save_model(joinpath(folder, "part.toml"), part)
        model = Model("whole")
        add!(model, "p", ModelReference(joinpath(folder, "part.toml")))
        add!(model, "s", Scope())
        connect!(model, "p.o" => "s.in")
        add!(model, "c", Constant(1))
        add!(model, "g", Goto("v"; scope = "global"))
        connect!(model, "c.out" => "g.in")
        @test simulate(model; stop = 1)["s.in"][end] == 7
        add!(model, "p2", ModelReference(joinpath(folder, "part.toml")))
        add!(model, "s2", Scope())
        connect!(model, "p2.o" => "s2.in")
        @test simulate(model; stop = 1)["s2.in"][end] == 7
    end
end

@testset "in the editor" begin
    block(name, type; settings...) = Dict{String, Any}(
        "name" => name, "type" => type, (string(k) => v for (k, v) in settings)...)
    wire(from, to) = Dict{String, Any}("from" => from, "to" => to)
    doc = Dict{String, Any}("name" => "m",
        "blocks" => Any[block("c", "Constant"), block("g", "Goto"; tag = "v"),
            block("f", "From"; tag = "w"), block("s", "Scope")],
        "connections" => Any[wire("c.out", "g.in"), wire("f.out", "s.in")])
    found = only(Embody.check_document(doc).problems)
    @test found.level == "error" && found.blocks == ["f"] &&
          occursin("no Goto block has the tag `w`", found.message)
    doc["blocks"][3]["tag"] = "v"
    @test isempty(Embody.check_document(doc).problems)
    @test only(only(Embody.describe_scopes(loop(true))).signals).label == "speed"
end

end

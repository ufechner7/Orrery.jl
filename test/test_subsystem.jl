module SubsystemTests

using Embody, Test

function connect_all!(model, connections...)
    foreach(connection -> connect!(model, connection), connections)
    return model
end

# A PI controller, itself with a subsystem inside.
function controller()
    integral = Model("integral")
    add!(integral, "e", Inport())
    add!(integral, "x", Integrator())
    add!(integral, "k", Gain(2))
    add!(integral, "u", Outport())
    connect_all!(integral, "e.out" => "x.in", "x.out" => "k.in", "k.out" => "u.in")
    model = Model("pi")
    add!(model, "error", Inport())
    add!(model, "p", Gain(3))
    add!(model, "i", integral)
    add!(model, "sum", Sum("++"))
    add!(model, "command", Outport())
    return connect_all!(model, "error.out" => "p.in", "error.out" => "i.e",
        "p.out" => "sum.in1", "i.u" => "sum.in2", "sum.out" => "command.in")
end

function loop(addController!, input, output)
    model = Model("loop")
    add!(model, "ref", Constant(1))
    add!(model, "err", Sum("+-"))
    addController!(model)
    add!(model, "plant", TransferFunction([1], [1, 1]))
    add!(model, "scope", Scope())
    return connect_all!(model, "ref.out" => "err.in1", "plant.out" => "err.in2",
        "err.out" => input, output => "plant.in", "plant.out" => "scope.in")
end

nested() = loop(model -> add!(model, "c", controller()), "c.error", "c.command")

@testset "a subsystem changes no result" begin
    flat = loop("p.in", "sum.out") do model
        add!(model, "p", Gain(3))
        add!(model, "x", Integrator())
        add!(model, "k", Gain(2))
        add!(model, "sum", Sum("++"))
        connect_all!(model, "x.out" => "k.in", "p.out" => "sum.in1", "k.out" => "sum.in2")
    end
    connect!(flat, "err.out" => "x.in")
    a, b = simulate(flat; stop = 5), simulate(nested(); stop = 5)
    @test a.time == b.time && a["plant.out"] == b["plant.out"]
    @test b["c/i/x.out"] == a["x.out"]
    # Ports can be read as well, although they do not exist in the engine.
    @test b["c.command"] == b["c/sum.out"] == b["c/command.in"] == a["sum.out"]
    @test b["c.error"] == b["c/i.e"] == b["c/i/e.out"] == b["err.out"]
    @test "c/i/x" in execution_order(nested())
end

@testset "a subsystem is not a loop" begin
    # Only one path through the subsystem is direct, and the feedback uses the other.
    inner = Model("inner")
    add!(inner, "a", Inport())
    add!(inner, "b", Inport())
    add!(inner, "x", Integrator(1))
    add!(inner, "g", Gain(2))
    add!(inner, "y", Outport())
    add!(inner, "z", Outport())
    connect_all!(
        inner, "a.out" => "x.in", "x.out" => "y.in", "b.out" => "g.in", "g.out" => "z.in")
    model = Model("m")
    add!(model, "s", inner)
    add!(model, "n", Gain(-0.5))
    connect_all!(model, "s.y" => "s.b", "s.z" => "n.in", "n.out" => "s.a")
    @test simulate(model; stop = 1, reltol = 1e-9)["s.y"][end] ≈ exp(-1) atol = 1e-7
end

@testset "ports in the top diagram" begin
    for withSubsystem in (false, true)
        model = Model("m")
        add!(model, "u", Inport(size = (2,)))
        add!(model, "y", Outport(size = (2,)))
        add!(model, "g", Gain(2; size = (2,)))
        connect_all!(model, "u.out" => "g.in", "g.out" => "y.in")
        if withSubsystem
            inner = Model("inner")
            add!(inner, "a", Inport())
            add!(inner, "b", Outport())
            connect!(inner, "a.out" => "b.in")
            add!(model, "c", Constant(1))
            add!(model, "s", inner)
            add!(model, "top", Outport())
            connect_all!(model, "c.out" => "s.a", "s.b" => "top.in")
        end
        result = simulate(model; stop = 1)
        @test all(==(0), result["y.in"]) && (!withSubsystem || all(==(1), result["top.in"]))
    end
end

@testset "mistakes" begin
    inner = Model("inner")
    add!(inner, "u", Inport())
    add!(inner, "g", Gain(1))
    model = Model("m")
    add!(model, "c", Constant(1))
    add!(model, "s", inner)
    connect!(model, "c.out" => "s.u")
    @test_throws "s/g.in" simulate(model; stop = 1)
    connect!(inner, "u.out" => "g.in")      # `add!` copied the model
    @test_throws "s/g.in" simulate(model; stop = 1)

    # A wire that goes only through ports, and back.
    through = Model("through")
    add!(through, "u", Inport())
    add!(through, "y", Outport())
    connect!(through, "u.out" => "y.in")
    model = Model("m")
    add!(model, "s", through)
    add!(model, "g", Gain(1))
    connect_all!(model, "s.y" => "s.u", "s.y" => "g.in")
    @test_throws "algebraic loop" simulate(model; stop = 1)
    model = Model("m")
    add!(model, "s", through)
    add!(model, "g", Gain(1))
    connect_all!(model, "g.out" => "s.u", "s.y" => "g.in")
    @test_throws "algebraic loop" simulate(model; stop = 1)
    # A constant straight through.
    model = Model("m")
    add!(model, "c", Constant(4))
    add!(model, "s", through)
    add!(model, "o", Scope())
    connect_all!(model, "c.out" => "s.u", "s.y" => "o.in")
    @test simulate(model; stop = 1)["o.in"][end] == 4
end

end

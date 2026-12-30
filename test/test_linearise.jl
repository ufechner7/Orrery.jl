module LineariseTests

using Embody, Test
using LinearAlgebra: eigvals, exp, I
using Embody: is_stable

function build(blocks, connections)
    model = Model("test")
    foreach(b -> add!(model, b...), blocks)
    foreach(connection -> connect!(model, connection), connections)
    return model
end
near(a, b) = size(a) == size(b) && isapprox(a, b; atol = 1e-9)

@testset "a linear block is returned unchanged" begin
    A, B, C, D = [0 1; -2 -3.5], [1 0.5; 0 1], [1 0; 0 1; 1 1], [0 0; 0 0; 0 2]
    model = build(
        [
            "u" => Inport(size = (2,)), "s" => StateSpace(A, B, C, D), "y" =>
                Outport(size = (3,))],
        ["u.out" => "s.in", "s.out" => "y.in"])
    system = linearise(model)
    @test near(system.A, A) && near(system.B, B) && near(system.C, C) && near(system.D, D)
    @test system.states == ["s[1]", "s[2]"] && system.inputs == ["u.out[1]", "u.out[2]"] &&
          system.outputs[3] == "y.in[3]"
    @test system.period == 0 && isempty(system.notes) && is_stable(system)
    @test sort(real(system.poles)) ≈ sort(real(eigvals(A)))
    # It can go back into a diagram.
    @test StateSpace(system).A ≈ A
end

@testset "a pendulum about two angles" begin
    model = build(
        ["u" => Inport(), "sum" => Sum("+-"), "rate" => Integrator(),
            "angle" => Integrator(), "sin" => Trigonometry("sin"), "y" => Outport()],
        ["u.out" => "sum.in1", "sin.out" => "sum.in2", "sum.out" => "rate.in",
            "rate.out" => "angle.in", "angle.out" => "sin.in", "angle.out" => "y.in"])
    for angle in (0.0, 0.7, 3.0)
        system = linearise(model; at = trim(model; free = ["u.out"], targets = ["angle.out" =>
            angle]))
        @test system.states == ["rate", "angle"]
        @test near(system.A, [0 -cos(angle); 1 0]) && near(system.B, [1; 0;;]) &&
              near(system.C, [0 1]) &&
              near(system.D, [0;;])
        @test !is_stable(system)
    end
end

@testset "closed and open loop" begin
    # An integrator with gain 5 around it.
    model = build(
        ["r" => Constant(1), "e" => Sum("+-"), "k" => Gain(5), "x" => Integrator()],
        ["r.out" => "e.in1", "x.out" => "e.in2", "e.out" => "k.in", "k.out" => "x.in"])
    closed = linearise(model, "r.out", "x.out")
    @test near(closed.A, [-5;;]) && near(closed.B, [5;;])
    # A change added to the wire goes round the loop.
    @test near(linearise(model, "k.out", "x.out").A, [-5;;])
    plant = linearise(model, "k.out", "x.out"; open_loop = true)
    @test near(plant.A, [0;;]) && near(plant.B, [1;;]) && !is_stable(plant)
    @test linearise(model, "x.in", "x.out"; open_loop = true).A == plant.A      # an input port names its wire
    around = linearise(model, "e.out", "x.out"; open_loop = true)
    @test near(around.A, [0;;]) && near(around.B, [5;;])
end

@testset "a sampled controller on a continuous plant" begin
    # x' = -x + u, with u = 3 (r - x) held for T.
    T = 0.1
    model = build(
        ["r" => Constant(1), "e" => Sum("+-"), "h" => ZeroOrderHold(T),
            "k" => Gain(3), "x" => StateSpace(-1, 1, 1)],
        ["r.out" => "e.in1", "x.out" => "e.in2",
            "e.out" => "h.in", "h.out" => "k.in", "k.out" => "x.in"])
    system = linearise(model, "r.out", "x.out")
    a, b = exp(-T), 1 - exp(-T)
    @test system.period == T && system.states == ["x"]
    @test near(system.A, [a - 3b;;]) && near(system.B, [3b;;]) && near(system.C, [1;;]) &&
          near(system.D, [0;;])
    # An input that acts between samples is taken as constant over the period.
    d = linearise(model, "k.out", "x.out")
    @test near(d.A, [a - 3b;;]) && near(d.B, [b;;])

    # Purely sampled: the discrete matrices come back.
    model = build(
        ["u" => Inport(),
            "f" => DiscreteStateSpace([0.5 0.1; 0 0.9], [1, 2], [1 0], 0.3, 0.2),
            "z" => UnitDelay(0.2), "y" => Outport()],
        ["u.out" => "f.in", "f.out" => "z.in", "z.out" => "y.in"])
    system = linearise(model)
    @test near(system.A, [0.5 0.1 0; 0 0.9 0; 1 0 0]) && near(system.B, [1; 2; 0.3;;]) &&
          near(system.C, [0 0 1])
    @test StateSpace(system) isa DiscreteStateSpace

    model = build(
        ["u" => Inport(), "a" => ZeroOrderHold(0.1),
            "b" => ZeroOrderHold(0.2), "y" => Outport()],
        ["u.out" => "a.in", "a.out" => "b.in", "b.out" => "y.in"])
    @test_throws "different periods" linearise(model)
end

@testset "predicts what the full model does" begin
    demo = load_model(joinpath(pkgdir(Embody), "examples", "digital_motor_control.toml"))
    point = trim(demo; time = 2)
    system = linearise(demo, "load.out", ["motor.speed", "controller.voltage"]; at = point)
    @test is_stable(system) && length(system.states) == 3
    # Change the load slightly at a sample, and compare every later sample.
    doc = Embody.document(demo)
    push!(only(b for b in doc["blocks"] if b["name"] == "load"),
        "before" => 0.2, "after" => 0.21, "time" => 2.0)
    changed, problems = Embody.build_model(doc)
    @test isempty(problems)
    result = simulate(changed; from = trim(changed; time = 1.9), start = 1.9,
        stop = 2.5, reltol = 1e-10, abstol = 1e-11)
    x = zeros(3)
    for k in 0:40
        i = findlast(t -> abs(t - (2 + k / 100)) < 1e-9, result.time)
        y = system.C * x + system.D * [0.01]
        @test result["motor.speed"][i] - 100 ≈ y[1] atol = 1e-6
        @test result["controller.voltage"][i] - 12.1 ≈ y[2] atol = 1e-6
        x = system.A * x + system.B * [0.01]
    end
end

@testset "switches, limits and delays" begin
    through(b; at = nothing, value = 0.0) = linearise(
        build(["u" => Constant(value), "b" => b, "y" => Outport()],
            ["u.out" => "b.in", "b.out" => "y.in"]),
        "u.out",
        "y.in";
        at)
    @test through(Saturation(-1, 1)).D ≈ [1;;] &&
          through(Saturation(-1, 1); value = 2).D == [0;;]
    @test through(Abs(); value = -2).D ≈ [-1;;]
    @test isempty(through(Abs(); value = -2).notes)
    @test occursin("switches", only(through(Saturation(-1, 1); value = 1).notes))
    @test through(Lookup1D([0, 1, 2], [0, 1, 5]); value = 1.5).D ≈ [4;;]
    @test through(MathFunction("exp"); value = 1.3).D ≈ [exp(1.3);;]
    # Close to a switch, but not at it.
    @test isempty(through(Abs(); value = 1e-4).notes) &&
          through(Abs(); value = 1e-4).D ≈ [1;;]
    @test through(RateLimiter(-1, 1)).D ≈ [1;;]

    system = through(TimeDelay(0.2))
    G(w) = only(system.C * ((im * w * I - system.A) \ system.B) + system.D)
    for w in (0.1, 1, 3)
        @test G(w) ≈ exp(-0.2im * w) atol = 0.01
    end
    @test occursin("delays", only(system.notes))
end

@testset "unconnected states are left out, and said so" begin
    model = build(
        ["u" => Inport(), "x" => StateSpace(-1, 1, 1), "y" => Outport(),
            "c" => Constant(1), "other" => Integrator()],
        ["u.out" => "x.in", "x.out" => "y.in", "c.out" => "other.in"])
    system = linearise(model)
    @test system.states == ["x"] && occursin("other", only(system.notes))
    @test occursin(r"  Poles .*\n.*\n  -1 "s, sprint(show, MIME("text/plain"), system))
    @test_throws "there is no input or no output" linearise(build(["c" => Constant(1)], []))
    @test_throws "no signal named" linearise(model, "u.oops", "x.out")
    @test_throws "at least one" linearise(model, String[], "x.out")
end

end

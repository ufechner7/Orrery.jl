module SILTests

using SimulationLink, Test
using SimulationLink: CCode, Periodic, c_code, compare_samples, find_c_compiler, read_coverage,
                      reaches_output, replace_controller, signal_slot, test_code
using Random: Xoshiro

connect_all!(model, connections...) = (foreach(c -> connect!(model, c), connections); model)
message(action) =
    try
        action()
        ""
    catch err
        sprint(showerror, err)
    end
function motor()
    load_model(joinpath(pkgdir(SimulationLink), "examples", "digital_motor_control.toml"))
end

# A controller with blocks between its input `e` and output `u`.
function controller(blocks, connections...)
    model = Model("controller")
    add!(model, "e", Inport())
    foreach(block -> add!(model, block...), blocks)
    add!(model, "u", Outport())
    return connect_all!(model, connections...)
end

# It controls a lag, and must follow a sine.
function loop(inner; plant = TransferFunction([2], [0.3, 1]), sub = "c")
    model = Model("loop")
    add!(model, "target", Sine(; frequency = 3))
    add!(model, "error", Sum("+-"))
    add!(model, sub, inner)
    add!(model, "plant", plant)
    return connect_all!(model, "target.out" => "error.in1", "plant.out" => "error.in2",
        "error.out" => "$sub.e", "$sub.u" => "plant.in")
end

@testset "without a compiler" begin
    model = loop(controller(["g" => Gain(2)], "e.out" => "g.in", "g.out" => "u.in"))
    @test occursin("no sample time", message(() -> sil_test(model, "c"; stop = 1)))
    @test occursin("give a `stop` time", message(() -> sil_test(model, "c")))
    @test occursin("`save` cannot be used", message(() -> sil_test(model, "c"; stop = 1, save = ["plant.out"])))
    @test occursin("`from` cannot be used", message(() -> sil_test(model, "c"; stop = 1, from = nothing)))
    @test occursin("`tolerance` must be", message(() -> sil_test(model, "c"; stop = 1, tolerance = -1)))
    @test occursin("so `period` cannot be 0.02",
        message(() -> sil_test(motor(), "controller"; stop = 1, period = 0.02)))
    @test occursin("is not a subsystem", message(() -> sil_test(model, "plant"; stop = 1)))

    # Only paths without a delay count.
    delayed = controller(["z" => UnitDelay(0.1)], "e.out" => "z.in", "z.out" => "u.in")
    @test reaches_output(delayed) == [false] &&
          reaches_output(model.blocks[3].model) == [true]

    report = split("""
            -:    0:Source:a.c
            -:    1:#include <math.h>
            5:    2:    if (a) {
    branch  0 taken 5 (fallthrough)
    branch  1 taken 0
        #####:    3:        b = 1.0;
           3*:    4:    c = d ? 1.0 : 2.0;
    branch  0 taken 2
    branch  1 taken 1
    call    0 returned 5""", "\n")
    c = read_coverage(report)
    @test (c.lines, c.lines_run, c.branches, c.branches_taken) == (3, 2, 4, 3)
    @test c.missed ==
          [(line = 2, text = "if (a) {", reason = "a decision never went both ways"),
        (line = 3, text = "b = 1.0;", reason = "never ran")]
end

@testset "comparing infinite values and NaN" begin
    model = Model("samples")
    add!(model, "c", Clock())
    add!(model, "z", ZeroOrderHold(1))
    connect!(model, "c.out" => "z.in")
    function run_with(samples)
        result = simulate(model; stop = 2, step = 1)
        for (k, t) in enumerate(result.time)
            result.values[signal_slot(result, "z.out").range, k] .= samples[floor(Int, t) + 1]
        end
        return result
    end
    compare(a, b) = compare_samples(run_with(a), run_with(b), "z.out", Periodic(1), 1e-6)
    agree(a, b) = (found = compare(a, b); found.largest <= found.allowed)
    @test agree([Inf, 1, 2], [Inf, 1, 2]) && agree([NaN, -Inf, 2], [NaN, -Inf, 2])
    @test agree([1, 2, 3], [1, 2, 3 + 1e-7]) && !agree([1, 2, 3], [1, 2, 3.1])
    @test agree([0.0, 0, 0], [-0.0, 0, 1e-13]) && agree([NaN, NaN, NaN], [NaN, NaN, NaN])
    # An infinite value does not hide other differences.
    @test !agree([Inf, 1, 2], [0, 500, 7]) && !agree([Inf, 1, 2], [Inf, 1, 2.1])
    @test compare([Inf, 1, 2], [Inf, 1, 2.1]).allowed ≈ 2.1e-6
    for (a, b) in ((Inf, 5), (NaN, 5), (Inf, -Inf), (NaN, Inf)), (x, y) in ((a, b), (b, a))
        found = compare([1, x, 2], [1, y, 2])
        @test found.largest == Inf && found.at == 1 && found.allowed < 1
    end
end

compiler = try
    find_c_compiler()
catch err
    err isa ArgumentError || rethrow()
    nothing
end
if compiler === nothing
    @info "There is no C compiler, so the SIL tests are skipped"
else
    @testset "motor speed control: $options" for options in ((;), (; method = "stiff"), (;
        step = 0.001))
        result = sil_test(motor(), "controller"; stop = 1, options...)
        @test result.passed && result.steps == 101 && result.period == 0.01
        @test all(signal -> signal.largest < 1e-9, result.signals)
        @test [signal.name for signal in result.signals] ==
              ["controller.voltage", "controller.error"]
        @test maximum(abs, result.code["controller.voltage"]) > 5            # it did control something
        @test result.code["speed.in"][end, :] ≈ [100, 100] rtol = 0.1
        text = sprint(show, "text/plain", result)
        @test occursin("SIL test passed: the C code ran 101 steps of 0.01 s", text)
        if result.coverage !== nothing
            @test result.coverage.lines == result.coverage.lines_run > 10
            @test occursin("lower", only(result.coverage.missed).text)       # that limit is never reached
            @test occursin("lines, ", text)
        end
    end

    @testset "faults in the C code are found" begin
        model = motor()
        code = c_code(model, "controller")
        function with(change)
            source = replace(code.source, change)
            @assert source != code.source
            return CCode(
                code.name, code.header, source, code.inputs, code.outputs, code.period)
        end
        check(change; options...) = test_code(
            model, "controller", with(change); stop = 1, coverage = false, options...)
        result = check(r"0\.3\b" => "0.3001")
        @test !result.passed &&
              any(signal -> signal.largest > signal.allowed && signal.at > 0, result.signals)
        @test result.coverage === nothing
        @test occursin("SIL test FAILED", sprint(show, "text/plain", result)) &&
              occursin("DIFFERS", sprint(show, "text/plain", result))
        @test check(r"0\.3\b" => "0.3001"; tolerance = 0.01).passed
        @test !check("_step(controller_state *s, const controller_input *u, controller_output *y)\n{" => "_step(controller_state *s, const controller_input *u, controller_output *y)\n{\n    static int n; if (++n == 50) s->integral += 0.5;").passed
        # Code that does not compile, or stops.
        @test occursin("could not be compiled",
            message(() -> check("#include <math.h>" => "#include <math.h>\n#error on purpose")))
        @test occursin("on purpose",
            message(() -> check("#include <math.h>" => "#include <math.h>\n#error on purpose")))
        stopping = message(() -> check("controller_output *y)\n{" => "controller_output *y)\n{\n    static int n; extern void exit(int); if (++n == 40) exit(3);"))
        @test occursin("the C code stopped after", stopping)
    end

    @testset "a loop that only a delay in the controller breaks" begin
        delayed = controller(["z" => UnitDelay(0.05; x0 = 0.2), "g" => Gain(0.4)],
            "e.out" => "z.in", "z.out" => "g.in", "g.out" => "u.in")
        result = sil_test(loop(delayed; plant = Gain(1.5)), "c"; stop = 2)
        @test result.passed && result.steps == 41 && maximum(abs, result.code["c.u"]) > 0.1
    end

    @testset "where the controller is" begin
        pid = controller(
            ["pid" => PID(1, 2, 0.1; period = 0.02, lower = -0.5, upper = 0.5)],
            "e.out" => "pid.in", "pid.out" => "u.in")
        # In a subsystem of a subsystem, beside another that has the same name.
        outer = controller(["c" => pid, "extra" => Gain(1)], "e.out" => "c.e",
            "c.u" => "extra.in", "extra.out" => "u.in")
        model = loop(outer)
        before = keys(simulate(model; stop = 0.1))
        result = sil_test(model, "c/c"; stop = 2)
        @test result.passed && result.signals[1].name == "c/c.u"
        @test keys(simulate(model; stop = 0.1)) == before                   # the model is as it was
        @test sil_test(model, "c"; stop = 2).passed
        # In a file of its own.
        mktempdir() do folder
            save_model(joinpath(folder, "pid.toml"), pid)
            @test sil_test(loop(ModelReference(joinpath(folder, "pid.toml"))), "c"; stop = 1).passed
        end
        # The whole model, with its inputs from data. One has the name that its block would get.
        whole = Model("whole")
        add!(whole, "controller", Inport(; size = (2,)))
        add!(whole, "g", Gain([1 2; 3 4]))
        add!(whole, "z", UnitDelay(0.1; x0 = [0.0, 1.0]))
        add!(whole, "y", Outport(; size = (2,)))
        connect_all!(whole, "controller.out" => "g.in", "g.out" => "z.in", "z.out" => "y.in")
        result = sil_test(whole; stop = 1, inputs = ["controller" =>
            ([0, 1], [0 1; 2 3.0])])
        @test result.passed && result.code["y"] == result.code["controller_.y"] &&
              result.code["y"][end, :] ≈ [1.8 + 5.6, 5.4 + 11.2]
    end

    @testset "a controller without a sample time" begin
        model = loop(controller(["g" => Gain(2), "s" => Saturation(-1, 1)],
            "e.out" => "g.in", "g.out" => "s.in", "s.out" => "u.in"))
        result = sil_test(model, "c"; stop = 2, period = 0.05)
        @test result.passed && result.steps == 41
    end

    @testset "several rates and switched parts" begin
        part = controller(["i" => DiscreteIntegrator(0.02), "hold" => UnitDelay(0.02)],
            "e.out" => "i.in", "i.out" => "hold.in", "hold.out" => "u.in")
        counter = controller(["z" => UnitDelay(0), "s" => Sum("++")], "e.out" => "s.in1",
            "z.out" => "s.in2", "s.out" => "z.in", "s.out" => "u.in")
        for (states, outputs) in (("held", "reset"), ("reset", "held"))
            inner = Model("inner")
            add!(inner, "e", Inport())
            add!(inner, "slow", LowPassFilter(5, 0.05))
            add!(inner, "p", part; runs = "enabled", states, outputs)
            add!(inner, "n", counter; runs = "either")
            add!(inner, "sum", Sum("+++"))
            add!(inner, "u", Outport())
            connect_all!(inner, "e.out" => "slow.in", "slow.out" => "p.e",
                "e.out" => "p.enable", "e.out" => "n.trigger", "slow.out" => "n.e",
                "p.u" => "sum.in1", "n.u" => "sum.in2", "e.out" => "sum.in3", "sum.out" => "u.in")
            for options in ((;), (; step = 0.002))
                result = sil_test(loop(inner), "c"; stop = 6, options...)
                @test result.passed && result.period == 0.01
                result.coverage === nothing ||
                    @test result.coverage.lines_run == result.coverage.lines
            end
        end
    end

    @testset "stopping a test early" begin
        calls = Ref(0)
        @test_throws InterruptException sil_test(
            motor(), "controller"; stop = 1, step = 0.01,
            after_step = () -> (calls[] += 1) == 150 && throw(InterruptException()))
    end
end
end

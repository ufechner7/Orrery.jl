module ModelFileTests

using SimulationLink, Test
using SimulationLink: inports, LIBRARY, parse_document, format_document, build_model,
                      document

function pid_like()
    model = Model("everything \"quoted\"")
    add!(model, "ref", Step(time = 0.5, after = 2))
    add!(model, "wave", Sine(amplitude = 0.1, frequency = 7))
    add!(model, "err", Sum("+-+"))
    add!(model, "k", Gain(5))
    add!(model, "sat", Saturation(-Inf, 4))
    add!(model, "tf", TransferFunction([1], [0.5, 1]))
    add!(model, "ss", StateSpace([0 1; -4 -1], [0, 1], [1 0]; x0 = [1, 2]))
    add!(model, "ss_wide", StateSpace([0 0; 0 0], [1 0 0; 0 0 1], [0 0], [1 2 3]))
    add!(model, "ss_default", StateSpace(-1, 1, 1))
    add!(model, "hold", ZeroOrderHold(0.01))
    add!(model, "delay", UnitDelay(1 // 3; x0 = [1, 2, 3]))
    add!(model, "mux", Mux(2))
    add!(model, "mat", Gain([1 2; 3 4; 5 6]))
    add!(model, "x", Integrator([1, 2, 3]))
    add!(model, "split", Demux((2,), ()))
    add!(model, "bias", Constant(3))
    add!(model, "ratio", Product("*/"))
    add!(model, "scope", Scope(size = (3,)))
    for connection in ("ref.out" => "err.in1", "tf.out" => "err.in2", "wave.out" => "err.in3",
        "err.out" => "k.in", "k.out" => "sat.in", "sat.out" => "tf.in",
        "tf.out" => "mux.in1", "ref.out" => "mux.in2", "mux.out" => "mat.in",
        "mat.out" => "x.in", "x.out" => "split.in", "x.out" => "scope.in",
        "ref.out" => "ss.in", "x.out" => "ss_wide.in", "ref.out" => "ss_default.in",
        "wave.out" => "hold.in", "x.out" => "delay.in",
        "split.out2" => "ratio.in1", "bias.out" => "ratio.in2")
        connect!(model, connection)
    end
    return model
end

# Every other type of block, with settings that are not the defaults.
function many_blocks!(model)
    inner = Model("inner")
    add!(inner, "u", Inport(size = (3,)))
    add!(inner, "g", Gain(2; size = (3,)))
    add!(inner, "y", Outport(size = (3,)))
    connect!(inner, "u.out" => "g.in")
    connect!(inner, "g.out" => "y.in")
    signals = "a[3], b"
    blocks = ["clock" => Clock(), "inside" => inner,
        "abs" => Abs(size = (3,)), "sqrt" => Sqrt(size = (3,)),
        "atan2" => Trigonometry("atan2"), "round" => MathFunction("round"),
        "max" => MinMax("max"; inputs = 3), "dot" => DotProduct(3),
        "cross" => CrossProduct(), "formula" =>
            Formula("a > 0.5 ? b[2] : t; pi"; inputs = "a, b[3]"),
        "julia" => JuliaFunction(identity; inputs = "v[3]", outputs = "w[3]"), "rate" =>
            Derivative(0.2; size = (3,)),
        "pid" => PID(1, 2, 3; lower = -4, anti_windup = "clamping", size = (3,)), "pid2" =>
            PID(1, 2; period = 0.1, tracking = 5, filter = Inf),
        "smooth" => LowPassFilter(3), "smooth2" => LowPassFilter(3, 0.1), "late" =>
            TimeDelay(0.3; x0 = [1, 2, 3]),
        "limited" => Integrator(1; lower = -1, upper = 2, reset = "either"),
        "dint" => DiscreteIntegrator(
            0.1; x0 = [1, 2, 3], method = "trapezoidal", upper = 5, reset = "rising"),
        "dtf" => DiscreteTransferFunction([1, 0.5], [1, -0.2, 0.1], 0.05), "dss" =>
            DiscreteStateSpace([0 1; -0.1 0.2], [0, 1], [1 0], 0, 0.05; x0 = [1, 2]),
        "slow" => RateLimiter(-0.5, Inf), "zone" => DeadZone(-0.1, 0.2; size = (3,)), "switch" =>
            Switch(0.7; size = (3,)),
        "compare" => Compare("<="), "logic" => Logic("nor"; inputs = 3), "not" =>
            Logic("not"),
        "table" => Lookup1D([0, 1, 2], [1, 0, 5]; outside = "extrapolate"), "table2" =>
            Lookup2D([0, 1], [0, 1, 2], [1 2 3; 4 5 6]),
        "select" => Selector([3, 1], 3), "one" => Selector(2, 3), "make" =>
            BusCreator(signals),
        "take" => BusSelector(signals, "b"),
        "take2" => BusSelector(signals), "keep" => ToWorkspace("kept"; size = (3,)),
        "send" => Goto("a tag"; scope = "global", size = (3,)), "receive" =>
            From("a tag"; size = (3,)),
        "generator" =>
            SignalGenerator("triangle"; amplitude = 2, frequency = 3, width = 0.3),
        "noise" => Noise(2, 0.05; mean = 1, seed = 7, size = (3,)), "steps" =>
            Quantiser(0.3; size = (3,)),
        "relay" => Relay(0.6, 0.2; on_value = 5, off_value = -1), "play" =>
            Backlash(0.2; size = (3,)),
        "gravity" => Gravity("inverse_square"), "air" =>
            Atmosphere(temperature_offset = 10),
        "keys" => Keyboard("w", "s"; rate = 3, centre = false, x0 = 0.5, lower = 0),
        "stick" => Joystick(0.05; axes = 2, buttons = 3, number = 16, dead_zone = 0.1),
        "udp_out" =>
            UDPSend("127.0.0.1", 5871; format = "text", big_endian = true, size = (3,)),
        "udp_in" => UDPReceive(5872; format = "float32", x0 = [1, 2, 3], period = 0.05),
        "fg" => FlightGear(47, 8; port = 5873), "fg_in" => FlightGearControls(5874)]
    scalar, vector = "clock.out", "x.out"
    foreach(b -> add!(model, b...), blocks)
    connect!(model, "make.bus" => "take.bus")
    connect!(model, "make.bus" => "take2.bus")
    for (name, _) in blocks, problem in inports(model.blocks[model.numbers[name]])

        problem.name == :bus || connect!(model, (problem.size == () ? scalar :
                         vector) => "$name.$(problem.name)")
    end
    return model
end

@testset "a saved model gives identical results" begin
    model = many_blocks!(pid_like())
    # An ArduPilot block waits for ArduPilot.
    @test Set(typeof(b).name.wrapper for (level, _) in SimulationLink.all_levels(model)
    for b in level.blocks) == setdiff(Set(t.type for t in LIBRARY), [ArduPilot])
    path = joinpath(mktempdir(), "model.toml")
    save_model(path, model)
    copy = load_model(path)
    @test (copy.name, copy.names, copy.sources) == (model.name, model.names, model.sources)
    inner(model) = model.blocks[model.numbers["inside"]].model
    @test (inner(copy).names, inner(copy).sources) ==
          (inner(model).names, inner(model).sources)
    a, b = simulate(model; stop = 2), simulate(copy; stop = 2)
    @test a.time == b.time && isequal(a.values, b.values) && keys(a) == keys(b)

    # Saving again changes nothing, so files stay stable in Git.
    again = joinpath(dirname(path), "again.toml")
    save_model(again, copy)
    @test read(again, String) == read(path, String)
end

@testset "editor data survives" begin
    text = """
    format_version = 1
    name = "t"

    [simulation]
    stop = 4.0

    [variables]
    K = [1.0, 2.0]

    [[blocks]]
    name = "g"
    type = "Constant"
    value = { param = "K" }

    [layout.g]
    x = 10
    y = 20
    flipped = true
    """
    @test format_document(parse_document(text)) == text
end

header = "format_version = 1\n"
gain(rest) = header * "[[blocks]]\nname = \"g\"\ntype = \"Gain\"\n" * rest

function load(text; variables...)
    path = joinpath(mktempdir(), "m.toml")
    write(path, text)
    return load_model(path; variables...)
end

@testset "variables" begin
    text = gain("k = { param = \"K\" }\n[variables]\nK = 3\n")
    @test load(text).blocks[1].k == 3
    @test load(text; K = 7).blocks[1].k == 7
    @test_throws "no variable `Q`" load(text; Q = 1)
    @test_throws "there is no variable named `J`" load(gain("k = { param = \"J\" }\n"))
    @test load(gain("k = { param = \"J\" }\n"); J = 4).blocks[1].k == 4
end

@testset "workspace variables" begin
    workspace = Module(:Workspace)
    set(code) = Core.eval(workspace, Meta.parse(code))
    path = joinpath(mktempdir(), "m.toml")
    gain_of(setting; options...) = (
        write(path, gain(setting)); load_model(path, workspace; options...).blocks[1].k)

    set("K = 5")
    set("A = [1 2; 3 4]")
    set("v = 1:3")
    set("third = 1//3")
    set("words = \"hi\"")
    @test gain_of("k = { param = \"K\" }\n") == 5
    set("K = 6")
    @test gain_of("k = { param = \"K\" }\n") == 6
    @test gain_of("k = { param = \"A\" }\n") == [1 2; 3 4]
    @test gain_of("k = { param = \"third\" }\n") ≈ 1 / 3
    @test gain_of("k = { param = \"pi\" }\n") ≈ pi
    # The call wins over the file, and the file over the workspace.
    own = "k = { param = \"K\" }\n[variables]\nK = 3\n"
    @test gain_of(own) == 3
    @test gain_of(own; K = 9) == 9
    @test gain_of("k = { param = \"K\" }\n"; K = 9) == 9

    @test_throws "`words` in the Julia workspace is a String" gain_of("k = { param = \"words\" }\n")
    @test_throws "in the model or the Julia workspace" gain_of("k = { param = \"none\" }\n")
    @test_throws "there is no variable named `K`" load_model(
        (write(path, gain("k = { param = \"K\" }\n")); path), nothing)

    # A model keeps its values when the workspace array changes.
    model = (write(path, gain("k = { param = \"A\" }\n")); load_model(path, workspace))
    set("A[1, 1] = 100")
    @test model.blocks[1].k[1, 1] == 1
end

@testset "Julia functions" begin
    workspace = Module(:Workspace)
    text = header * "[[blocks]]\nname = \"f\"\ntype = \"JuliaFunction\"\nfunction = "
    path = joinpath(mktempdir(), "m.toml")
    get(name, from = workspace) = (
        write(path, text * "\"$name\"\n"); load_model(path, from))
    @test_throws "no function `mine`" get("mine")
    Core.eval(workspace, :(mine(u) = 3u))
    Core.eval(workspace, :(number = 3))
    model = Base.invokelatest(get, "mine")
    @test Base.invokelatest(model.blocks[1].f, 2) == 6
    save_model(path, model)
    @test occursin("function = \"mine\"", read(path, String))
    @test_throws "is not a function" get("number")
    # A file cannot reach functions nobody wrote for a model.
    for name in ("exit", "rm", "run", "eval", "include", "Base.exit", "Core.eval")
        @test_throws ArgumentError get(name)
    end
    Core.eval(workspace, :(using InteractiveUtils: versioninfo))
    @test_throws "Julia's own functions" get("versioninfo")
    @test_throws "no function `mine`" get("mine", nothing)
    @test_throws "without a name" save_model(path, add!(Model("m"), "f", JuliaFunction(u -> u)))
end

@testset "subsystems in files" begin
    text = header * """
    [variables]
    K = 4
    [[blocks]]
    name = "s"
    type = "Subsystem"
    [[blocks.blocks]]
    name = "g"
    type = "Gain"
    k = { param = "K" }
    [[blocks.blocks]]
    name = "u"
    type = "Inport"
    [[blocks.connections]]
    from = "u.out"
    to = "g.in"
    [blocks.layout.g]
    x = 1
    y = 2
    """
    @test load(text).blocks[1].model.blocks[1].k == 4
    @test load(text; K = 5).blocks[1].model.blocks[1].k == 5
    formatted = format_document(parse_document(text))
    @test format_document(parse_document(formatted)) == formatted &&
          parse_document(formatted) ==
          merge(parse_document(text), Dict("name" => "untitled"))
    _, problems = build_model(parse_document(replace(
        text, "type = \"Gain\"" => "type = \"Gian\"", "u.out" => "v.out")))
    @test [(problem.block, problem.connection, problem.level) for problem in problems] ==
          [("s/g", nothing, "s/")]
end

@testset "mistakes are explained" begin
    @test_throws "not a valid model file" load("a = = 1")
    @test_throws "no `format_version`" load("name = \"x\"")
    @test_throws "newer version is needed" load("format_version = 99")
    @test_throws "unknown block type `Gian`" load(header *
                                                  "[[blocks]]\nname = \"g\"\ntype = \"Gian\"\n")
    @test_throws "has no setting `gain`; it has `k`, `size`" load(gain("gain = 2\n"))
    @test_throws "setting `k`: expected a number" load(gain("k = \"run(`calc`)\"\n"))
    @test_throws "rows of equal length" load(gain("k = [[1, 2], [3]]\n"))
    @test_throws "wrong kind of value" load(header *
                                            "[[blocks]]\nname=\"s\"\ntype=\"Sine\"\nphase=[1, 2]\n")
    @test_throws "has no name" load(header * "[[blocks]]\ntype = \"Gain\"\n")
    @test_throws "must be a list" load(header * "blocks = 3\n")
    @test_throws "whole number" load(header *
                                     "[[blocks]]\nname=\"m\"\ntype=\"Mux\"\ninputs=1000000000\n")

    # Everything wrong is listed at once.
    err = try
        load(gain("k = true\n") * "[[blocks]]\nname=\"g\"\ntype=\"Scope\"\n" *
             "[[connections]]\nfrom=\"a.out\"\nto=\"b.in\"\n")
    catch err
        err
    end
    @test occursin("got true", err.msg) && occursin("no block named `a`", err.msg)
end

@testset "a connection to a broken block is not a second mistake" begin
    doc = parse_document(gain("k = true\n") * "[[blocks]]\nname=\"s\"\ntype=\"Scope\"\n" *
                         "[[connections]]\nfrom=\"g.out\"\nto=\"s.in\"\n")
    _, problems = build_model(doc)
    @test length(problems) == 1 && problems[1].block == "g"
end

@testset "variables that are not decimal numbers" begin
    path = joinpath(mktempdir(), "m.toml")
    write(path, gain("k = { param = \"k\" }\n") * "[variables]\nk = 1.0\n")
    for value in (pi, 1 // 3)
        model = load_model(path; k = value)
        @test only(block for block in model.blocks if block isa Gain).k ≈ Float64(value)
        copied = joinpath(dirname(path), "copy.toml")
        save_model(copied, model)
        @test only(block for block in load_model(copied).blocks if block isa Gain).k ≈
              Float64(value)
    end
end

struct Unwritable end
Base.write(io::IO, ::Unwritable) = (write(io, "half"); error("the disk is full"))

module Shapes
shape, half = [3, 3], [1.5, 2]
end

@testset "sizes from variables and expressions" begin
    path = joinpath(mktempdir(), "m.toml")
    function block(type, setting)
        write(path, """
            format_version = 1
            name = "t"
            [variables]
            n = 3
            [[blocks]]
            name = "b"
            type = "$type"
            $setting
            """)
        return only(load_model(path, Shapes).blocks)
    end
    for size in ("[3, 3]", "{ expr = \"[n, 3]\" }", "{ expr = \"[3, 3]\" }", "{ param = \"shape\" }")
        @test block("Abs", "size = $size").size == (3, 3)
    end
    @test block("Abs", "size = { expr = \"n\" }").size == (3,)
    @test block("Mux", "inputs = { expr = \"[n, 2]\" }").sizes ==
          block("Mux", "inputs = [3, 2]").sizes
    for wrong in ("{ expr = \"[n / 2, 3]\" }", "{ param = \"half\" }", "{ expr = \"[0, n]\" }")
        @test_throws "whole number" block("Abs", "size = $wrong")
    end
end

@testset "a failed save keeps the old file" begin
    folder = mktempdir()
    path = joinpath(folder, "m.toml")
    write(path, "old")
    # Something that cannot be written, in place of a full disk.
    @test_throws ErrorException SimulationLink.replace_file(path, Unwritable())
    @test read(path, String) == "old" && readdir(folder) == ["m.toml"]
    SimulationLink.replace_file(path, "new")
    @test read(path, String) == "new" && readdir(folder) == ["m.toml"]
    if !Sys.iswindows()
        link = joinpath(folder, "link.toml")
        symlink(path, link)
        chmod(path, 0o640)
        SimulationLink.replace_file(link, "newer")
        @test islink(link) && read(path, String) == "newer" &&
              filemode(path) & 0o777 == 0o640
    end
end

struct Unregistered <: AbstractBlock end

@testset "registering blocks" begin
    model = Model("m")
    add!(model, "u", Unregistered())
    @test_throws "see `register_block!`" document(model)
    @test_throws "already registered" register_block!(
        Gain; category = "", summary = "", build = Gain, values = b -> ())
    @test_throws "cannot be called `type`" Setting("type", :number, 1, "")
end

@testset "the block reference is current" begin
    docs = joinpath(pkgdir(SimulationLink), "docs")
    include(joinpath(docs, "make_blocks.jl"))
    # Git may have changed the line endings.
    @test replace(read(joinpath(docs, "blocks.md"), String), "\r\n" => "\n") ==
          Base.invokelatest(Base.invokelatest(getglobal, @__MODULE__, :block_reference))
end

end

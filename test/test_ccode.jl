module CCodeTests

using Embody, Test
using Embody: c_code, c_length, inports, outports
using Random: Xoshiro

const T = 0.02
function connect_all!(model, connections...)
    (foreach(code -> connect!(model, code), connections); model)
end

# ---- Running the C ----

# A function that runs a shell command in a folder with a C compiler as `cc`, or `nothing`. On Windows,
# one in the Linux subsystem will do.
function find_compiler()
    for name in ("gcc", "clang", "cc")
        path = Sys.which(name)
        path === nothing && continue
        extra = Sys.islinux() ? "-fsanitize=address,undefined -fno-sanitize-recover=all" :
                ""
        return (;
            compile = (folder, sources) -> run(Cmd(
                `$path $(split("$FLAGS $extra")) $sources -o run.exe -lm`; dir = folder)),
            execute = folder -> run(pipeline(
                Cmd(`$(joinpath(folder, "run.exe"))`; dir = folder);
                stdin = joinpath(folder, "in.txt"), stdout = joinpath(folder, "out.txt"))))
    end
    if Sys.iswindows() && Sys.which("wsl.exe") !== nothing
        shell(folder, command) = run(Cmd(`wsl.exe -e sh -c $command`; dir = folder))
        try
            shell(tempdir(), "command -v gcc > /dev/null 2>&1")
            return (;
                compile = (folder, sources) -> shell(folder,
                    "gcc $FLAGS -fsanitize=address,undefined -fno-sanitize-recover=all $(join(sources, " ")) -o run.exe -lm"),
                execute = folder -> shell(folder, "./run.exe < in.txt > out.txt"))
        catch
        end
    end
    return nothing
end
const FLAGS = "-std=c99 -O2 -Wall -Wextra -Wpedantic -Werror -ffp-contract=off"

function field(prefix, v, k)
    prefix * Embody.at(Embody.CSignal(split(v.name, "->")[2], v.size), k)
end

# A C function that reads inputs and writes outputs, `steps` times.
function driver(code, steps)
    name = code.name
    reads = ["if (scanf(\"%lf\", &$(field("u.", v, k))) != 1) return 1;"
             for (_, v) in code.inputs for k in 0:(c_length(v) - 1)]
    writes = ["printf(\"%.17g\\n\", $(field("y.", v, k)));" for (_, v) in code.outputs
              for k in 0:(c_length(v) - 1)]
    return """
    static int run_$name(void) {
        $(name)_state s; $(name)_input u; $(name)_output y;
        memset(&s, 0x55, sizeof s); memset(&u, 0, sizeof u);
        $(name)_init(&s);
        for (int step = 0; step < $steps; step++) {
            $(join(reads, "\n            "))
            $(name)_step(&s, &u, &y);
            $(join(writes, "\n            "))
        }
        return 0;
    }
    """
end

# C libraries write "not a number" in different ways, such as `nan`, `-nan` and, on Windows, `-nan(ind)`.
read_number(text) = occursin("nan", lowercase(text)) ? NaN : parse(Float64, text)

# The outputs of the C for several models, each with a matrix of inputs with a row for each step.
function run_c(compiler, codes, inputs)
    mktempdir() do folder
        for code in codes
            write(joinpath(folder, code.name * ".h"), code.header)
            write(joinpath(folder, code.name * ".c"), code.source)
        end
        write(joinpath(folder, "main.c"), "#include <stdio.h>\n#include <string.h>\n",
            ("#include \"$(code.name).h\"\n" for code in codes)...,
            (driver(code, size(u, 1)) for (code, u) in zip(codes, inputs))..., "int main(void) { return ",
            join(("run_$(code.name)()" for code in codes), " || "), "; }\n")
        open(
            io -> foreach(u -> foreach(row -> println(io, join(row, " ")), eachrow(u)), inputs),
            joinpath(folder, "in.txt"),
            "w")
        compiler.compile(folder, ["main.c"; [code.name * ".c" for code in codes]])
        compiler.execute(folder)
        numbers = read_number.(readlines(joinpath(folder, "out.txt")))
        at = 0
        return map(codes, inputs) do code, u
            columns = sum(c_length(v) for (_, v) in code.outputs)
            part = numbers[at .+ (1:(columns * size(u, 1)))]
            at += length(part)
            permutedims(reshape(part, columns, :))
        end
    end
end

# The same from the simulation, at the moments when the sampled blocks run.
function run_julia(model, u, period = rationalize(T))
    steps, h = size(u, 1), something(period, rationalize(T))
    time = [Float64((k - 1) * numerator(h)) / denominator(h) for k in 1:steps]
    result = simulate(
        model; stop = time[end], step = T, inputs = [time u], interpolate = false)
    rows = [findlast(==(t), result.time) for t in time]
    names = [name for (name, block) in zip(model.names, model.blocks) if block isa Outport]
    return reduce(hcat, [reshape(result["$name.in"], length(result.time), :)[rows, :]
                         for name in names])
end

function random_inputs(model, steps; scale = 2)
    scale .* randn(Xoshiro(1), steps, sum(prod(block.size)
    for block in model.blocks if block isa Inport))
end

# ---- Models ----

# One model with an Outport for every output of the blocks given, and inputs shared by them.
function collect_blocks(name, blocks)
    model = Model(name)
    for n in ((), (3,), (2, 3))
        for k in 1:3
            add!(model, "in$(k)_$(join(n, "x"))", Inport(size = n))
        end
    end
    for (name, block) in blocks
        add!(model, name, block)
        for (k, port) in enumerate(inports(block))
            if port.size in ((), (3,), (2, 3))
                connect!(model, "in$(mod1(k, 3))_$(join(port.size, "x")).out" => "$name.$(port.name)")
            else        # some other vector, made of scalars
                add!(model, "$(name)_join$k", Mux(only(port.size)))
                foreach(
                    i -> connect!(model, "in$(mod1(i, 3))_.out" => "$(name)_join$k.in$i"),
                    1:only(port.size))
                connect!(model, "$(name)_join$k.out" => "$name.$(port.name)")
            end
        end
        for port in outports(block)
            add!(model, "$(name)_$(port.name)_y", Outport(size = port.size))
            connect!(model, "$name.$(port.name)" => "$(name)_$(port.name)_y.in")
        end
    end
    return model
end

const V, M = (3,), (2, 3)
function static_blocks()
    ["constant" => Constant([1, -2.5, 1e-7]), "gain" => Gain(-2.5; size = V),
        "gain_matrix" => Gain([1 2 0; -4 5 6.5]), "gain_row" => Gain([1 2 3]),
        "gain_both" => Gain([1 2; 3 4; 5 6]; size = M), "sum" => Sum("-+-"; size = M), "sum1" =>
            Sum("-"),
        "product" => Product("*/*"; size = V), "inverse" => Product("/*"),
        "sat" => Saturation(-1, 0.5; size = M), "low" => Saturation(-0.3, Inf), "free" =>
            Saturation(-Inf, Inf),
        "zone" => DeadZone(-0.1, 0.9; size = V), "steps" => Quantiser(0.3; size = M),
        "mux" => Mux((3,), (), (3,)), "demux" => Demux((2,), (), (3,)),
        "select" => Selector([3, 1, 3], 3), "one" => Selector(2, 3),
        "make" => BusCreator("a[3], b"), "abs" => Abs(size = V), "sqrt" => Sqrt(),
        "dot" => DotProduct(3), "cross" => CrossProduct(),
        "min" => MinMax("min"; inputs = 3), "max" => MinMax("max"; inputs = 2, size = V),
        "max1" => MinMax("max"; inputs = 1), "switch" => Switch(0.2; size = M),
        "table" => Lookup1D([-2, 0, 0.5, 3], [1, -1, 4, 0]; size = V), "table_on" =>
            Lookup1D([-1, 0, 1], [1, 0, 5]; outside = "extrapolate"),
        "table2" => Lookup2D([-1, 0, 2], [-1, 1], [1 2; 3 5; 8 -1]), "table2_on" =>
            Lookup2D([-1, 0], [-1, 0, 1], [1 2 3; 3 5 9]; outside = "extrapolate"),
        ("compare$k" => Compare(operator; size = V)
        for (k, operator) in enumerate(["==", "!=", "<", "<=", ">", ">="]))...,
        ("logic_$operator" => Logic(operator; inputs = 3)
        for operator in ["and", "or", "not", "xor", "nand", "nor"])..., "logic1" =>
            Logic("and"; inputs = 1),
        ("trig_$action" => Trigonometry(action)
        for action in keys(Embody.TRIGONOMETRY))..., ("math_$action" =>
                                                          MathFunction(
                                                              action;
                                                              size = V)
        for action in keys(Embody.MATH_FUNCTIONS))...]
end

limits = (lower = -1.5, upper = 0.7)
function sampled_blocks()
    ["hold" => ZeroOrderHold(T; size = M),
        "delay" => UnitDelay(T; x0 = [1, 2, 3]), "delay1" => UnitDelay(T; x0 = 4),
        ("sum_$(method)_$reset$j" => DiscreteIntegrator(T; x0, method, reset, line...)
        for method in Embody.METHODS for reset in Embody.RESETS
        for (j, (x0, line)) in enumerate(((0.5, ()), ([0.1, 0.2, 0.3], limits))))...,
        "tf" => DiscreteTransferFunction([0.1, 0.2, -0.3], [2, -1.2, 0.5], T), "tf_lag" =>
            DiscreteTransferFunction([1], [1, -0.9], T),
        "tf_gain" => DiscreteTransferFunction([3], [2], T),
        "tf_long" => DiscreteTransferFunction([1, 0, 0], [1, -0.5, 0.2, 0, 0.01], T),
        "ss" => DiscreteStateSpace([0.5 0.1; -0.2 0.8], [1 0 2; 0 1 0], [1 0; 0 1; 1 1],
            [0 0 1; 0 0 0; 1 0 0], T; x0 = [1, -1]), "ss1" =>
            DiscreteStateSpace(0.9, 1, 2, 0, T),
        "low_pass" => LowPassFilter(5, T; size = V),
        "relay" => Relay(0.5, -0.4; on_value = 3, off_value = -1), "relays" =>
            Relay(1, -1; size = V),
        ("pid_$j$k" =>
             PID(gains...; period = T, filter, anti_windup = antiWindup, size, line...)
        for (j, gains) in enumerate((
            (2, 3, 0.1), (2,), (0, 5), (0, 0, 0.2), (1, 0, -0.1), (-1, 4), (0,)))
        for (k, (filter, antiWindup, size, line)) in enumerate((
            (100, "back-calculation", (), limits),
            (Inf, "clamping", V, limits), (20, "none", (), limits),
            (50, "back-calculation", V, (upper = 0.5,)), (100, "clamping", (), ()))))...]
end

# Names that C would not accept, a subsystem in a subsystem, tags, parts that nothing uses.
function awkward()
    inner = Model("inner")
    add!(inner, "int", Inport())
    add!(inner, "α", Inport())
    add!(inner, "rate", Gain(2))
    add!(inner, "wanted", PID(1, 2; period = T, lower = -1, upper = 1))
    add!(inner, "double", Outport())
    add!(inner, "unused_out", Outport())
    add!(inner, "watch", Scope())
    add!(inner, "x", Integrator())
    connect_all!(inner, "int.out" => "rate.in", "rate.out" => "wanted.in",
        "wanted.out" => "double.in", "α.out" => "unused_out.in",
        "rate.out" => "x.in", "x.out" => "watch.in")
    model = Model("while")
    add!(model, "switch", Inport())
    add!(model, "ignored", Inport(size = V))
    add!(model, "a_b", Gain(3))
    add!(model, "a", inner)
    add!(model, "send", Goto("tag"))
    add!(model, "receive", From("tag"))
    add!(model, "bus", BusCreator("p, q[2]"))
    add!(model, "pick", BusSelector("p, q[2]", "q"))
    add!(model, "join", Mux(2))
    add!(model, "k", UnitDelay(T))
    add!(model, "loop", Sum("+-"))
    add!(model, "clamp", Outport())
    add!(model, "return", Outport(size = (2,)))
    add!(model, "s", Outport())
    return connect_all!(
        model, "switch.out" => "a_b.in", "a_b.out" => "send.in", "receive.out" => "loop.in1",
        "k.out" => "loop.in2", "loop.out" => "k.in", "loop.out" => "a.int",
        "a_b.out" => "a.α", "a.double" => "clamp.in", "a.double" => "join.in1",
        "k.out" => "join.in2", "join.out" => "bus.q", "switch.out" => "bus.p",
        "bus.bus" => "pick.bus", "pick.q" => "return.in", "switch.out" => "s.in")
end

# ---- Several rates, and subsystems that are switched ----

function rates()
    ["fast" => UnitDelay(T), "delay2" => UnitDelay(2T; x0 = [1, 2, 3]),
        "hold3" => ZeroOrderHold(3T; size = M), "filter5" => LowPassFilter(4, 5T),
        "pid2" => PID(1, 2, 0.1; period = 2T, lower = -1, upper = 1), "sum3" =>
            DiscreteIntegrator(3T; method = "trapezoidal", reset = "either"),
        "tf2" => DiscreteTransferFunction([1, 0.5], [1, -0.5, 0.2], 2T), "ss5" =>
            DiscreteStateSpace([0.5 0.1; 0 0.3], [1, 1], [1 0; 0 1], [1, 0], 5T)]
end
# The step is shorter than any sample time, for the input that goes straight through.
function no_common()
    collect_blocks("no_common", [
        "a" => UnitDelay(2T), "b" => ZeroOrderHold(3T), "gain" => Gain(2)])
end

function formulas()
    ["f$k" => Formula(text; inputs = "a, w[3], b, M[2,3], unused")
     for (k, text) in enumerate([
        "a - (b - w[1]) - (a + b)", "a / (b * w[2]) / a * (b / a)", "-a^2 + (-a)^2 - -b",
        "2^b; a^3; abs(a)^0.5; a^b; (a + b)^2; a^-1", "a < b < w[3]", "a > 0 && b > 0 || !(w[1] > w[2]) ? a : -b",
        "!a + !(a > b) + (a != b)", "(a > b ? a : b) * 2 + ifelse(a, 1, 2)",
        "min(a, b, w[1]) - max(a, b) + min(a)", "mod(a, b); rem(a, b); mod(a, -2); mod(-4, 2)",
        "clamp(a, -0.5, 0.5) + sign(b) + floor(a) + ceil(b) + round(5a) / 2",
        "sin(a) * cos(b) + atan(a) - atan(a, b) + atan2(b, a) + tanh(a)", "exp(a) + log(b) ; sqrt(abs(b)) + log10(abs(a)); sqrt(a)",
        "square(a + b) * reciprocal(a - b) + square(b)",
        "hypot(a, b) + hypot(a, b, w[1]) + hypot(a)", "M[2,3] - M[1,2] * w[3]; 1", "+a + pi - 1e-3b",
        "a == b || a >= b && a <= 2 ? 1 : 0", "Inf; -3"])]
end

# A subsystem with an input, a state that counts or adds up, and two outputs, one of them only a wire.
function counting(period; inner = nothing, options...)
    model = Model("counting")
    add!(model, "u", Inport())
    add!(model, "on", Inport())
    add!(model, "z", UnitDelay(period; x0 = 0.5))
    add!(model, "s", Sum("++"))
    add!(model, "y", Outport())
    add!(model, "w", Outport())
    connect_all!(
        model, "u.out" => "s.in1", "z.out" => "s.in2", "s.out" => "z.in", "u.out" => "w.in")
    inner === nothing && return connect!(model, "s.out" => "y.in")
    add!(model, "part", inner; options...)
    add!(model, "both", Sum("+-"))
    runs = get(options, :runs, "always")
    runs == "always" ||
        connect!(model, "on.out" => "part.$(runs == "enabled" ? "enable" : "trigger")")
    return connect_all!(model, "s.out" => "part.u", "on.out" => "part.on",
        "part.y" => "both.in1", "part.w" => "both.in2", "both.out" => "y.in")
end

function switched()
    model = Model("switched")
    foreach(n -> add!(model, n, Inport()), ("u", "a", "b"))
    function include!(name, part; options...)
        add!(model, name, part; options...)
        runs = get(options, :runs, "always")
        runs == "always" ||
            connect!(model, "a.out" => "$name.$(runs == "enabled" ? "enable" : "trigger")")
        connect_all!(model, "u.out" => "$name.u", "b.out" => "$name.on")
        for y in ("y", "w")
            add!(model, "$(name)_$y", Outport())
            connect!(model, "$name.$y" => "$(name)_$y.in")
        end
    end
    ways = [(; runs = "enabled", states, outputs) for states in ("held", "reset")
            for outputs in ("held", "reset")]
    for (k, way) in enumerate(ways), n in (1, 2)

        include!("on$k$n", counting(n * T); way...)
    end
    for runs in ("rising", "falling", "either")
        include!("trigger_$runs", counting(0); runs)
    end
    for (j, outer) in enumerate([ways; (; runs = "always"); (; runs = "either")]),
        (k, inner) in enumerate([ways; (; runs = "always"); (; runs = "rising")])

        timed = outer.runs == "either" ? 0 : j == 2 ? 2T : T
        include!("nested$j$k",
            counting(timed; inner = counting(inner.runs == "rising" ? 0 : timed), inner...);
            outer...)
    end
    # A tag that leaves an enabled subsystem.
    sender = counting(T)
    add!(sender, "send", Goto("total"; scope = "global"))
    connect!(sender, "s.out" => "send.in")
    include!("sender", sender; runs = "enabled", outputs = "reset")
    add!(model, "receive", From("total"))
    add!(model, "received", Outport())
    return connect!(model, "receive.out" => "received.in")
end

# Blocks chosen and connected at random, with subsystems inside each other.
function random_part(rng, depth; triggered = false)
    model = Model("random")
    add!(model, "u", Inport())
    add!(model, "v", Inport())
    period() = triggered ? 0 : T * rand(rng, 1:3)
    add!(model, "memory", UnitDelay(period(); x0 = 0.3))
    ready = ["u.out", "v.out", "memory.out"]
    for k in 1:rand(rng, 3:7)
        name = "b$k"
        choice = rand(rng, 1:(triggered ? 6 : 10))
        if depth > 0 && rand(rng) < 0.4
            runs = rand(rng, [
                "always", "enabled", "enabled", "rising", "falling", "either"])
            part = random_part(rng, depth - 1; triggered = triggered ||
                                                           !(runs in ("always", "enabled")))
            add!(model, name, part; runs, states = rand(rng, ["held", "reset"]),
                outputs = rand(rng, ["held", "reset"]))
        else
            add!(model,
                name,
                choice == 1 ? Gain(1.5) :
                choice == 2 ? Sum("+-") :
                choice == 3 ? Switch(0.1) :
                choice == 4 ? Formula("a > b ? a : 0.5 * b - 0.2"; inputs = "a, b") :
                choice == 5 ? UnitDelay(period()) :
                choice == 6 ? DiscreteTransferFunction([1, 0.2], [1, -0.4], period()) :
                choice == 7 ? LowPassFilter(3, period()) :
                choice == 8 ?
                DiscreteIntegrator(period(); lower = -2, upper = 2, reset = rand(rng, Embody.RESETS)) :
                choice == 9 ? PID(1, 2, 0.1; period = period(), lower = -1, upper = 1) :
                ZeroOrderHold(period()))
        end
        block = model.blocks[end]
        foreach(port -> connect!(model, rand(rng, ready) => "$name.$(port.name)"), inports(block))
        append!(ready, "$name.$(port.name)" for port in outports(block))
    end
    add!(model, "limit", Saturation(-3, 3))
    add!(model, "y", Outport())
    add!(model, "w", Outport())
    return connect_all!(model, ready[end] => "limit.in", "limit.out" => "memory.in",
        "limit.out" => "y.in", rand(rng, ready) => "w.in")
end

function motor()
    load_model(joinpath(pkgdir(Embody), "examples", "digital_motor_control.toml"))
end

@testset "the C gives the results of the simulation" begin
    lucky = [random_part(Xoshiro(k), 3) for k in 1:10]
    models = [collect_blocks("static", static_blocks());
              collect_blocks("sampled", sampled_blocks()); awkward();
              motor().blocks[3].model;
              collect_blocks("rates", rates()); no_common();
              collect_blocks("formulas", formulas()); switched(); lucky]
    inputs = [random_inputs(models[1], 200), random_inputs(models[2], 400; scale = 1),
        random_inputs(models[3], 100), random_inputs(models[4], 300; scale = 40)]
    append!(inputs, random_inputs(model, 300; scale = 1) for model in models[5:end])
    inputs[7][5, :] .= 0
    inputs[7][6, :] .= 1
    inputs[1][5, :] .= 0
    inputs[1][6, :] .= 1
    inputs[1][7, :] .= -1
    inputs[1][8, :] .= 2.5
    models[4] = load_model(joinpath(pkgdir(Embody), "examples", "digital_motor_control.toml"); Ts = T).blocks[3].model
    codes = [c_code(model; name)
             for (model, name) in zip(models,
        ["static"; "sampled"; "while"; "motor"; "rates"; "no_common"; "formulas";
         "switched"; ["lucky$k" for k in eachindex(lucky)]])]
    @test codes[5].period == codes[6].period == rationalize(T)
    @test Set(nameof(typeof(block)) for model in models[[1, 2, 7]]
    for block in model.blocks) ⊇ setdiff(
        Set(nameof(t.type)
        for t in Embody.LIBRARY
        if Embody.c_obstacle(t.build((setting.default
        for setting in t.settings)...)) ===
           nothing),
        [:BusSelector])
    compiler = find_compiler()
    if compiler === nothing
        @info "No C compiler was found, so the generated C is not compiled and compared"
        @test_skip false
    else
        for (model, code, u, found) in zip(models, codes, inputs, run_c(compiler, codes, inputs))
            expected = run_julia(model, u, code.period)
            @test size(found) == size(expected)
            columns = [name for (name, v) in code.outputs for _ in 1:c_length(v)]
            same(a, block) = isequal(a, block) ||
                             isapprox(a, block; rtol = 1e-12, atol = 1e-13)
            wrong = [(columns[k[2]], k[1], found[k], expected[k])
                     for k in CartesianIndices(found) if !same(found[k], expected[k])]
            isempty(wrong) ||
                @info "$(code.name): $(length(wrong)) of $(length(found)) differ" first(wrong, 8)
            @test isempty(wrong)
            startswith(code.name, "lucky") || @test any(!iszero, found)
        end
    end
end

@testset "files" begin
    mktempdir() do folder
        paths = generate_c(motor(), "controller"; folder)
        @test basename.(paths) == ["controller.h", "controller.c"]
        header, source = read.(paths, String)
        @test occursin("#define CONTROLLER_PERIOD 0.01", header) &&
              occursin("double voltage;", header)
        @test occursin("s->integral = 0.0;", source) && isascii(source)
        @test generate_c(motor(), "controller"; folder) == paths        # its own files are replaced
        write(paths[2], "// mine")
        write(paths[1], "$(Embody.C_MARK) before")
        @test_throws "not written by generate_c" generate_c(motor(), "controller"; folder)
        @test read(paths[1], String) == "$(Embody.C_MARK) before"
        @test basename.(generate_c(motor(), "controller"; folder, name = "speed control")) ==
              ["speed_control.h", "speed_control.c"]
        @test_throws "there is no folder" generate_c(motor(), "controller"; folder = joinpath(folder, "none"))
    end
    @test c_code(motor(), "controller"; name = "math").name != "math"
    model = Model("evil */ \\\n int x;")
    add!(model, "u", Inport())
    add!(model, "y", Outport())
    connect!(model, "u.out" => "y.in")
    @test !any(line -> startswith(strip(line), "int x"), split(c_code(model; name = "e").source, "\n"))
    @test occursin("any rate", c_code(model; name = "e").header)
end

@testset "what cannot be converted" begin
    message(action) =
        try
            action()
            ""
        catch err
            err isa ArgumentError ? err.msg : rethrow()
        end
    text = message(() -> c_code(motor()))
    @test occursin("no Outport", text)
    @test occursin("`target` is not a subsystem", message(() -> c_code(motor(), "target")))
    @test occursin("no subsystem named `controller/x`", message(() -> c_code(motor(), "controller/x")))
    function problem(blocks...)
        inner = Model("inner")
        add!(inner, "u", Inport())
        previous = "u.out"
        for (k, block) in enumerate(blocks)
            add!(inner, "b$k", block)
            isempty(inports(block)) ||
                connect!(inner, previous => "b$k.$(inports(block)[1].name)")
            previous = "b$k.out"
        end
        add!(inner, "y", Outport())
        connect!(inner, previous => "y.in")
        model = Model("m")
        add!(model, "c", inner)
        return message(() -> c_code(model, "c"))
    end
    @test problem(Gain(1), UnitDelay(0.1)) == ""
    @test occursin("`c/b1`", problem(Keyboard()))
    text = problem(Integrator(), TransferFunction([1], [1, 1]), PID(1, 2))
    @test occursin("`c/b1`: an Integrator is continuous; use a DiscreteIntegrator", text) &&
          occursin("`c/b2`", text) &&
          occursin("`c/b3`: it is continuous; give it a sample time", text)
    @test occursin("depends on the time", problem(Clock()))
    @test occursin("any Julia code", problem(JuliaFunction(identity; inputs = "in", outputs = "out")))
    @test problem(UnitDelay(0.1), ZeroOrderHold(0.1), UnitDelay(0.2)) == ""
    @test occursin("uses the time `t`", problem(Formula("a > 0 ? sin(2t) : 0"; inputs = "a")))
    @test occursin("a RateLimiter works continuously", problem(RateLimiter(-1, 1)))

    inner = Model("part")
    add!(inner, "u", Inport())
    add!(inner, "y", Outport())
    connect!(inner, "u.out" => "y.in")
    outer = Model("outer")
    add!(outer, "u", Inport())
    add!(outer, "p", inner; runs = "enabled")
    add!(outer, "y", Outport())
    connect_all!(outer, "u.out" => "p.u", "u.out" => "p.enable", "p.y" => "y.in")
    @test message(() -> c_code(outer)) == ""
    @test occursin("runs only some of the time", message(() -> c_code(outer, "p")))
end

end

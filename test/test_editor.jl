module EditorTests

using SimulationLink, Test
import HTTP, JSON
using SimulationLink: start_editor, points_to_plot, example_names

function call(session, action, body = Dict(); token = session.token)
    result = HTTP.post("http://127.0.0.1:$(HTTP.port(session.server))/api/$action",
        ["Content-Type" => "application/json"],
        JSON.json(merge(Dict{String, Any}("token" => token), body)); status_exception = false)
    result.status, JSON.parse(String(result.body); dicttype = Dict{String, Any})
end
function page(session, path)
    HTTP.get("http://127.0.0.1:$(HTTP.port(session.server))$path"; status_exception = false)
end

function block(name, type; settings...)
    Dict{String, Any}("name" => name, "type" => type, (string(k) => v
    for (k, v) in settings)...)
end
wire(from, to) = Dict("from" => from, "to" => to)
function doc(blocks, wires = []; options...)
    Dict("document" => Dict{String, Any}("name" => "t", "blocks" => blocks,
        "connections" => wires, (string(k) => v for (k, v) in options)...))
end

item(result, signal) = Dict("run" => result["runs"][end]["number"], "signal" => signal)
function signals(result, item, s = session; more...)
    only(call(s, "signals", merge(Dict("items" => [item]), Dict(string(k) => v
    for (k, v) in more)))[2]["series"])
end
# The values of the first line in the first scope.
function shown(result, s = session)
    signals(result, item(result, result["scopes"][1]["signals"][1]["signal"]), s)["lines"][1]["values"]
end
function ramp(; options...)
    doc(
        [
            block("c", "Constant"; value = 2), block("x", "Integrator"), block("view", "Scope")],
        [wire("c.out", "x.in"), wire("x.out", "view.in")]; options...)
end

folder = mktempdir()
session = start_editor(joinpath(folder, "model.toml"))
try
    @testset "only our own page is served" begin
        @test page(session, "/").status == 200
        @test page(session, "/main.js").status == 200
        for path in ("/../Project.toml", "/..%2FProject.toml", "/src/editor.jl", "/none")
            @test page(session, path).status == 404
        end
        @test call(session, "start"; token = "guess")[1] == 403
        @test page(session, "/api/start").status == 405
        @test call(session, "nonsense")[1] == 404
    end

    @testset "start" begin
        status, result = call(session, "start")
        @test status == 200 && result["document"] === nothing &&
              endswith(result["path"], "model.toml")
        gain = only(b for b in result["library"] if b["name"] == "Gain")
        @test gain["ports"]["inputs"] == [Dict("name" => "in", "size" => [])]
        @test gain["settings"][1]["label"] == "Gain"
        @test "motor_speed" in result["examples"]
    end

    @testset "fixed step, trim and linearise" begin
        lag = [block("u", "Inport"), block("e", "Sum"; signs = "+-"),
            block("x", "Integrator"), block("y", "Outport"), block("view", "Scope")]
        wires = [wire("u.out", "e.in1"), wire("x.out", "e.in2"), wire("e.out", "x.in"),
            wire("x.out", "y.in"), wire("x.out", "view.in")]
        # One Euler step of 0.5 s at a time, from 2 with nothing coming in, halves x.
        lag[3]["x0"] = 2
        _, result = call(session,
            "simulate",
            doc(lag, wires; simulation = Dict("stop" => 1.0, "solver" => "euler", "step" =>
                0.5)))
        @test shown(result) == [2, 1, 0.5]
        for (setting, message) in (("solver" => "rk5") => "unknown solver", ("step" =>
            0) => "positive")
            _, result = call(session,
                "simulate",
                doc(lag, wires; simulation = Dict("stop" => 1, "solver" => "rk4", setting)))
            @test occursin(message, result["problems"][1]["message"])
        end

        workspace = Module(:AnalysisWorkspace)
        Core.eval(workspace, :(height = 3))
        s = start_editor(; workspace)
        try
            analysis = Dict("free" => [Dict("signal" => "u.out")],
                "targets" =>
                    [Dict("signal" => "x.out", "value" => Dict("param" => "height"))])
            _, result = call(s, "trim", doc(lag, wires; analysis))
            @test result["free"] == [Dict("name" => "u.out", "value" => "3.0")] &&
                  result["states"][1]["value"] == "3.0" && isempty(result["not_set"])
            @test Base.invokelatest(getglobal, workspace, :op) isa OperatingPoint
            _, result = call(s, "linearise", doc(lag, wires; analysis))
            @test result["matrices"][1] == Dict("name" => "A", "rows" => [["-1.0"]]) &&
                  result["stable"]
            @test result["poles"] ==
                  [Dict("value" => "-1.0", "frequency" => "1.0", "damping" => "1.0")]
            @test Base.invokelatest(getglobal, workspace, :lin) isa LinearModel
            _, result = call(s,
                "simulate",
                doc(lag, wires; analysis, simulation = Dict("stop" => 1, "from" => "trim")))
            @test all(≈(3), shown(result, s))

            _, result = call(s, "linearise", doc(lag, wires; analysis))
            curve = only(result["plots"]["curves"])
            @test curve["output"] == result["outputs"][1] &&
                  curve["input"] == result["inputs"][1]
            @test length(curve["magnitude"]) == length(curve["phase"]) ==
                  length(result["plots"]["frequency"])
            @test length(curve["step"]) == length(result["plots"]["time"])
            _, result = call(s, "linearise",
                doc(lag, wires; analysis = merge(analysis, Dict("step_time" =>
                    3))))
            @test result["plots"]["time"][end] == 3

            analysis["free"] = []
            _, result = call(s, "trim", doc(lag, wires; analysis))
            @test occursin("no steady point", result["error"])
            _, result = call(s,
                "linearise",
                doc(lag, wires; analysis = Dict("at" => "start", "inputs" =>
                    ["nothing.out"])))
            @test occursin("no signal named", result["error"])
            _, result = call(s, "linearise", doc([block("c", "Constant")]; analysis = Dict("at" => "start")))
            @test occursin("Inport", result["error"])
            _, result = call(s, "trim", doc([block("g", "Gain")]))
            @test haskey(result, "problems") || haskey(result, "error")
        finally
            close(s)
        end

        # The choices are saved with the model.
        analysis = Dict("free" => [Dict("value" => 0.5, "signal" => "u.out")], "open_loop" =>
            true)
        _, result = call(session, "format", doc(lag, wires; analysis))
        @test occursin("free = [{ signal = \"u.out\", value = 0.5 }]", result["text"])
        _, back = call(session, "parse", Dict("text" => result["text"]))
        @test back["document"]["analysis"] == analysis
    end

    @testset "check" begin
        _, result = call(session,
            "check",
            doc([block("s", "Sum"; signs = "+-+"), block("c", "Constant"; value = [1, 2])],
                [wire("c.out", "s.in1")]))
        @test [port["name"] for port in result["blocks"]["s"]["inputs"]] ==
              ["in1", "in2", "in3"]
        @test result["blocks"]["c"]["outputs"][1]["size"] == [2]
        errors = filter(problem -> problem["level"] == "error", result["problems"])
        @test only(errors)["connection"] == 1 &&
              occursin("sizes differ", only(errors)["message"])
        # The rejected connection to in1 is reported once, not also as unconnected.
        @test count(problem -> problem["level"] == "incomplete", result["problems"]) == 2

        _, result = call(session,
            "check",
            doc([block("a", "Gain"), block("b", "Gain")], [
                wire("a.out", "b.in"), wire("b.out", "a.in")]))
        @test only(result["problems"])["blocks"] == ["a", "b"]

        _, result = call(session, "check", doc([block("s", "Saturation"; lower = "-inf", upper = "inf")]))
        @test all(problem -> problem["level"] == "incomplete", result["problems"])
    end

    @testset "simulate" begin
        _, result = call(session, "simulate", ramp(simulation = Dict("stop" => 3)))
        s = only(result["scopes"])
        @test s == Dict("name" => "view", "layout" => "overlay",
            "signals" => [Dict("signal" => "view.in", "label" => "x")])
        s = signals(result, item(result, "view.in"))
        @test s["time"][end] == 3 && !s["thinned"]
        @test s["lines"][1]["values"] ≈ 2 .* s["time"]

        _, result = call(session, "simulate", ramp(simulation = Dict("stop" => -1)))
        @test occursin("stop time", result["problems"][1]["message"])
        _, result = call(session, "simulate", doc([]))
        @test occursin("empty", result["problems"][1]["message"])
        _, result = call(session, "simulate", doc([block("x", "Integrator")]))
        @test result["problems"][1]["blocks"] == ["x"]
    end

    @testset "plots" begin
        lag = [block("u", "Step"; time = 1),
            block("p", "TransferFunction"; num = [2], den = [1, 1]),
            block(
                "view", "Scope"; inputs = 2, layout = "separate", labels = "target, speed")]
        wires = [
            wire("u.out", "p.in"), wire("u.out", "view.in1"), wire("p.out", "view.in2")]
        _, result = call(session, "simulate", doc(lag, wires; simulation = Dict("stop" =>
            5)))
        s = only(result["scopes"])
        @test s["layout"] == "separate" &&
              [x["label"] for x in s["signals"]] == ["target", "speed"]
        # The label is the block connected, unless the scope has its own.
        delete!(lag[3], "labels")
        _, result = call(session, "simulate", doc(lag, wires; simulation = Dict("stop" =>
            10)))
        @test [x["label"] for x in result["scopes"][1]["signals"]] == ["u", "p"]
        a, b = result["runs"][end - 1], result["runs"][end]
        @test (b["from"], b["to"], b["number"]) == (0, 10, a["number"] + 1)
        @test Dict("name" => "p.out", "title" => "p", "size" => []) in b["signals"]

        # One more point on each side of what is asked for.
        part = signals(result, item(result, "p.out"); from = 2, to = 3)
        @test part["time"][1] < 2 <= part["time"][2] &&
              part["time"][end - 1] <= 3 < part["time"][end]
        @test isempty(signals(result, Dict("run" => a["number"], "signal" => "p.out"); from = 7)["lines"])       # after its end
        minus = signals(result, merge(item(result, "p.out"), Dict("minus" => a["number"])))
        @test minus["time"][end] ≈ 5 && maximum(abs, minus["lines"][1]["values"]) < 1e-4

        _, m = call(session,
            "measure",
            Dict("items" => [item(result, "p.out"), item(result, "u.out")],
                "from" => 1, "to" => 10, "at" => [1 + log(2), 99]))
        port, u = [x["lines"][1] for x in m["series"]]
        @test port["at"][1] ≈ 1 atol = 1e-3
        @test port["at"][2] === nothing && u["statistics"]["mean"] ≈ 1
        @test port["step"]["rise_time"] ≈ log(9) atol = 0.01
        @test u["step"]["rise_time"] === nothing        # it does not change after its step

        _, m = call(session, "spectrum", Dict("items" => [item(result, "p.out")]))
        @test length(m["series"][1]["frequency"]) ==
              length(m["series"][1]["lines"][1]["values"]) > 100
        _, m = call(session,
            "csv",
            Dict("items" =>
                [item(result, "p.out"), Dict("run" => a["number"], "signal" => "u.out")]))
        rows = split(chomp(m["text"]), "\n")
        @test rows[1] == "time,p Run $(b["number"]),u Run $(a["number"])"
        @test startswith(rows[end], "10.0,") && endswith(rows[end], ",")

        status, m = call(session, "signals", Dict("items" =>
            [Dict("run" => 9999, "signal" => "p.out")]))
        @test status == 400 && occursin("no longer kept", m["error"])
        @test call(session, "signals", Dict("items" => ["p.out"]))[1] == 400
        @test call(session, "signals", Dict("items" => [item(result, "none")]))[1] == 400
        @test call(session, "signals", Dict("items" => [item(result, "p.out")], "from" => "1"))[1] ==
              400
        @test call(session, "measure", Dict(
            "items" => [item(result, "p.out")], "from" =>
                3, "to" =>
                2))[1] == 200
        for _ in 1:6
            _, result = call(session, "simulate", ramp())
        end
        @test length(result["runs"]) == 5
    end

    @testset "signal names" begin
        named(a, b = "") = [merge(wire("c.out", "x.in"), Dict("name" => a)),
            merge(wire("x.out", "view.in"), Dict("name" => b))]
        model(wires) = doc(
            [
                block("c", "Constant"; value = 2), block("x", "Integrator"), block("view", "Scope")],
            wires)
        _, result = call(session, "simulate", model(named("rate", "height")))
        @test only(only(result["scopes"])["signals"])["label"] == "height"
        @test Dict("name" => "x.out", "title" => "height", "size" => []) in
              result["runs"][end]["signals"]
        for (wires, message) in ((named("a", "a"), "already the name"),
            (named("a.b"), "cannot contain"), (named(3), "must be text"))
            _, result = call(session, "check", model(wires))
            problem = only(filter(problem -> problem["level"] == "error", result["problems"]))
            @test occursin(message, problem["message"]) && problem["connection"] !== nothing
        end
    end

    @testset "a long run can be stopped" begin
        # An oscillator fast enough to need millions of steps.
        slow = doc(
            [block("v", "Integrator"), block("x", "Integrator"; x0 = 1),
                block("k", "Gain"; k = -1e12)],
            [wire("v.out", "x.in"), wire("x.out", "k.in"), wire("k.out", "v.in")]; simulation = Dict("stop" =>
                100))
        run = @async call(session, "simulate", slow)
        sleep(1.5)
        @test !istaskdone(run)
        call(session, "stop")
        @test timedwait(() -> istaskdone(run), 20) == :ok
        result = fetch(run)[2]
        @test result["stopped"] && 0 < result["time"] < 100
    end

    @testset "subsystems" begin
        inner(k) = block("s",
            "Subsystem";
            blocks = [block("u", "Inport"), block("k", "Gain"; k),
                block("see", "Scope"), block("y", "Outport")],
            connections = [
                wire("u.out", "k.in"), wire("k.out", "y.in"), wire("k.out", "see.in")], layout = Dict("k" =>
                Dict("x" => 1, "y" => 2)))
        whole(k, wires = [wire("c.out", "s.u"), wire("s.y", "view.in")]) = doc(
            [block("c", "Constant"; value = 2), inner(k), block("view", "Scope")], wires)
        _, result = call(session, "check", whole(3))
        @test isempty(result["problems"]) && haskey(result["blocks"], "s/k")
        @test [port["name"] for port in result["blocks"]["s"]["inputs"]] == ["u"]
        _, result = call(session, "simulate", whole(3))
        @test Dict(s["name"] =>
                       signals(result, item(result, s["signals"][1]["signal"]))["lines"][1]["values"][end]
        for s in result["scopes"]) == Dict("s/see" => 6, "view" => 6)

        # Problems say which diagram they are in.
        _, result = call(session, "check", whole([1 2]))
        errors = filter(problem -> problem["level"] == "error", result["problems"])
        @test all(problem -> problem["at"] == "s/", errors) && errors[1]["connection"] == 1
        _, result = call(session, "check", whole("text"))
        @test only(filter(problem -> problem["level"] == "error", result["problems"]))["blocks"] ==
              ["s/k"]
        _, result = call(session, "check", whole(3, [
            wire("s.y", "s.u"), wire("s.y", "view.in")]))
        @test only(filter(problem -> problem["level"] == "error", result["problems"]))["blocks"] ==
              ["s/k"]
        _, result = call(session, "check",
            doc([block("u", "Inport"), block("y", "Outport")], [wire("u.out", "y.in")]))
        @test isempty(result["problems"])

        _, result = call(session, "format", whole(3))
        @test occursin("[[blocks.connections]]", result["text"]) &&
              occursin("[blocks.layout.k]", result["text"])
        _, again = call(session, "parse", Dict("text" => result["text"]))
        @test call(session, "format", Dict("document" => again["document"]))[2]["text"] ==
              result["text"]
    end

    @testset "functions and results in the workspace" begin
        workspace = Module(:Workspace)
        shared = start_editor(nothing; workspace)
        try
            m = doc(
                [block("c", "Constant"; value = 2),
                    block("f", "JuliaFunction"; :function => "mine"),
                    block("w", "ToWorkspace"; variable = "kept")],
                [wire("c.out", "f.u"), wire("f.y", "w.in")])
            _, result = call(shared, "check", m)
            @test occursin("no function `mine`", result["problems"][1]["message"])
            Core.eval(workspace, :(mine(u) = 10u))
            _, result = call(shared, "simulate", m)
            @test result["not_set"] == []
            kept = Base.invokelatest(getglobal, workspace, :kept)
            @test all(==(20), kept.values) && length(kept.time) == length(kept.values)
            # A redefined function is used in the next run, and its mistakes are reported.
            # Without the old method, Julia does not warn that it is overwritten.
            Base.delete_method(only(Base.invokelatest(methods, Base.invokelatest(getglobal, workspace, :mine))))
            Core.eval(workspace, :(mine(u) = error("my own mistake")))
            _, result = call(shared, "simulate", m)
            @test occursin("my own mistake", JSON.json(result))
        finally
            close(shared)
        end
    end

    @testset "save, format and parse" begin
        @test call(session, "save", ramp())[1] == 200
        path = joinpath(folder, "model.toml")
        @test load_model(path).names == ["c", "x", "view"]
        write(path, read(path, String) * "\n# edited elsewhere\n")
        @test call(session, "save", ramp())[1] == 409
        @test occursin("edited elsewhere", read(path, String))
        @test call(session, "save", merge(ramp(), Dict("overwrite" => true)))[1] == 200
        @test readdir(folder) == ["model.toml"]

        _, result = call(session, "format", doc([block("s", "Saturation"; lower = "-inf")]))
        @test occursin("lower = -inf", result["text"])
        _, result = call(session, "parse", Dict("text" => result["text"]))
        @test result["document"]["blocks"][1]["lower"] == "-inf"
        status, result = call(session, "parse", Dict("text" => "junk"))
        @test status == 400 && occursin("not a valid", result["error"])
    end

    @testset "C code" begin
        s = start_editor()
        motor = call(s, "example", Dict("name" => "digital_motor_control"))[2]["document"]
        ask(doc, subsystem) = call(s, "c_code", Dict("document" => doc, "subsystem" =>
            subsystem))
        status, answer = ask(motor, "controller")
        @test status == 200 && answer["period"] == 0.01
        @test [file["name"] for file in answer["files"]] == ["controller.h", "controller.c"]
        @test all(startswith(file["text"], SimulationLink.C_MARK)
        for file in answer["files"])
        @test occursin("no Outport", only(ask(motor, nothing)[2]["problems"])["message"])

        # What is wrong is shown on the block. An unfinished part elsewhere does not matter.
        push!(motor["blocks"], Dict("name" => "alone", "type" => "Gain"))
        @test haskey(ask(motor, "controller")[2], "files")
        controller = motor["blocks"][findfirst(b -> b["name"] == "controller", motor["blocks"])]
        k = findfirst(b -> b["type"] == "DiscreteIntegrator", controller["blocks"])
        controller["blocks"][k] = Dict("name" => "integral", "type" => "Integrator")
        problem = only(ask(motor, "controller")[2]["problems"])
        @test problem["blocks"] == ["controller/integral"] &&
              occursin("use a DiscreteIntegrator", problem["message"])
        @test ask(motor, "nothing")[1] == 400
        close(s)
    end

    @testset "SIL test" begin
        s = start_editor()
        motor = call(s, "example", Dict("name" => "digital_motor_control"))[2]["document"]
        ask(doc; more...) = call(s,
            "sil",
            merge(Dict("document" => doc, "subsystem" => "controller"),
                Dict(string(k) => v for (k, v) in more)))
        @test call(s, "sil", Dict("document" => motor))[1] == 400
        trimmed = deepcopy(motor)
        trimmed["simulation"]["from"] = "trim"
        @test occursin("cannot begin at the trim point", only(ask(trimmed)[2]["problems"])["message"])
        status, answer = ask(motor)
        if haskey(answer, "problems")       # there is no compiler here
            @test occursin("needs a C compiler", only(answer["problems"])["message"])
        else
            @test status == 200 && answer["passed"] && answer["steps"] == 201 &&
                  answer["period"] == 0.01
            @test [x["name"] for x in answer["signals"]] ==
                  ["controller.voltage", "controller.error"]
            @test [result["name"] for result in answer["runs"]] ==
                  ["Run 1: model", "Run 2: C code"]
            @test all(
                result -> "controller.voltage" in
                          [x["name"] for x in result["signals"]], answer["runs"])
            @test !isempty(answer["scopes"])
            @test call(s, "simulate", Dict("document" => motor))[2]["runs"][end]["name"] ==
                  "Run 3"
            # It can be stopped, even before the model runs.
            motor["simulation"]["stop"] = 1e4
            test = @async ask(motor)
            sleep(1)
            call(s, "stop")
            @test fetch(test)[2]["stopped"]
        end
        close(s)
    end

    @testset "examples run" begin
        for name in example_names()
            _, result = call(session, "example", Dict("name" => name))
            # The one to fly has no target, and is in real time: see test_live.jl.
            haskey(result["document"]["simulation"], "pace") && continue
            _, result = call(session, "simulate", merge(result, Dict("is_example" => true)))
            @test !isempty(result["scopes"])
            # Every example settles on its target.
            @test signals(result, item(result, result["scopes"][1]["signals"][end]["signal"]))["lines"][end]["values"][end] ≈
                  Dict("feedback_loop" => 1, "motor_speed" => 10,
                "digital_motor_control" => 100, "aircraft_trim_harness" => 60,
                "autopilot_modes" => 5.154, "six_dof_aircraft" => 53.64)[name] rtol = 0.02
        end
        @test call(session, "example", Dict("name" => "../Project"))[1] == 400
        # Another model can be opened from this one, but not just any file.
        status, result = call(session, "open_file", Dict("file" => "none.toml", "is_example" =>
            true))
        @test status == 400 && occursin("no file `none.toml`", result["error"])
        @test call(session, "open_file", Dict("file" => "autopilot_modes.jl", "is_example" =>
            true))[1] == 400
    end

finally
    close(session)
end

@testset "workspace" begin
    workspace = Module(:Workspace)
    set(code) = Core.eval(workspace, Meta.parse(code))
    get_out() = Base.invokelatest(getglobal, workspace, :out)
    session = start_editor(; workspace)
    try
        model = ramp(simulation = Dict("stop" => 2))
        model["document"]["blocks"][1]["value"] = Dict("param" => "level")
        _, result = call(session, "check", model)
        @test result["shares_workspace"] && result["workspace"] == []
        @test occursin("no variable named `level`", result["problems"][1]["message"])

        set("level = 4")
        set("A = zeros(3, 4)")
        set("f(x) = x")   # defined after the editor started
        _, result = call(session, "check", model)
        @test isempty(result["problems"])
        @test result["workspace"] == [
            Dict("name" => "A", "value" => "3×4 matrix"), Dict("name" => "level", "value" => "4")]

        _, result = call(session, "simulate", model)
        @test isempty(result["not_set"]) && get_out()["view.in"][end] ≈ 8
        set("level = 1")
        call(session, "simulate", model)
        @test get_out()["view.in"][end] ≈ 2

        call(session, "simulate", doc([]))        # a run that fails leaves the last result
        @test get_out()["view.in"][end] ≈ 2
    finally
        close(session)
    end

    blocked = Module(:Blocked)
    Core.eval(blocked, :(const out = 1))
    @test !SimulationLink.set_variable(blocked, "out", "x")
    @test SimulationLink.set_variable(nothing, "out", "x")
end

@testset "closing" begin
    @test !isopen(session)
    s = start_editor()
    @test call(s, "save", ramp())[1] == 400  # it has no file to write to
    call(s, "bye")
    call(s, "start")                          # a reload keeps it alive
    sleep(5)
    @test isopen(s)
    call(s, "bye")
    @test timedwait(() -> !isopen(s), 10) == :ok
    @test_throws "there is no folder" start_editor(joinpath(folder, "nowhere", "m.toml"))
end

@testset "thinning keeps peaks" begin
    v = zeros(100_000, 2)
    v[54_321, 1], v[777, 2] = 5, -3
    keep = points_to_plot(v)
    @test length(keep) < 5000 && issubset([1, 777, 54_321, 100_000], keep)
    @test points_to_plot(zeros(10, 1)) == 1:10
end

end

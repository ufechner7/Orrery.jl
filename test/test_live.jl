module LiveTests

using SimulationLink, Test
using SimulationLink: LiveRun, set_keys!, recent_result, start_editor, trim_document,
                      read_document
import HTTP, JSON

@testset "in step with the clock" begin
    model = Model("t")
    add!(model, "x", Sine())
    simulate(model; stop = 0.1, pace = 10)
    # Not much more than asked, even on a busy computer, and never less.
    @test 0.99 < (@elapsed simulate(model; stop = 1, pace = 1)) < 2
    @test 0.49 < (@elapsed simulate(model; stop = 1, pace = 2, step = 0.01)) < 1.5
    @test_throws ArgumentError simulate(model; stop = 1, pace = -1)

    live = LiveRun(1.0)
    @atomic live.paused = true
    run = @async simulate(model; stop = 0.5, live)
    sleep(0.8)
    @test !istaskdone(run)
    @atomic live.paused = false
    @test timedwait(() -> istaskdone(run), 10) == :ok
    @test fetch(run).time[end] == 0.5

    live = LiveRun(1.0)
    run = @async simulate(model; stop = 100, live)
    @test timedwait(() -> recent_result(live, 0.3) !== nothing, 10) == :ok
    sleep(0.6)
    recent = recent_result(live, 0.3)
    @test 0 < recent.time[end] - recent.time[1] <= 0.3
    @atomic live.stopping = true
    @test timedwait(() -> istaskdone(run), 10) == :ok
    @test 0.5 < fetch(run).time[end] < 10
end

@testset "keyboard" begin
    foreach(check_block, (Keyboard(), Joystick(), Joystick(0.1; axes = 1, buttons = 1)))
    model = Model("t")
    add!(model, "stick", Keyboard("ArrowUp", "ArrowDown"; rate = 2))
    add!(model, "throttle", Keyboard(
        "w", "s"; rate = 1, centre = false, x0 = 0.5, lower = 0, upper = 0.8))
    live = LiveRun()
    set_keys!(live, ["ArrowUp", "W"])
    steps = Ref(0)
    # Fixed steps of one sample, so what happens when is certain.
    result = simulate(model; stop = 2, step = 0.02, live,
        after_step = () -> (steps[] += 1) == 50 && set_keys!(live, String[]))
    at(name, t) = signal_at(result, name, t)
    @test at("stick", 0.31) ≈ 0.64 atol = 1e-9
    @test at("stick", 0.99) == 1 && result["stick"][end] == 0
    @test at("throttle", 0.99) == 0.8 && result["throttle"][end] == 0.8
    # Nobody holds a key in a usual run.
    @test all(==(0.5), simulate(model; stop = 1)["throttle"])
    @test_throws ArgumentError Keyboard("", "")
end

@testset "without a joystick, nothing moves" begin
    model = Model("t")
    add!(model, "j", Joystick(; number = 16))
    @test all(==(0), simulate(model; stop = 0.1)["j.axes"])
end

@testset "fly the aircraft" begin
    path = joinpath(pkgdir(SimulationLink), "examples", "fly_aircraft.toml")
    @test read_document(path)["simulation"]["pace"] == 1
    level = simulate(path; stop = 5)
    @test level["aircraft.altitude"][end] ≈ 300 atol = 1e-3
    @test level["aircraft.speed"][end] ≈ 53.64 atol = 1e-3
    fly(key) = (live = LiveRun(); set_keys!(live, [key]); simulate(path; stop = 1.5, live))
    @test rad2deg(fly("ArrowRight")["aircraft.bank"][end]) > 5
    @test rad2deg(fly("ArrowLeft")["aircraft.bank"][end]) < -5
    # As in an aircraft, pulling back (the down key) raises the nose.
    @test fly("ArrowDown")["aircraft.pitch"][end] > level["aircraft.pitch"][1] + 0.02
end

@testset "in the editor" begin
    session = start_editor()
    function call(action, body = Dict())
        result = HTTP.post("http://127.0.0.1:$(HTTP.port(session.server))/api/$action",
            ["Content-Type" => "application/json"],
            JSON.json(merge(Dict{String, Any}("token" => session.token), body)); status_exception = false)
        return JSON.parse(String(result.body); dicttype = Dict{String, Any})
    end
    entry(name, type; more...) = Dict{String, Any}(
        "name" => name, "type" => type, (string(k) => v for (k, v) in more)...)
    model = Dict{String, Any}("document" => Dict{String, Any}("name" => "t",
        "simulation" => Dict{String, Any}("stop" => 60, "pace" => 1),
        "blocks" =>
            [entry("k", "Keyboard"), entry("x", "Integrator"), entry("view", "Scope")],
        "connections" => [
            Dict("from" => "k.out", "to" => "x.in"), Dict("from" => "x.out", "to" => "view.in")]))
    try
        @test call("live") == Dict("running" => false)
        run = @async call("simulate", model)
        @test timedwait(
            () -> haskey(call("live", Dict("plots" => true, "keys" =>
                    ["arrowup"])), "to"), 30) == :ok
        result = call("live", Dict("plots" => true))
        @test result["keys"] == ["arrowup", "arrowdown"]
        @test result["scopes"][1]["name"] == "view"
        number = result["runs"][end]["number"]
        sleep(1)
        result = call("live", Dict("plots" => true, "run" => number))
        @test result["to"] > 0.5 && !haskey(result, "runs")
        line = call("signals", Dict("items" =>
            [Dict("run" => number, "signal" => "x.out")]))
        @test line["series"][1]["lines"][1]["values"][end] > 0
        @test call("live", Dict("paused" => true))["paused"]
        sleep(0.2)
        stoppedAt = call("live", Dict("plots" => true, "run" => number))["to"]
        sleep(0.4)
        @test call("live", Dict("plots" => true, "run" => number))["to"] == stoppedAt
        call("stop")
        @test timedwait(() -> istaskdone(run), 20) == :ok
        result = fetch(run)
        @test result["stopped"] && result["time"] ≈ stoppedAt
        @test length(result["runs"]) == 1

        # Go on, and then again after the end.
        model["document"]["simulation"] = Dict{String, Any}("stop" => stoppedAt + 1)
        result = call("simulate", merge(model, Dict("go_on" => true)))
        @test result["time"] ≈ stoppedAt + 1 && !result["stopped"]
        result = call("simulate", merge(model, Dict("go_on" => true)))
        @test result["time"] ≈ 2 * (stoppedAt + 1)
        @test length(result["runs"]) == 1 ||
              result["runs"][end]["number"] > result["runs"][1]["number"]
        # A model with other blocks cannot go on.
        push!(model["document"]["blocks"], entry("c", "Constant"))
        result = call("simulate", merge(model, Dict("go_on" => true)))
        @test occursin("does not fit block `c`", result["problems"][1]["message"])
    finally
        close(session)
    end
end

@testset "going on after a wire was moved" begin
    session = SimulationLink.start_editor()
    model = Model("t")
    add!(model, "a", Constant(1))
    add!(model, "b", Constant(2))
    add!(model, "i", Integrator())
    connect!(model, "a.out" => "i.in")
    run(stop; go_on) = (doc = SimulationLink.document(model);
        doc["simulation"] = Dict{String, Any}("stop" => stop);
        SimulationLink.run_document(session, doc; go_on))
    try
        @test !haskey(run(1.0; go_on = false), :problems)
        delete!(model.sources, (model.numbers["i"], 1))
        connect!(model, "b.out" => "i.in")
        @test run(2.0; go_on = true).time == 2
        result = session.finished
        @test result["i.out"][end] ≈ 3 && result.time[1] == 0
        @test signal_at(result, "i.in", 0.5) == 1 && signal_at(result, "i.in", 1.5) == 2
        @test run(3.0; go_on = true).time == 3 && session.finished["i.out"][end] ≈ 5
    finally
        close(session)
    end
end

end

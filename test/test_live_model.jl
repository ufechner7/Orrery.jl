module LiveModelTests

# A model of the workspace in the editor, where changes go both ways, and what a model remembers of it.
using Embody, Test
import HTTP, JSON
using Embody: start_editor

function call(session, action, body = Dict())
    result = HTTP.post("http://127.0.0.1:$(HTTP.port(session.server))/api/$action",
        ["Content-Type" => "application/json"],
        JSON.json(merge(Dict{String, Any}("token" => session.token), body)); status_exception = false)
    return JSON.parse(String(result.body); dicttype = Dict{String, Any})
end
# What the page sends after a change, with the number of the version that it has.
function check(session, doc, number)
    call(session, "check", Dict("document" => doc, "drawing" => number))
end
changes(session, number) = call(session, "changes", Dict("drawing" => number))
setting(doc, name) = only(block for block in doc["blocks"] if block["name"] == name)

struct Odd <: AbstractBlock end
Embody.outports(::Odd) = (Port(:out),)

workspace = Module(:Workspace)
Core.eval(workspace, :(Kp = 6))

function loop()
    model = Model("loop")
    add!(model, "u", Constant(1))
    add!(model, "g", Gain(2))
    add!(model, "x", Integrator())
    connect!(model, "u.out" => "g.in")
    return connect!(model, "g.out" => "x.in")
end
final(model) = simulate(model; stop = 1)["x.out"][end]

model = loop()
session = start_editor(model; workspace)
try
    start = call(session, "start")
    doc, number = start["document"], start["drawing"]

    @testset "from the window to the workspace" begin
        @test start["in_workspace"] && start["path"] === nothing && !start["unsaved"]
        @test [block["name"] for block in doc["blocks"]] == ["u", "g", "x"]
        # Nothing was changed, so the blocks stay the very same.
        blocks = model.blocks
        doc["layout"] = Dict("g" => Dict("x" => 300, "y" => 40))
        doc["connections"][1]["bends"] = [250, 60, 280]
        result = check(session, doc, number)
        @test result["drawing"] > number && !result["behind"] && model.blocks === blocks
        number = result["drawing"]
        @test check(session, doc, number)["drawing"] == number &&
              changes(session, number) == Dict()

        setting(doc, "g")["k"] = 5
        doc["name"] = "renamed"
        number = check(session, doc, number)["drawing"]
        @test model.name == "renamed" && model.blocks[2].k == 5 && final(model) ≈ 5

        # With a mistake, the model waits.
        setting(doc, "g")["k"] = Dict("param" => "nothing_here")
        result = check(session, doc, number)
        @test result["behind"] && result["drawing"] == number &&
              length(result["problems"]) == 1
        @test final(model) ≈ 5
        setting(doc, "g")["k"] = Dict("param" => "Kp")
        result = check(session, doc, number)
        @test !result["behind"] && final(model) ≈ 6
        number = result["drawing"]
        # A new value of the variable counts from the next check.
        Core.eval(workspace, :(Kp = 7))
        number = check(session, doc, number)["drawing"]
        @test final(model) ≈ 7
    end

    @testset "from the workspace to the window" begin
        add!(model, "h", Gain(3))
        connect!(model, "x.out" => "h.in")
        result = changes(session, number)
        doc = result["document"]
        @test result["drawing"] > number && length(doc["blocks"]) == 4 &&
              length(doc["connections"]) == 3
        # Positions and expressions stay.
        @test doc["layout"]["g"] == Dict("x" => 300, "y" => 40)
        @test [get(wire, "bends", nothing) for wire in doc["connections"]] ==
              [[250, 60, 280], nothing, nothing]
        @test setting(doc, "g")["k"] == Dict("param" => "Kp")

        # A change from the page that had not seen this gets it first, and does not undo it.
        old = deepcopy(doc)
        pop!(old["blocks"])
        pop!(old["connections"])
        @test length(check(session, old, number)["document"]["blocks"]) == 4 &&
              length(model.blocks) == 4
        number = result["drawing"]

        # A setting changed in Julia takes the place of an expression.
        model.blocks[2] = Gain(9)
        result = changes(session, number)
        @test setting(result["document"], "g")["k"] == 9
        doc, number = result["document"], result["drawing"]
    end

    @testset "two windows" begin
        other = start_editor(model; workspace)
        try
            @test call(other, "start")["drawing"] == number
            setting(doc, "h")["k"] = 4
            result = check(other, doc, number)
            @test setting(changes(session, number)["document"], "h")["k"] == 4
            number = result["drawing"]
        finally
            close(other)
        end
        @test isopen(session)
    end

    @testset "blocks that cannot be shown" begin
        @test_throws "not registered" start_editor(add!(Model("odd"), "o", Odd()))
        add!(model, "o", Odd())
        result = check(session, doc, number)
        @test occursin("cannot be shown", result["trouble"]) && length(model.blocks) == 5
    end
finally
    close(session)
end

@testset "files" begin
    folder = mktempdir()
    path = joinpath(folder, "loop.toml")
    model = loop()
    session = start_editor(model)
    try
        start = call(session, "start")
        doc = start["document"]
        doc["layout"] = Dict("g" => Dict("x" => 300, "y" => 40))
        doc["variables"] = Dict("K" => 5)
        doc["simulation"] = Dict("stop" => 3)
        setting(doc, "g")["k"] = Dict("param" => "K")
        check(session, doc, start["drawing"])
    finally
        close(session)
    end
    # What the window knew is still there without it, and in a file.
    save_model(path, model)
    text = read(path, String)
    @test occursin("k = { param = \"K\" }", text) && occursin("x = 300", text) &&
          occursin("stop = 3", text)
    again = load_model(path)
    @test final(again) ≈ 5
    save_model(joinpath(folder, "copy.toml"), again)
    @test read(joinpath(folder, "copy.toml"), String) == text
    # A value given on loading is the one that is kept.
    @test load_model(path; K = 8).drawing.document["variables"]["K"] == 8

    # A model from a file is saved to that file.
    loaded = load_model(path)
    session = start_editor(loaded)
    try
        start = call(session, "start")
        @test start["path"] == path && !start["unsaved"] &&
              start["document"]["layout"]["g"]["x"] == 300
        loaded.blocks[1] = Constant(2)
        result = changes(session, start["drawing"])
        @test call(session, "save", Dict("document" => result["document"]))["path"] == path
        @test final(load_model(path)) ≈ 10
        @test changes(session, result["drawing"]) == Dict()        # saving is not a change
    finally
        close(session)
    end
    # Opened again, it knows that the file is up to date, and a copy does not own the file.
    for (model, owner) in ((loaded, path), (copy(loaded), nothing))
        session = start_editor(model)
        start = call(session, "start")
        @test start["path"] == owner && !start["unsaved"] &&
              start["document"]["layout"]["g"]["x"] == 300
        close(session)
    end

    # A file used by the model is found from wherever the model is saved.
    outer = Model("outer")
    add!(outer, "part", ModelReference(path; variables = (; K = 2)))
    mkdir(joinpath(folder, "sub"))
    for place in (joinpath(folder, "outer.toml"), joinpath(folder, "sub", "outer.toml"))
        save_model(place, outer)
        @test load_model(place).blocks[1].model.blocks[2].k == 2
        session = start_editor(outer)
        start = call(session, "start")
        result = check(session, start["document"], start["drawing"])
        @test isempty(result["problems"]) && !result["behind"]
        close(session)
    end
end

end

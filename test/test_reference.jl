module ReferenceTests

using Embody, Test
using Embody: Place, build_model, check_document, read_document, start_editor,
              open_reference, run_document

mktempdir() do folder
    function file(name, text)
        (path = joinpath(folder, name); mkpath(dirname(path));
            write(path, "format_version = 1\n" * text); path)
    end
    ENGINE = """
        name = "engine"
        variables = { gain = 2.0, lag = 0.5 }
        blocks = [{ name = "u", type = "Inport" }, { name = "g", type = "Gain", k = { param = "gain" } },
            { name = "f", type = "TransferFunction", num = [1.0], den = [1.0, 2.0] }, { name = "view", type = "Scope" }, { name = "y", type = "Outport" }]
        connections = [{ from = "u.out", to = "g.in" }, { from = "g.out", to = "f.in" }, { from = "g.out", to = "view.in" }, { from = "g.out", to = "y.in" }]
        """
    file("parts/engine.toml", ENGINE)
    MAIN = """
        name = "main"
        variables = { K = 7.0 }
        blocks = [{ name = "c", type = "Constant", value = 1.0 }, { name = "a", type = "ModelReference", file = "parts/engine.toml" },
            { name = "b", type = "ModelReference", file = "parts/engine.toml", variables = { gain = { param = "K" }, lag = 1 } }, { name = "o", type = "Scope" }]
        connections = [{ from = "c.out", to = "a.u" }, { from = "c.out", to = "b.u" }, { from = "b.y", to = "o.in" }]
        """
    main = file("main.toml", MAIN)

    @testset "use and follow a file" begin
        result = simulate(load_model(main); stop = 1)
        @test result["a.y"][end] == 2 && result["b.y"][end] == 7 &&
              result["b/g.out"][end] == 7
        @test simulate(main; stop = 1, parameters = (K = 8,))["b.y"][end] == 8
        file("parts/engine.toml", replace(ENGINE, "gain = 2.0" => "gain = 3.0"))
        result = simulate(main; stop = 1)
        @test result["a.y"][end] == 3 && result["b.y"][end] == 7
    end

    @testset "in code, and saved" begin
        model = Model("m")
        add!(model, "c", Constant(1))
        add!(model,
            "e",
            ModelReference(joinpath(folder, "parts", "engine.toml");
                variables = (gain = 5,), runs = "enabled", outputs = "reset"))
        connect!(model, "c.out" => "e.u")
        connect!(model, "c.out" => "e.enable")
        path = joinpath(folder, "other", "saved.toml")
        mkpath(dirname(path))
        save_model(path, model)
        text = read(path, String)
        @test occursin("file = \"../parts/engine.toml\"", text) &&
              !occursin("Gain", text) && occursin("variables = { gain = 5 }", text)
        copy = load_model(path)
        @test copy.blocks[2].runs == "enabled" && simulate(copy; stop = 1)["e.y"][end] == 5
        # A reference inside a reference is looked for beside the file that has it.
        file("top.toml",
            """name = "top"\nblocks = [{ name = "s", type = "ModelReference", file = "other/saved.toml" }]""")
        @test simulate(joinpath(folder, "top.toml"); stop = 1)["s/e.y"][end] == 5
    end

    @testset "mistakes" begin
        use(name;
            more = "") = """name = "x"\nblocks = [{ name = "r", type = "ModelReference", file = "$name"$more }]"""
        fails(text, reason) = @test_throws reason load_model(file("wrong.toml", text))
        fails(use("none.toml"), "there is no file `none.toml`")
        fails(use(""), "choose a model file")
        fails(use("//server/share/x.toml"), "network address")
        fails(use("""\\\\\\\\server\\\\x.toml"""), "network address")
        fails(use("wrong.toml"), "cannot use itself")
        file("wrong2.toml", use("wrong.toml"))
        fails(use("wrong2.toml"), "wrong.toml → wrong2.toml → wrong.toml")
        fails(use("parts/engine.toml"; more = ", variables = { size = 1 }"), "no variable `size`")
        fails(
            use("parts/engine.toml"; more = ", variables = { gain = { param = \"nowhere\" } }"),
            "no variable named `nowhere`")
        fails(use("parts/engine.toml"; more = ", variables = 3"), "expected names")
        write(joinpath(folder, "notes.toml"), "a = 1")
        fails(use("notes.toml"), "`notes.toml`: this is not an Embody model")
        file("bad.toml",
            """name = "bad"\nblocks = [{ name = "g", type = "Gain", size = "x" }, { name = "h", type = "Nothing" }]""")
        fails(use("bad.toml"), "in `bad.toml`: block `g`")
        file("open.toml", """name = "open"\nblocks = [{ name = "g", type = "Gain" }]""")
        @test_throws "r/g.in" simulate(load_model(file("wrong.toml", use("open.toml"))); stop = 1)

        # In the editor, everything is shown on the block that the page has.
        doc = read_document(joinpath(folder, "wrong.toml"))
        problem = only(check_document(doc, nothing, Place(folder)).problems)
        @test problem.blocks == ["r"] &&
              problem.message == "input `in` is not connected to `r/g`"
    end

    @testset "in the editor" begin
        session = start_editor(main)
        try
            place = Embody.get_place(session, Dict{String, Any}())
            doc = read_document(main)
            checked = check_document(doc, nothing, place)
            @test isempty(checked.problems) &&
                  [port.name for port in checked.blocks["b"].inputs] == [:u] &&
                  !haskey(checked.blocks, "b/g")
            result = run_document(session, doc, place)
            @test [x.name for x in result.scopes] == ["o"]       # not those inside the other file
            other = open_reference(session, "parts/engine.toml", place; window = false)
            @test other.path == realpath(joinpath(folder, "parts", "engine.toml")) ||
                  samefile(other.path, joinpath(folder, "parts", "engine.toml"))
            @test_throws "already open" open_reference(session, "parts/engine.toml", place; window = false)
            close(other)
            again = open_reference(session, "parts/engine.toml", place; window = false)
            close(again)
            @test_throws "no file" open_reference(session, "x.toml", place; window = false)
        finally
            close(session)
        end
    end
end

end

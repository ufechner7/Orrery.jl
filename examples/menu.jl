# A menu to run the examples. At the Julia prompt:
#
#   using SimulationLink
#   include(joinpath(pkgdir(SimulationLink), "examples", "menu.jl"))
#
# After starting Julia with bin/run_julia, `menu()` does the same. From a terminal, in the root folder:
#
#   julia --project=. -i examples/menu.jl
#
# Without -i the examples only print, and show no plots.
#
# After an example, the menu offers to show the block diagrams of its models in the editor.

using REPL.TerminalMenus: RadioMenu, request
using SimulationLink: SimulationLink, Model, load_model, open_editor

const EXAMPLES_FOLDER = @__DIR__

# The path of each example in this folder, and what it shows.
function example_list()
    list = Pair{String, String}[]
    # The scripts of the features are described in a table.
    for line in eachline(joinpath(EXAMPLES_FOLDER, "features", "README.md"))
        row = match(r"^\| \[[^\]]+\]\(([^)]+\.jl)\) \| (.*) \|$", line)
        row === nothing && continue
        push!(list, joinpath("features", row[1]) => replace(row[2], "**" => "", "`" => ""))
    end
    push!(list, "aircraft_trim.jl" => "Trim, linearise and fly a light aircraft from a model file",
        "six_dof_aircraft.jl" => "A complete aircraft with six degrees of freedom",
        "lorenz.jl" => "Synchronise two Lorenz oscillators",
        joinpath("kite", "park_kite.jl") => "Fly a kite. Needs Julia 1.13 and a large download")
    return list
end

# In a module of its own, so that the names of one example cannot clash with those of another.
# The module is kept as `example` at the prompt, and returned.
function run_example(file)
    path = joinpath(EXAMPLES_FOLDER, file)
    startswith(file, "kite") && return run_kite(path)
    example = Module(:Example)
    Core.eval(Main, :(example = $example))
    Base.include(example, path)
    println("\nThe variables of this example are in `example`, for instance ",
        "`names(example; all = true)`.")
    return example
end

# The variables of an example that the editor can show: a model, or the path of a model file.
function find_diagrams(example)
    found = Pair{Symbol, Any}[]
    for name in names(example; all = true)
        isdefined(example, name) || continue
        value = getglobal(example, name)
        can_show(value) && push!(found, name => value)
    end
    return found
end

can_show(value) = false
# A model with a block type that is not registered has no diagram.
can_show(model::Model) = succeeds(() -> SimulationLink.current_drawing!(model))
# Some other files, such as a saved state, are TOML too.
can_show(path::String) = endswith(path, ".toml") && isfile(path) && succeeds(() -> load_model(path))

function succeeds(action)
    try
        action()
        return true
    catch err
        err isa InterruptException && rethrow()
        return false
    end
end

# Asks which diagram to show, until the answer is none. <enter> alone goes back to the examples.
function diagram_menu(example)
    diagrams = find_diagrams(example)
    isempty(diagrams) && return nothing
    options = ["back to the examples"; ["show the block diagram of `$name`" for (name, _) in diagrams]]
    while true
        menu = RadioMenu(options; ctrl_c_interrupt = false)
        choice = request("\nWhat next?", menu)
        choice > 1 || return nothing
        isinteractive() || println("Close the window of the editor to go on.")
        # The blocks may use variables and functions of the example.
        open_editor(last(diagrams[choice - 1]); workspace = example)
    end
end

# The kite has packages of its own, so it runs in another Julia. Its windows close when that ends.
function run_kite(path)
    if VERSION < v"1.13-"
        println("This example needs Julia 1.13 or later. This is Julia $VERSION.")
        return nothing
    end
    println("Starting another Julia for this example. The first time takes long.")
    isinteractive() && println("Press <ctrl><d> at its prompt to come back to the menu.")
    code = "using Pkg; Pkg.instantiate(); include($(repr(path)))"
    prompt = isinteractive() ? `-i` : ``
    run(ignorestatus(`$(Base.julia_cmd()) --project=$(dirname(path)) $prompt -e $code`))
    return nothing
end

function example_menu()
    list = example_list()
    width = maximum(length(basename(file)) for (file, _) in list)
    options = [rpad(basename(file), width + 2) * text for (file, text) in list]
    push!(options, "quit")
    choice = 1
    while true
        # As many lines as fit, with room for the question.
        pagesize = clamp(displaysize(stdout)[1] - 4, 5, length(options))
        menu = RadioMenu(options; pagesize, ctrl_c_interrupt = false)
        # The cursor starts at the example that ran last.
        choice = request("\nChoose an example to run, or press `q` to quit:", menu; cursor = choice)
        choice in eachindex(list) || break
        file = first(list[choice])
        println("\n", file, "\n")
        try
            example = run_example(file)
            # The example has just defined its names, which this running function cannot see yet.
            example === nothing || Base.invokelatest(diagram_menu, example)
        catch err
            # For example without a C compiler, or after <ctrl><c>. The other examples still work.
            showerror(stderr, err)
            println(stderr)
        end
    end
    println("Left the menu.")
    return nothing
end

example_menu()

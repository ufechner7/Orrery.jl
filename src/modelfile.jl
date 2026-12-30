# Model files: docs/design/001-engine.md, section 5.
#
# A "document" is a model as nested dictionaries and arrays, with the same layout
# whether it came from a TOML file or from the editor. Nothing in it is ever run.

const FORMAT_VERSION = 1

# Something wrong with a document. `block` and `connection` say where, if known;
# `connection` counts from 1, in the diagram named by `level`: "" for the top one, or
# the start of its blocks' full names, such as "controller/".
struct Problem
    message::String
    block::Union{Nothing, String}      # full name
    connection::Union{Nothing, Int}
    level::String
end

function Problem(message; block = nothing, connection = nothing, level = "")
    Problem(message, block === nothing ? nothing : level * block, connection, level)
end

message_of(err::ArgumentError) = err.msg
message_of(err) = sprint(showerror, err)

"""
    load_model(path, workspace = Main; variables...)

Read a model from a TOML file. A variable used by a block is looked for in this order:

1. keyword arguments, as in `load_model("motor.toml"; Kp = 3)`;
2. the variables stored in the file;
3. global variables of `workspace`, which is what you define at the Julia prompt.
   Use `nothing` to do without.

Values are read once, now. Load the model again after changing a variable. The same goes for
other files that the model uses, through a [`ModelReference`](@ref).

Loading never runs code from the file. Throws an `ArgumentError` listing
everything that is wrong with it. Unconnected inputs are allowed, since a file may
hold unfinished work; `simulate` reports those.
"""
function load_model(path::AbstractString, workspace::Union{Nothing, Module} = Main; variables...)
    text = read(path, String)
    doc = parse_document(text)
    model, problems = build_model(doc; place = place_of_file(path), variables, workspace)
    isempty(problems) || throw(ArgumentError(
        "cannot load $(repr(path)):" *
        join("\n  - " * describe(problem) for problem in problems)))
    return keep_drawing!(model, doc, path, text; variables)
end

"""
    save_model(path, model)

Write a model to a TOML file, replacing any file already there.

A model that was opened in the editor or loaded from a file keeps the positions of its blocks, its
variables, and settings that use a variable, such as `Kp`. A setting changed in Julia since then is
written as its value.
"""
function save_model(path::AbstractString, model::Model)
    doc = drawn_document(model; folder = dirname(abspath(path)))
    text = format_document(doc)
    replace_file(path, text)
    current_drawing!(model)
    remember_file!(model, path, text)
    # Files that the model uses are now named from the folder of this one.
    isequal(model.drawing.document, doc) ||
        (model.drawing = with_document(model.drawing, doc, model.drawing.known))
    return nothing
end

# Write next to the file, then swap, so that a failure cannot leave half a model.
function replace_file(path, text)
    target = ispath(path) ? realpath(path) : abspath(path)      # keeps a symbolic link
    temporary = tempname(dirname(target))
    try
        write(temporary, text)
        isfile(target) && chmod(temporary, filemode(target) & 0o777)
        Base.Filesystem.rename(temporary, target)
    catch
        rm(temporary; force = true)
        rethrow()
    end
    return nothing
end

function describe(problem::Problem)
    problem.block === nothing ? problem.message :
    "block `$(problem.block)`: $(problem.message)"
end

read_document(path) = parse_document(read(path, String))

function parse_document(text::AbstractString)
    doc = TOML.tryparse(text)
    doc isa TOML.ParserError && throw(ArgumentError(
        "this is not a valid model file: $(sprint(showerror, doc))"))
    version = get(doc, "format_version", nothing)
    version isa Integer ||
        throw(ArgumentError("this is not an Embody model: it has no `format_version`"))
    version <= FORMAT_VERSION || throw(ArgumentError(
        "this model uses file format $version, but this version of Embody only reads up to " *
        "$FORMAT_VERSION; a newer version is needed"))
    return doc
end

# ---- Document to model ----

const Table = AbstractDict{String}

# Where files named in a model are looked for, and the files being read now, outermost first.
struct Place
    folder::String
    loading::Vector{String}
end
Place(folder::AbstractString = pwd()) = Place(folder, String[])
function place_of_file(path, outer = String[])
    Place(dirname(abspath(path)), [outer; isfile(path) ? realpath(path) : abspath(path)])
end

"Build a model as far as possible. Returns it with a list of everything wrong."
function build_model(doc::Table; variables = (;), workspace = nothing, place = Place())
    problems = Problem[]
    values = read_variables(doc, variables, problems)
    model = build_level(
        doc, get_text(doc, "name", "untitled"), "", values, workspace, place, problems)
    read_points!(model, doc, problems)
    return model, problems
end

function read_points!(model, doc, problems)
    # Without some block, its signals cannot be found, so do not complain about those too.
    complete = isempty(problems)
    signals = Dict("$prefix$name.$(port.name)" => true
    for (level, prefix) in all_levels(model)
    for (name, block) in zip(level.names, level.blocks)
    for port in (inports(block)..., outports(block)...))
    for entry in get_list(doc, "linear_points", problems)
        try
            entry isa Table &&
            all(key -> get(entry, key, nothing) isa AbstractString, ("signal", "type")) ||
                throw(ArgumentError("it needs a `signal` and a `type`"))
            complete && signal_key(signals, entry["signal"]) === nothing &&
                throw(ArgumentError("there is no signal `$(entry["signal"])`"))
            push!(model.points, LinearPoint(entry["signal"], entry["type"]))
        catch err
            err isa ArgumentError || rethrow()
            push!(problems, Problem("linear analysis point: $(err.msg)"))
        end
    end
end

# Build one diagram, adding what is wrong to `problems`.
function build_level(doc, title, level, values, workspace, place, problems)
    model = Model(title)
    for (k, entry) in enumerate(get_list(doc, "blocks", problems, level))
        name = entry isa Table ? get(entry, "name", nothing) : nothing
        if !(name isa AbstractString)
            push!(problems, Problem("block number $k has no name"; level))
            continue
        end
        try
            type = get(entry, "type", nothing)
            block = if type == "Subsystem"
                inner = build_level(
                    entry, name, "$level$name/", values, workspace, place, problems)
                runs, states, outputs = read_settings(entry, values, workspace; ignore = INNER_KEYS)
                Subsystem(inner; runs, states, outputs)
            elseif type == "ModelReference"
                build_reference(read_settings(entry, values, workspace)..., workspace, place)
            else
                build_block(entry, values, workspace)
            end
            add!(model, name, block)
        catch err
            err isa InterruptException && rethrow()
            push!(problems, Problem(message_of(err); block = name, level))
        end
    end

    names = Set(get(blockEntry, "name", nothing)
    for blockEntry in get_list(doc, "blocks", Problem[]) if blockEntry isa Table)
    for (k, entry) in enumerate(get_list(doc, "connections", problems, level))
        from, to = entry isa Table ?
                   (get(entry, "from", nothing), get(entry, "to", nothing)) :
                   (nothing, nothing)
        if !(from isa AbstractString && to isa AbstractString)
            push!(problems, Problem("connection number $k needs `from` and `to`"; connection = k, level))
            continue
        end
        # A connection to a block that could not be built is not a second mistake.
        any(
            path -> (block = first(split(path, '.'));
                block in names && !haskey(model.numbers, block)),
            (from, to)) && continue
        try
            connect!(model, from => to)
            # Wires from the same output carry the same signal, so one name is enough.
            name = get(entry, "name", "")
            name isa AbstractString ||
                throw(ArgumentError("the name of a signal must be text"))
            isempty(name) || name_signal!(model, from, name)
        catch err
            err isa ArgumentError || rethrow()
            push!(problems, Problem(err.msg; connection = k, level))
        end
    end
    return model
end

function get_text(doc, key, default)
    (value = get(doc, key, default); value isa AbstractString ? String(value) : default)
end

function get_list(doc, key, problems, level = "")
    list = get(doc, key, [])
    list isa AbstractVector && return list
    push!(problems, Problem("`$key` must be a list"; level))
    return []
end

function read_variables(doc, replacements, problems)
    values = Dict{String, Any}()
    table = get(doc, "variables", Dict{String, Any}())
    if !(table isa Table)
        push!(problems, Problem("`variables` must be a table of names and values"))
        table = Dict{String, Any}()
    end
    for (name, value) in table
        try
            Base.isidentifier(name) || throw(ArgumentError("it is not a valid name"))
            values[name] = to_number(value)
        catch err
            err isa ArgumentError || rethrow()
            push!(problems, Problem("variable `$name`: $(err.msg)"))
        end
    end
    used = used_variables(doc)
    for (name, value) in pairs(replacements)
        if haskey(values, string(name)) || string(name) in used
            values[string(name)] = value
        else
            push!(problems, Problem("the model has no variable `$name`"))
        end
    end
    return values
end

# Names of the variables that blocks refer to.
function used_variables(doc)
    blocks = get(doc, "blocks", [])
    blocks isa AbstractVector || return Set{Any}()
    names = Set{Any}()
    for block in blocks, value in (block isa Table ? values(block) : ()),
        entry in (value isa Table ? (value, values(value)...) : ())
        entry isa Table || continue
        push!(names, get(entry, "param", nothing))
        get(entry, "expr", nothing) isa AbstractString &&
            union!(names, expression_names(entry["expr"]))
    end
    foreach(
        block -> block isa Table && haskey(block, "blocks") &&
                 union!(names, used_variables(block)), blocks)
    return names
end

function build_block(entry::Table, variables, workspace)
    values = read_settings(entry, variables, workspace)
    try
        return find_block_type(entry["type"]).build(values...)
    catch err
        err isa Union{MethodError, TypeError} || rethrow()
        throw(ArgumentError("a setting has the wrong kind of value, such as a vector where " *
                            "a single number is needed"))
    end
end

"""
    ModelReference(path; variables = (;), workspace = Main, runs = "always", states = "held", outputs = "held")

A model from its own file, used as one block. Many models, or many places in one, can use the
same file, and all follow when it changes: a model file stores only the name of the file it
uses, and reads it again each time it is loaded. Its ports are the [`Inport`](@ref) and
[`Outport`](@ref) blocks of the top diagram of that file.

`variables` replaces variables of the file, in this place only. Others come from the file, or else
from `workspace`. `runs`, `states` and `outputs` are those of a [`Subsystem`](@ref).

```julia
add!(model, "left", ModelReference("engine.toml"; variables = (max_thrust = 900,)))
add!(model, "right", ModelReference("engine.toml"))
```
"""
function ModelReference(
        path::AbstractString; variables = (;), workspace::Union{Nothing, Module} = Main,
        runs = "always", states = "held", outputs = "held")
    build_reference(
        path, Dict{String, Any}(string(k) => value for (k, value) in pairs(variables)),
        runs, states, outputs, workspace, Place())
end

function build_reference(file, variables, runs, states, outputs, workspace, place)
    path = reference_path(file, place.folder)
    inside = place_of_file(path, place.loading)
    last(inside.loading) in place.loading && throw(ArgumentError(
        "a model cannot use itself: $(join(basename.(inside.loading), " → "))"))
    model, problems = try
        build_model(read_document(path); variables, workspace, place = inside)
    catch err
        err isa ArgumentError || rethrow()
        throw(ArgumentError("`$file`: $(err.msg)"))
    end
    isempty(problems) ||
        throw(ArgumentError("in `$file`: " * join(map(describe, problems), "; ")))
    return Subsystem(model; runs, states, outputs, file = path, variables)
end

function reference_path(file, folder)
    isempty(file) && throw(ArgumentError("choose a model file"))
    # Opening a model must not contact another computer.
    startswith(file, r"[\\/]{2}") &&
        throw(ArgumentError("`$file` is a network address; copy the file to this computer"))
    path = normpath(joinpath(folder, file))
    isfile(path) || throw(ArgumentError("there is no file `$file` in the folder `$folder`"))
    return path
end

# The values of a block's settings, in the order of its type.
function read_settings(entry::Table, variables, workspace; ignore = ())
    typeName = get(entry, "type", nothing)
    typeName isa AbstractString || throw(ArgumentError("it has no `type`"))
    type = find_block_type(typeName)
    for key in keys(entry)
        key in ("name", "type") || key in ignore ||
            any(setting -> setting.name == key, type.settings) ||
            throw(ArgumentError(
                "$typeName has no setting `$key`" * (isempty(type.settings) ? "" :
                 "; it has $(quoted_list([setting.name for setting in type.settings]))")))
    end
    return map(type.settings) do setting
        haskey(entry, setting.name) || return setting.default
        try
            return read_setting(setting, entry[setting.name], variables, workspace)
        catch err
            err isa ArgumentError || rethrow()
            throw(ArgumentError("setting `$(setting.name)`: $(err.msg)"))
        end
    end
end

function read_setting(setting::Setting, value, variables, workspace)
    if setting.kind == :variables
        value isa Table && all(Base.isidentifier, keys(value)) ||
            throw(ArgumentError("expected names and their values"))
        number = Setting("value", :number, nothing, "")
        return Dict{String, Any}(name => read_setting(number, item, variables, workspace)
        for (name, item) in value)
    end
    if value isa Table
        name, expression = get(value, "param", nothing), get(value, "expr", nothing)
        length(value) == 1 && (name isa AbstractString || expression isa AbstractString) ||
            throw(ArgumentError(
                "write a variable as { param = \"name\" }, and an expression as { expr = \"2 * name\" }"))
        lookup(name) = haskey(variables, name) ? variables[name] :
                       workspace_value(workspace, name)
        value = name === nothing ? evaluate_expression(expression, lookup) : lookup(name)
        value isa NotDefined && throw(ArgumentError("there is no variable named `$name`" *
                            (workspace === nothing ? "" :
                             " in the model or the Julia workspace")))
        setting.kind == :number && return value
        setting.kind in (:size, :parts) && (value = whole_numbers(value))
    end
    setting.kind == :number && return to_number(value)
    setting.kind == :size && return to_size(value)
    setting.kind == :parts &&
        return value isa AbstractVector ? Tuple(map(to_size, value)) : to_count(value)
    value isa AbstractString || throw(ArgumentError("expected text"))
    setting.kind == :function && return workspace_function(workspace, value)
    setting.kind == :choice && !(value in setting.options) &&
        throw(ArgumentError("choose one of $(quoted_list(setting.options)); got `$value`"))
    return String(value)
end

# Numbers, vectors as lists, and matrices as lists of rows.
function to_number(value::Real)
    value isa Bool ? throw(ArgumentError("expected a number, got $value")) : value
end
function to_number(value)
    throw(ArgumentError("expected a number, vector or matrix, got $(repr(value))"))
end
function to_number(value::AbstractVector)
    isempty(value) && throw(ArgumentError("a vector needs at least one number"))
    all(x -> x isa Real && !(x isa Bool), value) && return float.([value...])
    all(
        row -> row isa AbstractVector && !isempty(row) &&
               all(x -> x isa Real && !(x isa Bool), row), value) &&
    allequal(map(length, value)) || throw(ArgumentError(
        "a vector must hold only numbers, and a matrix rows of equal length"))
    return [float(value[i][j]) for i in eachindex(value), j in eachindex(value[1])]
end

# Variables and expressions give lists of decimal numbers, also for sizes such as `[n, 3]`.
whole_numbers(value) = value
function whole_numbers(value::Real)
    isinteger(value) && abs(value) <= maxintfloat() ? Int(value) : value
end
whole_numbers(value::AbstractVector) = map(whole_numbers, value)

function to_count(value)
    value isa Integer && !(value isa Bool) && 1 <= value <= 1000 ? Int(value) :
    throw(ArgumentError("expected a whole number from 1 to 1000"))
end
function to_size(value::AbstractVector)
    length(value) <= 2 ? Tuple(map(to_count, value)) :
    throw(ArgumentError("a size has at most two dimensions"))
end
to_size(value) = (to_count(value),)

# ---- Model to document ----

# `folder` is where the file will be, for the names of other files.
function document(model::Model; folder = nothing)
    Dict{String, Any}(
        "format_version" => FORMAT_VERSION, "name" => model.name, level_document(model, folder)...,
        (isempty(model.points) ? () :
         ("linear_points" =>
            [Dict{String, Any}("signal" => point.signal, "type" => point.type)
             for point in model.points],))...)
end

function level_document(model::Model, folder)
    blocks = map(model.names, model.blocks) do name, block
        type = find_block_type(block)
        entry = Dict{String, Any}("name" => name, "type" => type.name)
        for (setting, value) in zip(type.settings, type.values(block))
            isequal(value, setting.default) || (entry[setting.name] = plain(value))
        end
        if type.name == "ModelReference"
            entry["file"] = file_name_from(block.file, folder)
        elseif block isa Subsystem
            merge!(entry, level_document(block.model, folder))
        end
        entry
    end
    connections = [Dict{String, Any}("from" => output_name(model, model.sources[(i, j)]),
                       "to" => "$(model.names[i]).$(port.name)", (haskey(model.signals, model.sources[(
                           i, j)]) ? ("name" => model.signals[model.sources[(i, j)]],) : ())...)
                   for (i, block) in enumerate(model.blocks)
                   for (j, port) in enumerate(inports(block))
                   if haskey(model.sources, (i, j))]
    return Dict{String, Any}("blocks" => blocks, "connections" => connections)
end

# Always with `/`, so that the file also works on other systems.
function file_name_from(path, folder)
    sameDrive = folder !== nothing &&
                lowercase(first(splitdrive(path))) == lowercase(first(splitdrive(folder)))
    return replace(sameDrive ? relpath(path, folder) : path, Base.Filesystem.path_separator => "/")
end

plain(value::Real) = Float64(value)         # also pi and fractions
plain(value::Table) = Dict{String, Any}(name => plain(x) for (name, x) in value)
plain(value::Union{Integer, AbstractString}) = value
function plain(func::Function)
    name = string(nameof(func))
    Base.isidentifier(name) ||
        throw(ArgumentError("a function without a name cannot be saved; write `function name(...)`"))
    return name
end
plain(value::Union{Tuple, AbstractVector}) = Any[plain(x) for x in value]
plain(value::AbstractMatrix) = Any[plain(collect(row)) for row in eachrow(value)]

# ---- Document to text ----

# Written by hand rather than with TOML.print, to keep blocks in order and to
# put the same things in the same places, so that changes show clearly in Git.
function format_document(doc::Table)
    io = IOBuffer()
    println(io, "format_version = ", FORMAT_VERSION)
    print_entry(io, "name", get_text(doc, "name", "untitled"))
    for key in ("simulation", "variables", "analysis")
        print_table(io, "[$key]", get(doc, key, Dict{String, Any}()))
    end
    for entry in get(doc, "linear_points", [])
        print_table(io, "[[linear_points]]", entry; order = ["signal", "type"])
    end
    print_level(io, doc, "")
    return String(take!(io))
end

# TOML writes the blocks inside a subsystem as `[[blocks.blocks]]`, straight after it.
function print_level(io, doc, path)
    blocks = get(doc, "blocks", [])
    for entry in blocks
        settings = Any[]
        k = findfirst(t -> t.name == get(entry, "type", nothing), LIBRARY)
        k === nothing || append!(settings, setting.name for setting in LIBRARY[k].settings)
        inside = get(entry, "type", nothing) == "Subsystem"
        own = inside ? filter(((key, _),) -> !(key in INNER_KEYS), entry) : entry
        print_table(io, "[[$(path)blocks]]", own; order = ["name"; "type"; settings])
        inside && print_level(io, entry, "$(path)blocks.")
    end
    for entry in get(doc, "connections", [])
        print_table(io, "[[$(path)connections]]", entry; order = [
            "from", "to", "name", "bends"])
    end
    layout = get(doc, "layout", Dict{String, Any}())
    for name in (get(block, "name", "") for block in blocks)
        haskey(layout, name) &&
            print_table(io, "[$(path)layout.$(toml_key(name))]", layout[name]; order = [
                "x", "y"])
    end
end

const INNER_KEYS = ("blocks", "connections", "layout")

function print_table(io, heading, table; order = String[])
    isempty(table) && return
    println(io, "\n", heading)
    rank(key) = something(findfirst(==(key), order), length(order) + 1)
    for key in sort!(collect(keys(table)); by = key -> (rank(key), key))
        print_entry(io, key, table[key])
    end
end

print_entry(io, key, value) = println(io, toml_key(key), " = ", toml_value(value))

toml_key(key) = occursin(r"^[A-Za-z0-9_-]+$", key) ? key : toml_value(key)
toml_value(value::Bool) = string(value)
toml_value(value::Integer) = string(value)
function toml_value(value::AbstractFloat)
    isnan(value) ? "nan" :
    isinf(value) ? (value > 0 ? "inf" : "-inf") : string(Float64(value))
end
toml_value(value::AbstractVector) = "[" * join(map(toml_value, value), ", ") * "]"
function toml_value(value::Table)
    "{ " *
    join(
        ("$(toml_key(k)) = $(toml_value(x))"
        for (k, x) in sort!(collect(value); by = first)), ", ") * " }"
end
function toml_value(value::AbstractString)
    io = IOBuffer()
    TOML.print(io, Dict("k" => String(value)))
    return chomp(String(take!(io)))[5:end]
end

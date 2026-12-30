# What the editor knows about a model besides its blocks: where they are, the variables, expressions
# such as `Kp` in settings, and the stop time. It stays with the model, so a model can move between the
# editor, Julia code and files without losing it. Design: docs/design/002-editor.md.

const DRAWING_NUMBERS = Threads.Atomic{Int}(0)
function Drawing(document, known; path = nothing, text = nothing)
    Drawing(document, known, path, text, Threads.atomic_add!(DRAWING_NUMBERS, 1) + 1)
end
function with_document(drawing::Drawing, document, known)
    Drawing(document, known; drawing.path, drawing.text)
end

# The model as a document with its drawing. What was changed in Julia since is taken from the model.
function drawn_document(model::Model; folder = nothing)
    current = document(model; folder)
    model.drawing === nothing && return current
    drawn = model.drawing.document
    # The settings in `document` that belong to the whole model, such as `variables`.
    kept = filter(((key, _),) -> !haskey(current, key) && key != "linear_points", drawn)
    return merge(kept, current, merge_level(drawn, model.drawing.known, current))
end

# `old` is a diagram as drawn, `known` what the model had then, and `new` what it has now.
function merge_level(old, known, new)
    merged = Dict{String, Any}()
    haskey(old, "layout") && (merged["layout"] = old["layout"])
    find(level, name) = (list = get(level, "blocks", []);
        k = findfirst(block -> block isa Table && get(block, "name", nothing) == name, list);
        k === nothing ? nothing : list[k])
    # Files are written relative to a folder that can differ, so they always come from the model.
    own(block) = Dict{String, Any}(k => value
    for (k, value) in block if !(k in INNER_KEYS) && k != "file")
    merged["blocks"] = map(new["blocks"]) do block
        drawn, before = find(old, block["name"]), find(known, block["name"])
        (drawn === nothing || before === nothing || drawn["type"] != block["type"]) &&
            return block
        entry = isequal(own(before), own(block)) ? own(drawn) : own(block)
        haskey(block, "file") && (entry["file"] = block["file"])
        return haskey(block, "blocks") ? merge(entry, merge_level(drawn, before, block)) :
               entry
    end
    # Where the user put a wire, as long as it still connects the same ports.
    bends = Dict((wire["from"], wire["to"]) => wire["bends"]
    for wire in get(old, "connections", []) if haskey(wire, "bends"))
    merged["connections"] = map(new["connections"]) do wire
        ends = (wire["from"], wire["to"])
        haskey(bends, ends) ? merge(wire, Dict("bends" => bends[ends])) : wire
    end
    return merged
end

# The drawing of a model as it is now, after any changes made in Julia.
function current_drawing!(model::Model)
    known = document(model)
    drawing = model.drawing
    drawing !== nothing && isequal(drawing.known, known) && return drawing
    # The files that a model names are relative to its own.
    folder = drawing === nothing || drawing.path === nothing ? nothing :
             dirname(drawing.path)
    drawn = drawn_document(model; folder)
    return model.drawing = drawing === nothing ? Drawing(drawn, known) :
                           with_document(drawing, drawn, known)
end

# Remember how a model looks in a file. `variables` were given in place of the stored ones.
function keep_drawing!(model::Model, doc, path, text; variables = (;))
    known = try
        document(model)
    catch err         # a function without a name, for example, has no document
        err isa ArgumentError || rethrow()
        return model
    end
    if !isempty(variables)
        doc = copy(doc)
        doc["variables"] = merge(get(doc, "variables", Dict{String, Any}()),
            Dict{String, Any}(string(name) => plain(value)
            for (name, value) in pairs(variables)))
    end
    model.drawing = Drawing(doc, known; path = abspath(path), text)
    return model
end

# The file was written, which does not change the drawing itself.
function remember_file!(model::Model, path, text)
    drawing = model.drawing
    return model.drawing = Drawing(
        drawing.document, drawing.known, abspath(path), text, drawing.number)
end

# Take a change made in the editor: the same `Model`, with the contents of `new`.
function replace_model!(model::Model, new::Model, doc)
    known = document(new)
    drawing = model.drawing
    if !isequal(drawing.known, known)
        for field in (:name, :names, :blocks, :numbers, :sources, :points, :gates, :signals)
            setfield!(model, field, getfield(new, field))
        end
    end
    return model.drawing = with_document(drawing, doc, known)
end

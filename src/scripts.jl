# Working on a model file by name, as scripts do with a Simulink® model.

# The file is read again on every call, so it always has the latest values.
function read_model(path, parameters, workspace)
    doc, place = read_document(path), place_of_file(path)
    variables = (; (Symbol(name) => value for (name, value) in pairs(parameters))...)
    model, problems = build_model(doc; variables, workspace, place)
    isempty(problems) || throw(ArgumentError(
        "cannot use $(repr(path)):" *
        join("\n  - " * describe(problem) for problem in problems)))
    for (name, value) in pairs(variables)
        get!(doc, "variables", Dict{String, Any}())[string(name)] = plain(value)
    end
    return model, doc
end

"""
    simulate(path; parameters = (;), workspace = Main, options...)

Simulate the model in the file `path`. The stop time and solver are those in the file, unless
given in `options`, which are the same as for a [`Model`](@ref). With only `maxstep`, a variable-step
solver of the file is kept, and one with fixed steps is replaced by the usual variable-step solver.

`parameters` replaces variables for this run, as in `(Kp = 3, mass = 1200)`. Other variables come
from the file, or else from the workspace. The file is read at each call and never changed.

[`operspec`](@ref), [`findop`](@ref), [`linearise`](@ref), [`trim`](@ref) and
[`operating_point`](@ref) take a path in the same way.

```julia
t = 0:0.01:10
u = [0.02 * (1 <= x < 2) for x in t]
out = simulate("harness.toml"; inputs = ["elevator" => (t, u)], parameters = (mass = 1200,), from = op)
out["speed"]
```
"""
function simulate(path::AbstractString; parameters = (;), workspace::Union{Nothing, Module} = Main, options...)
    model, doc = read_model(path, parameters, workspace)
    settings = get(doc, "simulation", Dict{String, Any}())
    stop = get(options, :stop, get(settings, "stop", 10.0))
    # A `maxstep` alone does not choose another solver, but one with fixed steps cannot use it.
    replaced = haskey(options, :step) || haskey(options, :method) ||
               (haskey(options, :maxstep) &&
                get(settings, "solver", "variable") in FIXED_METHODS)
    solver = replaced ? (;) :
             solver_options(settings, stop -
                                      get(options, :start, start_of(get(options, :from, nothing))))
    from = !haskey(options, :from) && get(settings, "from", nothing) == "trim" ?
           (; from = trim_document(model, doc, workspace)) : (;)
    return simulate(model; stop, solver..., from..., options...)
end

"The same as [`simulate`](@ref), by its Simulink® name."
const sim = simulate

for f in (:operspec, :findop, :trim, :operating_point, :linearise)
    @eval $f(path::AbstractString, arguments...; parameters = (;),
        workspace::Union{Nothing, Module} = Main, options...) = $f(
        first(read_model(path, parameters, workspace)), arguments...; options...)
end
function addoutputspec!(spec::OperSpec, path::AbstractString, signal::AbstractString;
        parameters = (;), workspace::Union{Nothing, Module} = Main)
    addoutputspec!(spec, first(read_model(path, parameters, workspace)), signal)
end

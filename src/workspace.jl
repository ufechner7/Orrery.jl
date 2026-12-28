# Sharing variables and results with the Julia workspace: the module where people
# type at the prompt, normally `Main`. As in Simulink® models, a block looks for a name among
# the model's own variables first, then in the workspace. `nothing` means no workspace.
#
# Everything goes through `invokelatest`, because the editor's server started before
# the variables it reads were defined.

struct NotDefined end

function global_value(workspace::Module, name::Symbol)
    isdefined(workspace, name) ? getglobal(workspace, name) : NotDefined()
end

"The value of a workspace variable for use in a block, or `NotDefined()`."
workspace_value(::Nothing, name) = NotDefined()
function workspace_value(workspace::Module, name)
    value = Base.invokelatest(global_value, workspace, Symbol(name))
    value isa NotDefined && return value
    number = as_number(value)
    number === nothing && throw(ArgumentError(
        "`$name` in the Julia workspace is a $(typeof(value)); a block needs a number, vector or matrix"))
    return number
end

# Look up a function by name. Only functions people defined or loaded themselves are
# allowed, so that a model file cannot call one of Julia's own, such as `exit` or `rm`.
function workspace_function(workspace, name)
    name == "identity" && return identity       # the default, which is harmless
    func = workspace === nothing || !Base.isidentifier(name) ? NotDefined() :
           Base.invokelatest(global_value, workspace, Symbol(name))
    func isa NotDefined &&
        throw(ArgumentError("there is no function `$name` in the Julia workspace; " *
                            "define it at the Julia prompt, or `include` the file that does"))
    func isa Function ||
        throw(ArgumentError("`$name` in the Julia workspace is not a function"))
    home = Base.moduleroot(parentmodule(func))
    folder = pkgdir(home)
    (home in (Base, Core) || folder !== nothing && startswith(folder, Sys.STDLIB)) &&
        throw(ArgumentError(
            "`$name` is one of Julia's own functions; define a function that calls it instead"))
    return func
end

# Copies arrays, so that later changes in the workspace cannot alter a model.
# Returns `nothing` for anything that is not a number, vector or matrix.
as_number(value::Bool) = nothing
as_number(value::Union{Integer, AbstractFloat}) = value
as_number(value::Real) = Float64(value)     # such as pi or 1//3
function as_number(value::Union{AbstractVector, AbstractMatrix})
    !isempty(value) && all(x -> x isa Real && !(x isa Bool), value) ?
    Array{Float64}(value) : nothing
end
as_number(value) = nothing

"Names and short descriptions of the workspace variables a block could use."
workspace_variables(::Nothing) = NamedTuple[]
workspace_variables(workspace::Module) = Base.invokelatest(list_variables, workspace)

function list_variables(workspace)
    found = NamedTuple[]
    for name in names(workspace; all = true)
        name !== :ans && Base.isidentifier(name) && isdefined(workspace, name) || continue
        value = as_number(getglobal(workspace, name))
        value === nothing ||
            push!(found, (; name = string(name), value = short_text(value)))
    end
    return sort!(found; by = shownValue -> shownValue.name)
end

short_text(value::Real) = toml_value(value)
function short_text(value::AbstractVector)
    length(value) <= 6 ? toml_value(value) : "$(length(value))-element vector"
end
short_text(value::AbstractMatrix) = "$(size(value, 1))×$(size(value, 2)) matrix"

"Set a workspace variable. Returns whether it worked."
set_variable(::Nothing, name, value) = true
function set_variable(workspace::Module, name, value)
    try
        Core.eval(workspace, Expr(:(=), Symbol(name), QuoteNode(value)))
        return true
    catch err
        err isa InterruptException && rethrow()
        return false                # such as when the name is a constant or a function
    end
end

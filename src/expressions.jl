# Expressions in settings, such as `2 * pi * f` or `[wn^2, 2 * zeta * wn; 0, 1]`. Like the formulas of a
# `Formula` block they are read by Julia's parser and then worked out here, never run as Julia code.

const Value = Union{Real, AbstractArray{<:Real}}

# Two arrays of equal size, or an array and a number.
function each_pair(f, a, b)
    a isa Real || b isa Real || size(a) == size(b) ||
        throw(ArgumentError(
            "a $(describe_size(size(a))) and a $(describe_size(size(b))) do not fit together"))
    return f.(a, b)
end

function multiply(a, b)
    a isa Real || b isa Real || size(a, 2) == size(b, 1) ||
        throw(ArgumentError(
            "cannot multiply a $(describe_size(size(a))) by a $(describe_size(size(b))); " *
            "use `.*` for element by element"))
    product = a * b
    return product isa AbstractVector || !(a isa AbstractMatrix && b isa AbstractMatrix) ?
           product : size(product) == (1, 1) ? only(product) : product
end

divide(a, b::Real) = a ./ b
function divide(a, b)
    throw(ArgumentError("cannot divide by a vector or matrix; use `./` for element by element"))
end
raise(a::Real, b::Real) = power(a, b)
function raise(a, b)
    throw(ArgumentError("cannot raise a vector or matrix to a power; use `.^` for each element"))
end

const ARRAY_OPERATIONS = Dict{Symbol, Any}(
    :+ => (a, b) -> each_pair(+, a, b), :- => (a, b) -> each_pair(-, a, b),
    :* => multiply, :/ => divide, :^ => raise,
    Symbol(".+") => (a, b) -> each_pair(+, a, b), Symbol(".-") =>
        (a, b) -> each_pair(-, a, b),
    Symbol(".*") => (a, b) -> each_pair(*, a, b), Symbol("./") =>
        (a, b) -> each_pair(/, a, b),
    Symbol(".^") => (a, b) -> each_pair(power, a, b))

"""
Read an expression. Rows of a matrix are separated by `;` and their elements by commas or spaces,
as everywhere in the editor, although Julia itself does not allow both together.
"""
function parse_expression(text::AbstractString)
    parsed = try
        Meta.parse(put_rows_in_julia_form(text); raise = false)
    catch
        throw(ArgumentError("cannot read `$text`"))
    end
    parsed === nothing && throw(ArgumentError("the expression is empty"))
    parsed isa Expr && parsed.head in (:incomplete, :error, :toplevel) &&
        throw(ArgumentError("cannot read `$text`; check brackets and operators"))
    return parsed
end

# `[a, b; c, d]` as `[(a) (b); (c) (d)]`.
function put_rows_in_julia_form(text)
    occursin(';', text) || return text
    result, waiting = IOBuffer(), Tuple{Char, IOBuffer}[]
    out() = isempty(waiting) ? result : last(waiting)[2]
    for char in text
        if char in "(["
            push!(waiting, (char, IOBuffer()))
        elseif char in ")]" && !isempty(waiting)
            open, inside = pop!(waiting)
            body = String(take!(inside))
            if open == '[' && occursin('\0', body)      # it has rows
                rows = map(split(body, '\0')) do row
                    parts = split(row, '\1')
                    length(parts) == 1 ? row : join(("($part)" for part in parts), " ")
                end
                body = join(rows, ";")
            end
            print(out(), open, replace(body, '\0' => ';', '\1' => ','), char)
        elseif !isempty(waiting) && last(waiting)[1] == '[' && char in ";,"
            print(out(), char == ';' ? '\0' : '\1')
        else
            print(out(), char)
        end
    end
    foreach(((char, inside),) -> print(result, char, String(take!(inside))), waiting)     # not closed
    return replace(String(take!(result)), '\0' => ';', '\1' => ',')
end

"The names of variables in an expression. One that cannot be read has none."
function expression_names(text::AbstractString)
    names = Set{String}()
    function visit(node)
        node isa Symbol && push!(names, string(node))
        node isa Expr || return
        foreach(visit, node.head === :call ? node.args[2:end] : node.args)
    end
    try
        visit(parse_expression(text))
    catch err
        err isa ArgumentError || rethrow()
    end
    return names
end

"The value of an expression. `lookup(name)` gives that of a variable, or `NotDefined()`."
function evaluate_expression(text::AbstractString, lookup)
    value = try
        expression_value(parse_expression(text), lookup)
    catch err
        err isa
        Union{MethodError, DimensionMismatch, BoundsError, DomainError, InexactError} ||
            rethrow()
        throw(ArgumentError("cannot work out `$text`; check the sizes and the number of arguments"))
    end
    number = as_number(value)
    number === nothing &&
        throw(ArgumentError("`$text` does not give a number, vector or matrix"))
    # Some settings need a whole number, such as a size or a port.
    return number isa Real && isinteger(number) && abs(number) <= maxintfloat() ? Int(number) : number
end

# Everything is worked out in Float64, as in a `Formula`, because whole numbers would overflow.
in_floats(value) = value
in_floats(value::Real) = Float64(value)
in_floats(value::AbstractArray{<:Real}) = Float64.(value)
in_floats(value::Union{Bool, AbstractArray{Bool}}) = value

function expression_value(node, lookup)
    value(x) = expression_value(x, lookup)
    node isa Real && !(node isa Bool) && return in_floats(node)
    if node isa Symbol
        found = lookup(string(node))
        found isa NotDefined || return in_floats(found)
        haskey(FORMULA_CONSTANTS, node) && return FORMULA_CONSTANTS[node]
        node === :inf && return Inf
        throw(ArgumentError("there is no variable named `$node` in the model or the Julia workspace"))
    end
    node isa Expr || throw(ArgumentError("cannot use `$node` in a setting"))
    arguments = node.args
    if node.head === :call && arguments[1] isa Symbol
        name, values = arguments[1], map(value, arguments[2:end])
        if haskey(ARRAY_OPERATIONS, name) && length(values) >= 2
            return foldl(ARRAY_OPERATIONS[name], values)
        elseif name in (:+, :-) && length(values) == 1
            return name === :- ? -values[1] : values[1]
        elseif haskey(FORMULA_FUNCTIONS, name) && !(name in (:*, :/, :^))
            return FORMULA_FUNCTIONS[name].(values...)      # on each element
        end
        throw(ArgumentError("unknown function `$name`; a setting can use $(quoted_list(
            sort!([string(k) for k in keys(FORMULA_FUNCTIONS) if Base.isidentifier(k)]); limit = 50))"))
    elseif node.head === :ref
        indices = map(value, arguments[2:end])
        all(i -> i isa Real && isinteger(i), indices) ||
            throw(ArgumentError("in `$node`, the element numbers must be whole"))
        return value(arguments[1])[Int.(indices)...]
    elseif node.head === Symbol("'")
        return permutedims(value(arguments[1]))
    elseif node.head in (:vect, :hcat)
        return row_of(map(value, arguments))
    elseif node.head === :vcat
        rows = [x isa Expr && x.head === :row ? row_of(map(value, x.args)) :
                row_of([value(x)])
                for x in arguments]
        allequal(length.(rows)) || throw(ArgumentError("rows must have equal length"))
        return permutedims(reduce(hcat, rows))
    end
    throw(ArgumentError("cannot use `$node` in a setting; only arithmetic and functions are allowed"))
end

function row_of(values)
    all(value -> value isa Real, values) ||
        throw(ArgumentError("the elements of a vector must be single numbers"))
    isempty(values) && throw(ArgumentError("a vector needs at least one number"))
    return [value for value in promote(values...)]
end

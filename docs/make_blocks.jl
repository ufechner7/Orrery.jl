# Writes docs/blocks.md from what the package knows about its blocks. Run it after changing one:
#
#   julia --project=. docs/make_blocks.jl
using Embody
using Embody: LIBRARY, describe_size, inports, outports, toml_value

function block_reference()
    io = IOBuffer()
    println(
        io, """
    # Block reference

    Every block, with its settings as shown in the editor. The name in brackets is the one
    used in model files. For help on using a block in code, type `?Gain` at the Julia prompt.

    Ports are those of a block with its default settings; some settings add or remove ports.

    This page is written by `docs/make_blocks.jl`. Do not edit it by hand.""")
    clean(text) = replace(text, "|" => "\\|", "\n" => " ")
    value(v) = v === nothing ? "automatic" :
               v == () ? "scalar" :
               v == "" ? "blank" :
               v isa AbstractDict ? "none" :
               v isa Function ? "`$(nameof(v))`" :
               v isa AbstractMatrix ?
               "`[" * join((join(row, ", ") for row in eachrow(v)), "; ") * "]`" :
               v isa AbstractString ? "`$v`" :
               "`$(toml_value(v isa Tuple ? collect(v) : v))`"
    ports(list) = isempty(list) ? "none" :
                  join(
        ("`$(port.name)`" * (port.size == () ? "" : " ($(describe_size(port.size)))")
        for port in list),
        ", ")
    for category in unique(type.category for type in LIBRARY)
        println(io, "\n## ", category)
        for type in LIBRARY
            type.category == category || continue
            block = type.build((setting.default for setting in type.settings)...)
            println(io,
                "\n### ",
                type.name,
                "\n\n",
                type.summary,
                ".\n\n",
                type.type == Subsystem ?
                "Its ports are the `Inport` and `Outport` blocks inside, and `enable` or `trigger` if it does not always run." :
                "Inputs: $(ports(inports(block))). Outputs: $(ports(outports(block))).")
            isempty(type.settings) && continue
            println(io, "\n| Setting | Default | Meaning |\n|---|---|---|")
            for setting in type.settings
                choices = isempty(setting.options) ? "" :
                          ". One of " *
                          join(("`$(clean(option))`" for option in setting.options), ", ")
                println(io, "| ", clean(setting.label), " (`", setting.name, "`) | ",
                    clean(value(setting.default)), " | ", clean(setting.help), choices, " |")
            end
        end
    end
    return String(take!(io))
end

abspath(PROGRAM_FILE) == @__FILE__() &&
    write(joinpath(@__DIR__, "blocks.md"), block_reference())

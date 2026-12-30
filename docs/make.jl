# Builds the documentation website in docs/build, from the README, the guide and the help texts:
#
#   julia --project=docs -e "using Pkg; Pkg.develop(path = \".\"); Pkg.instantiate()"      (once)
#   julia --project=docs docs/make.jl
#
# The pages in docs/src are copies, made here. Edit the originals.
using Documenter, Embody

const REPOSITORY = "github.com/aryanptel/Embody.jl"
const ROOT = dirname(@__DIR__)
const SOURCE = joinpath(@__DIR__, "src")

# Where each original goes on the website.
const PAGES = [
    "README.md" => "index.md",
    "docs/guide.md" => "guide.md",
    "docs/guide/gettingStarted.md" => "guide/gettingStarted.md",
    "docs/guide/editor.md" => "guide/editor.md",
    "docs/guide/models.md" => "guide/models.md",
    "docs/guide/simulation.md" => "guide/simulation.md",
    "docs/guide/analysis.md" => "guide/analysis.md",
    "docs/guide/realTime.md" => "guide/realTime.md",
    "docs/guide/cCode.md" => "guide/cCode.md",
    "docs/guide/troubleshooting.md" => "guide/troubleshooting.md",
    "examples/features/README.md" => "examples.md",
    "docs/blocks.md" => "blocks.md",
    "docs/design/001-engine.md" => "design/001-engine.md",
    "docs/design/002-editor.md" => "design/002-editor.md",
    "docs/design/003-c-code.md" => "design/003-c-code.md",
    "docs/design/004-live.md" => "design/004-live.md"
]

lines_of(file) = split(replace(read(joinpath(ROOT, file), String), "\r\n" => "\n"), '\n')

# The name that GitHub gives to a heading in a link, such as `your-first-model`.
function github_name(heading)
    return replace(lowercase(strip(heading)), r"[^\w\- ]" => "", " " => "-")
end

# From GitHub's name of each heading to the one on the website.
function heading_names(file)
    found = Dict{String, String}()
    inCode = false
    for line in lines_of(file)
        startswith(strip(line), "```") && (inCode = !inCode)
        heading = match(r"^#+ (.*)$", line)
        (inCode || heading === nothing) && continue
        found[github_name(heading[1])] = Documenter.slugify(heading[1])
    end
    return found
end

# Links between the pages stay on the website, and links to other files go to GitHub.
function website_link(target, file)
    occursin("://", target) && return target
    path, name = occursin('#', target) ? split(target, '#'; limit = 2) : (target, "")
    full = isempty(path) ? file :
           replace(normpath(joinpath(dirname(file), path)), '\\' => '/')
    ispath(joinpath(ROOT, full)) || error("$file links to $target, which does not exist")
    page = findfirst(entry -> entry.first == full, PAGES)
    # Pictures are copied to the website.
    isPicture = startswith(full, "docs/images/")
    page === nothing && !isPicture && return "https://$REPOSITORY/blob/main/$full"
    here = PAGES[findfirst(entry -> entry.first == file, PAGES)].second
    there = isPicture ? replace(full, "docs/" => "") : PAGES[page].second
    link = here == there ? "" :
           replace(relpath(there, isempty(dirname(here)) ? "." : dirname(here)), '\\' =>
        '/')
    isempty(name) && return link
    names = heading_names(full)
    haskey(names, name) || error("$file links to $target, but there is no such heading")
    return "$link#$(names[name])"
end

# Before Julia 1.14, Markdown takes the `_` in names such as 01_first_model.jl for emphasis, unlike GitHub.
# Code and the targets of links stay as they are.
function escape_underscores(line)
    return replace(line,
        r"(`+).*?\1|\]\([^)]*\)|(?<=[^\W_])_(?=[^\W_])" =>
            found -> found == "_" ? "\\_" : found)
end

function copy_page(file, page)
    inCode = false
    lines = map(lines_of(file)) do line
        startswith(strip(line), "```") && (inCode = !inCode)
        inCode && return line
        # GitHub shows a player for the video, and the website needs a link.
        startswith(line, "https://github.com/user-attachments/") &&
            return "[Watch the video]($line)"
        # Without the colon, Julia aligns the columns of a table to the right.
        occursin(r"^\|(-+\|)+$", line) && return replace(line, "|-" => "|:-")
        linked = replace(line,
            r"\]\(([^)\s]+)\)" =>
                found -> "](" * website_link(found[3:(end - 1)], file) * ")")
        return escape_underscores(linked)
    end
    path = joinpath(SOURCE, page)
    mkpath(dirname(path))
    write(path, "```@meta\nEditURL = \"https://$REPOSITORY/blob/main/$file\"\n```\n\n", join(lines, '\n'))
end

cp(joinpath(@__DIR__, "images"), joinpath(mkpath(SOURCE), "images"); force = true)
foreach(entry -> copy_page(entry...), PAGES)
write(
    joinpath(SOURCE, "reference.md"), """
  # Functions and types

  The help text of every public name. At the Julia prompt, type `?` and the name for the same text.

  ```@index
  ```

  ```@autodocs
  Modules = [Embody]
  Private = false
  ```

  MATLAB and Simulink are registered trademarks of The MathWorks, Inc.
  """)

makedocs(;
    sitename = "Embody",
    modules = [Embody],
    checkdocs = :exports,
    repo = Remotes.GitHub("aryanptel", "Embody.jl"),
    format = Documenter.HTML(;
        canonical = "https://aryanptel.github.io/Embody.jl",
        size_threshold_warn = 300 * 1024,        # the reference is one long page
        size_threshold = 500 * 1024,
        prettyurls = get(ENV, "CI", "false") == "true"),
    pages = [
        "Home" => "index.md",
        "User guide" => [
            "Overview" => "guide.md",
            "Getting started" => "guide/gettingStarted.md",
            "The editor" => "guide/editor.md",
            "Building models" => "guide/models.md",
            "Running simulations" => "guide/simulation.md",
            "Analysis and control design" => "guide/analysis.md",
            "Real time and links" => "guide/realTime.md",
            "C code" => "guide/cCode.md",
            "Troubleshooting" => "guide/troubleshooting.md"],
        "Examples" => "examples.md",
        "Block reference" => "blocks.md",
        "Functions and types" => "reference.md",
        "Design notes" =>
            ["design/001-engine.md", "design/002-editor.md", "design/003-c-code.md",
                "design/004-live.md"]
    ])

# On GitHub only: puts the website in the branch `gh-pages`.
deploydocs(; repo = "$REPOSITORY.git", devbranch = "main")

# Tests the page of the editor in a real browser, with the mouse and keyboard:
#
#   npm install --no-save playwright-core@1        (once)
#   julia --project test/page/run.jl
#
# It uses the installed Chrome, or the browser in the environment variable BROWSER_PATH.
using Embody

const MODEL = """
format_version = 1
name = "wires"

[[blocks]]
name = "u"
type = "Constant"

[[blocks]]
name = "e"
type = "Sum"
signs = "+-"

[[blocks]]
name = "x"
type = "Integrator"

[[blocks]]
name = "view"
type = "Scope"

[[blocks]]
name = "below"
type = "Scope"

[[connections]]
from = "u.out"
to = "e.in1"

[[connections]]
from = "e.out"
to = "x.in"

[[connections]]
from = "x.out"
to = "e.in2"

[[connections]]
from = "x.out"
to = "view.in"

[[connections]]
from = "x.out"
to = "below.in"

[layout.u]
x = 100
y = 100

[layout.e]
x = 220
y = 200

[layout.x]
x = 360
y = 200

[layout.view]
x = 540
y = 100

[layout.below]
x = 540
y = 300
"""

path = joinpath(mktempdir(), "wires.toml")
write(path, MODEL)
session = Embody.start_editor(path)
try
    run(`node $(joinpath(@__DIR__, "wires.mjs")) $(Embody.editor_url(session)) $path`)
    # Julia reads what the page saved, and keeps the paths of the wires.
    model = load_model(path)
    simulate(model; stop = 1)
    copyPath = joinpath(mktempdir(), "copy.toml")
    save_model(copyPath, model)
    lines(file) = filter(startswith("bends"), readlines(file))
    isempty(lines(path)) && error("the page saved no `bends`")
    lines(copyPath) == lines(path) || error("`save_model` lost the paths of the wires")
finally
    close(session)
end
println("The page of the editor works.")

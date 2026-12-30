# Use one model file in several places, each time with its own values.

using Embody

# The file: a filter whose time constant is the variable `tau`.
folder = mktempdir()
file = joinpath(folder, "lag.toml")
write(file, """
format_version = 1
name = "lag"

[variables]
tau = 1.0

[[blocks]]
name = "u"
type = "Inport"

[[blocks]]
name = "rate"
type = "Formula"
expression = "(u - x) / tau"
inputs = "u, x, tau"

[[blocks]]
name = "time_constant"
type = "Constant"
value = { param = "tau" }

[[blocks]]
name = "x"
type = "Integrator"

[[blocks]]
name = "y"
type = "Outport"

[[connections]]
from = "u.out"
to = "rate.u"

[[connections]]
from = "x.out"
to = "rate.x"

[[connections]]
from = "time_constant.out"
to = "rate.tau"

[[connections]]
from = "rate.out"
to = "x.in"

[[connections]]
from = "x.out"
to = "y.in"
""")

model = Model("two_lags")
add!(model, "step", Step(; time = 0))
add!(model, "fast", ModelReference(file; variables = (tau = 0.5,)))
add!(model, "slow", ModelReference(file; variables = (tau = 2,)))
add!(model, "a", Outport())
add!(model, "b", Outport())
connect!(model, "step.out" => "fast.u")
connect!(model, "step.out" => "slow.u")
connect!(model, "fast.y" => "a.in")
connect!(model, "slow.y" => "b.in")

out = simulate(model; stop = 2)
println("Fast one after 2 s:   ", round(out["a"][end]; digits = 3),
    "   (expected: ", round(1 - exp(-4); digits = 3), ")")
println("Slow one after 2 s:   ", round(out["b"][end]; digits = 3),
    "   (expected: ", round(1 - exp(-1); digits = 3), ")")

# A change to the file reaches every model that uses it, the next time that model is built or loaded.
isinteractive() && plot_signals(out, "a", "b")

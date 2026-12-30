# Calculations in the settings of a model file, and a body that falls through the real atmosphere.
using Embody

file = joinpath(mktempdir(), "fall.toml")
write(file, """
format_version = 1
name = "A falling body"

[simulation]
stop = 120

[variables]
mass = 80
area = 0.7
drag = 1.0

[[blocks]]
name = "speed"
type = "Integrator"

[[blocks]]
name = "altitude"
type = "Integrator"
x0 = 12000

[[blocks]]
name = "down"
type = "Gain"
k = -1

[[blocks]]
name = "air"
type = "Atmosphere"

[[blocks]]
name = "gravity"
type = "Gravity"
model = "inverse_square"

[[blocks]]
name = "square"
type = "Product"
operations = "***"

[[blocks]]
name = "drag"
type = "Gain"
k = { expr = "0.5 * drag * area / mass" }

[[blocks]]
name = "net"
type = "Sum"
signs = "+-"
""")
model = load_model(file)
connect!(model, "gravity.g" => "net.in1")
connect!(model, "drag.out" => "net.in2")
connect!(model, "net.out" => "speed.in")
connect!(model, "speed.out" => "down.in")
connect!(model, "down.out" => "altitude.in")
connect!(model, "altitude.out" => "air.altitude")
connect!(model, "altitude.out" => "gravity.altitude")
connect!(model, "air.density" => "square.in1")
connect!(model, "speed.out" => "square.in2")
connect!(model, "speed.out" => "square.in3")
connect!(model, "square.out" => "drag.in")

out = simulate(model; stop = 120)
fastest_mps = maximum(out["speed"])
println("Fastest: ", round(fastest_mps; digits = 1), " m/s, at ",
    round(Int, out["altitude"][argmax(out["speed"])]), " m")
println("After two minutes, in thicker air: ", round(out["speed"][end]; digits = 1), " m/s")

isinteractive() && plot_signals(out, "speed", "altitude")

# Stop a run, save where it was, and go on later as if it had never stopped.
using Embody

model = Model("tank")
add!(model, "inflow", Noise(0.2, 0.5; mean = 1.0))
add!(model, "net", Sum("+-"))
add!(model, "level", Integrator())
add!(model, "outflow", Gain(0.25))
connect!(model, "inflow.out" => "net.in1")
connect!(model, "outflow.out" => "net.in2")
connect!(model, "net.out" => "level.in")
connect!(model, "level.out" => "outflow.in")

firstPart = simulate(model; stop = 10)
file = joinpath(mktempdir(), "tank_at_10s.toml")
save_state(file, firstPart)

# Another day:
secondPart = simulate(model; from = load_state(file), stop = 30)
joined = vcat(firstPart, secondPart)
atOnce = simulate(model; stop = 30)

println("Level after 30 s, in two parts: ", round(joined["level"][end]; digits = 6))
println("Level after 30 s, in one run:   ", round(atOnce["level"][end]; digits = 6))

isinteractive() && plot_signals(joined, "level")

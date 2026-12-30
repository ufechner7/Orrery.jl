# Drive a model with data, such as a recorded flight.

using Embody

model = Model("aircraft")
add!(model, "elevator", Inport())
add!(model, "gust", Inport())
add!(model, "sum", Sum("++"))
add!(model, "aircraft", TransferFunction([-8, -10], [1, 3, 9]))
add!(model, "pitch_rate", Outport())
connect!(model, "elevator.out" => "sum.in1")
connect!(model, "gust.out" => "sum.in2")
connect!(model, "sum.out" => "aircraft.in")
connect!(model, "aircraft.out" => "pitch_rate.in")

# By name: a table of times and values, a function of time, or a constant.
t = 0:0.02:10
elevator_rad = [2 <= x < 4 ? -0.02 : 0.0 for x in t]
out = simulate(model; stop = 10, inputs = [
    "elevator" => (t, elevator_rad), "gust" => t -> 0.002 * sin(3t)])
println("Pitch rate with the gust:   ", round(minimum(out["pitch_rate"]); digits = 4),
    " to ", round(maximum(out["pitch_rate"]); digits = 4), " rad/s")

# Or one matrix, as read from a CSV file: time first, then the inputs in the order of their blocks.
table = [t elevator_rad zeros(length(t))]
calm = simulate(model; stop = 10, inputs = table, interpolate = false)          # held until the next time
println("Highest without the gust:   ", round(maximum(calm["pitch_rate"]); digits = 4), " rad/s")

isinteractive() &&
    plot_signals(["with gust" => out, "calm" => calm], "pitch_rate", "elevator"; layout = "separate")

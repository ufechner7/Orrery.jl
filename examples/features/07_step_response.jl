# Step response of a linear model, and what it says about a design.
#
# A roll angle loop: command -> controller -> aircraft -> back

using SimulationLink

function roll_loop(gain)
    model = Model("roll")
    add!(model, "command", Inport())
    add!(model, "error", Sum("+-"))
    add!(model, "gain", Gain(gain))
    add!(model, "aircraft", TransferFunction([5], [1, 2, 0]))       # 5 / (s (s + 2))
    add!(model, "roll", Outport())
    connect!(model, "command.out" => "error.in1")
    connect!(model, "aircraft.out" => "error.in2")
    connect!(model, "error.out" => "gain.in")
    connect!(model, "gain.out" => "aircraft.in")
    return connect!(model, "aircraft.out" => "roll.in")
end

println("Gain   Rise time (s)   Settling time (s)   Overshoot (%)")
println("────   ─────────────   ─────────────────   ─────────────")
for gain in (0.2, 0.5, 2.0)
    info = step_info(linearise(roll_loop(gain)))
    println(rpad(gain, 4), lpad(round(info.rise_time; digits = 2), 16),
        lpad(round(info.settling_time; digits = 2), 20),
        lpad(round(info.overshoot; digits = 1), 16))
end

# The curve itself, as numbers:
model = roll_loop(0.5)
response = step_response(linearise(model); stop = 5)
println(
    "\nHighest point with gain 0.5:   ", round(maximum(response.response); digits = 3), " at ",
    round(response.time[argmax(response.response[:, 1, 1])]; digits = 2), " s")

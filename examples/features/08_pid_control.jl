# A PID controller with a limited output, which does not wind up.
#
# A heater can give only 0 to 100 W, so a large step in the target keeps it at the limit for a while.

using SimulationLink

function heater(; anti_windup)
    model = Model("heater")
    add!(model, "target", Step(; time = 0, after = 60))
    add!(model, "error", Sum("+-"))
    # The PID knows its own limits. Without that, its integral keeps growing while the heater is at its limit.
    add!(model, "pid", anti_windup ? PID(4, 0.8, 0; lower = 0, upper = 100) :
                       PID(4, 0.8, 0))
    add!(model, "limit", Saturation(0, 100))
    add!(model, "oven", TransferFunction([1], [20, 1]))
    add!(model, "temperature", Outport())
    connect!(model, "target.out" => "error.in1")
    connect!(model, "oven.out" => "error.in2")
    connect!(model, "error.out" => "pid.in")
    connect!(model, "pid.out" => "limit.in")
    connect!(model, "limit.out" => "oven.in")
    return connect!(model, "oven.out" => "temperature.in")
end

model = heater(; anti_windup = true)
good, bad = simulate(model; stop = 120),
simulate(heater(; anti_windup = false); stop = 120)
println("Highest temperature (target: 60)\n")
println("  PID that knows its limits: ", round(maximum(good["temperature"]); digits = 1))
println("  PID that does not:         ", round(maximum(bad["temperature"]); digits = 1))

isinteractive() && plot_signals(["knows its limits" => good, "does not" => bad],
    "temperature", "limit.out"; layout = "separate")

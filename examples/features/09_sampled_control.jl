# A digital controller with two sample times, controlling a continuous motor.
#
# The controller runs every 10 ms. Its target passes a filter that runs every 50 ms.

using Embody

model = Model("digital")
add!(model, "target", Step(; time = 0.2, after = 100))
add!(model, "smooth", LowPassFilter(15, 0.05))              # cut-off in rad/s, period in seconds
add!(model, "sensor", ZeroOrderHold(0.01))                  # reads the speed every 10 ms
add!(model, "error", Sum("+-"))
add!(model, "pid", PID(0.4, 4, 0; period = 0.01, lower = -24, upper = 24))
add!(model, "motor", TransferFunction([10], [0.1, 1]))
add!(model, "speed", Outport())
connect!(model, "target.out" => "smooth.in")
connect!(model, "smooth.out" => "error.in1")
connect!(model, "motor.out" => "sensor.in")
connect!(model, "sensor.out" => "error.in2")
connect!(model, "error.out" => "pid.in")
connect!(model, "pid.out" => "motor.in")
connect!(model, "motor.out" => "speed.in")

out = simulate(model; stop = 2)
changes(name) = count(!iszero, diff(out[name]))
println("Final speed:                ", round(out["speed"][end]; digits = 2), "   (target: 100)")
println("Changes of the PID output:  ", changes("pid.out"), " in 2 s")
println("Changes of the filter:      ", changes("smooth.out"), " in 2 s")

isinteractive() && plot_signals(out, "speed", "smooth.out", "pid.out"; layout = "separate")

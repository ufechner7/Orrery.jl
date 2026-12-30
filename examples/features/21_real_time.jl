# Run a model in step with the clock, and exchange data with another program over the network.
# Here the "other program" is a second model: a controller that knows the tank only by its messages.
using Embody

tank = Model("tank")
add!(tank, "valve", UDPReceive(5010; period = 0.05))
add!(tank, "level", LowPassFilter(0.5))
add!(tank, "sensor", UDPSend("127.0.0.1", 5011; period = 0.05))
connect!(tank, "valve.out" => "level.in")
connect!(tank, "level.out" => "sensor.in")

controller = Model("controller")
add!(controller, "target", Constant(1.0))
add!(controller, "level", UDPReceive(5011; period = 0.05))
add!(controller, "error", Sum("+-"))
add!(controller, "pi", PID(4, 3; period = 0.05))
add!(controller, "valve", UDPSend("127.0.0.1", 5010; period = 0.05))
connect!(controller, "target.out" => "error.in1")
connect!(controller, "level.out" => "error.in2")
connect!(controller, "error.out" => "pi.in")
connect!(controller, "pi.out" => "valve.in")

began_s = time()
other = @async simulate(controller; stop = 5, pace = 1)
out = simulate(tank; stop = 5, pace = 1)
wait(other)

println("5 s of the model took ", round(time() - began_s; digits = 1), " s")
println("The controller brought the level to ", round(out["level"][end]; digits = 2))

isinteractive() && plot_signals(out, "level", "valve")

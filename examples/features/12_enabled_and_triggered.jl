# Subsystems that run only some of the time.
#
# - "hold" is enabled: it adds up its input only while the signal `on` is above 0.
# - "snapshot" is triggered: it copies its input once, each time `on` rises above 0.

using Embody

adder = Model("adder")
add!(adder, "u", Inport());
add!(adder, "x", Integrator());
add!(adder, "y", Outport())
connect!(adder, "u.out" => "x.in");
connect!(adder, "x.out" => "y.in")

copier = Model("copier")
add!(copier, "u", Inport());
add!(copier, "y", Outport())
connect!(copier, "u.out" => "y.in")

model = Model("switched")
add!(model, "one", Constant(1))
add!(model, "time", Clock())
add!(model, "on", Sine(; frequency = pi, phase = -pi / 2))  # above 0 from 0.5 to 1.5 s, 2.5 to 3.5 s, ...
add!(model, "hold", adder; runs = "enabled")                # also: states = "reset", outputs = "reset"
add!(model, "snapshot", copier; runs = "rising")            # also: "falling", "either"
add!(model, "total", Outport())
add!(model, "last_start", Outport())
connect!(model, "one.out" => "hold.u")
connect!(model, "on.out" => "hold.enable")
connect!(model, "time.out" => "snapshot.u")
connect!(model, "on.out" => "snapshot.trigger")
connect!(model, "hold.y" => "total.in")
connect!(model, "snapshot.y" => "last_start.in")

out = simulate(model; stop = 4)
println("Time that it was on:   ", round(out["total"][end]; digits = 3), " s of 4 s")
println("Last switched on at:   ", round(out["last_start"][end]; digits = 3), " s")

isinteractive() && plot_signals(out, "on.out", "total", "last_start"; layout = "separate")

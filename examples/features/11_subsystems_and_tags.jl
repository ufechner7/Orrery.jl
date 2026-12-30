# Keep a large diagram readable: subsystems, and Goto and From blocks instead of long wires.

using Embody

# A model with Inport and Outport blocks can be used as one block in another.
controller = Model("controller")
add!(controller, "error", Inport())
add!(controller, "pi", PID(2, 1))
add!(controller, "command", Outport())
connect!(controller, "error.out" => "pi.in")
connect!(controller, "pi.out" => "command.in")

model = Model("loop")
add!(model, "target", Step(; time = 1))
add!(model, "error", Sum("+-"))
add!(model, "controller", controller)                       # ports controller.error and controller.command
add!(model, "plant", TransferFunction([1], [1, 1]))
add!(model, "send", Goto("measured"))                       # the feedback has no wire
add!(model, "receive", From("measured"))
add!(model, "y", Outport())
connect!(model, "target.out" => "error.in1")
connect!(model, "receive.out" => "error.in2")
connect!(model, "error.out" => "controller.error")
connect!(model, "controller.command" => "plant.in")
connect!(model, "plant.out" => "send.in")
connect!(model, "plant.out" => "y.in")

out = simulate(model; stop = 10)
display(model)
println("\nFinal value:         ", round(out["y"][end]; digits = 3), "   (target: 1)")
println("controller/pi.out:   ",
    round(out["controller/pi.out"][end]; digits = 3))
println("Order of the run:    ", join(execution_order(model), ", "))

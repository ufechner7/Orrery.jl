# Linearise: a linear model x' = A x + B u, y = C x + D u, close to an operating point.
#
# The pendulum here is not linear: angle'' = -(g / l) sin(angle) - 0.5 angle' + torque

using Embody

model = Model("pendulum")
add!(model, "torque", Inport())
add!(model, "acceleration", Formula("-9.81 * sin(a) - 0.5 * w + u"; inputs = "a, w, u"))
add!(model, "rate", Integrator())
add!(model, "angle", Integrator())
add!(model, "y", Outport())
connect!(model, "angle.out" => "acceleration.a")
connect!(model, "rate.out" => "acceleration.w")
connect!(model, "torque.out" => "acceleration.u")
connect!(model, "acceleration.out" => "rate.in")
connect!(model, "rate.out" => "angle.in")
connect!(model, "angle.out" => "y.in")

function at_angle(angle_rad)
    spec = operspec(model)
    spec.outputs["y"].y = angle_rad
    spec.outputs["y"].known = true
    return linearise(model, findop(model, spec))                # from every Inport to every Outport
end

hanging, upright = at_angle(0), at_angle(pi)
println("The pendulum hanging down\n")
display(hanging)
println("\nThe pendulum standing up\n")
display(upright)

# Choose other points with linear analysis points, here from the torque to the rate:
toRate = linearise(model, [linio("torque", "input"), linio("rate", "output")])
println("\nFrom the torque to the rate, C = ", toRate.C)

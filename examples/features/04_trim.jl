# Trim: find the inputs that hold a steady state.
#
# An aircraft in level flight: mass * dV/dt = thrust - drag, with drag = 0.5 rho V^2 S CD.
# Which thrust holds 60 m/s?

using Embody

function aircraft()
    model = Model("aircraft")
    add!(model, "thrust", Inport())
    add!(model, "acceleration", Formula("(T - 0.5 * 1.225 * V^2 * 16 * 0.03) / 1200"; inputs = "T, V"))
    add!(model, "V", Integrator(50))
    add!(model, "speed", Outport())
    connect!(model, "thrust.out" => "acceleration.T")
    connect!(model, "V.out" => "acceleration.V")
    connect!(model, "acceleration.out" => "V.in")
    return connect!(model, "V.out" => "speed.in")
end
model = aircraft()

spec = operspec(model)
spec.outputs["speed"].y = 60
spec.outputs["speed"].known = true                      # this is what we want
spec.inputs["thrust"].min = 0                           # and this may be chosen, from 0 to 3000 N
spec.inputs["thrust"].max = 3000
trimPoint = findop(model, spec)
display(trimPoint)

thrustByHand_n = 0.5 * 1.225 * 60^2 * 16 * 0.03
println("\nThrust found:       ", round(trimPoint["thrust"]; digits = 1), " N")
println("Thrust by hand:     ", round(thrustByHand_n; digits = 1), " N")

# Start a run there: the speed does not change.
out = simulate(model; stop = 60, from = trimPoint)
println("Speed after 60 s:   ", round(out["speed"][end]; digits = 6), " m/s")

# For a whole aircraft, see ../aircraft_trim.jl and ../six_dof_aircraft.jl

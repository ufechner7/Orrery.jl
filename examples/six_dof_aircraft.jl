# A complete aircraft with six degrees of freedom: trim it, linearise it, look at its
# stability, and fly it.
#
# The model is built only from basic blocks and wires. See the diagrams with
# `open_editor("examples/six_dof_aircraft.toml")`, and double-click a subsystem to go inside.
#
# - Units are SI, and angles are in radians.
# - Body axes point forward, right and down. The Earth is flat, with axes north, east and down.
# - The attitude is bank, pitch and heading angles, so the model fails when pointing straight up or down.
# - Air density is constant, at its sea level value, and there is no wind.
# - Positive elevator is trailing edge down (nose down). Positive aileron rolls right. Positive rudder
#   yaws left.
#
# The aircraft is the Navion, a light aircraft, at 53.64 m/s. Its data are those of examples 8.1 and
# 9.1 in the lectures of E. G. Tulapurkara, Flight Dynamics II, IIT Madras (NPTEL). The effects
# of the controls are not given there, and are only typical values.

using Embody

file = joinpath(@__DIR__, "six_dof_aircraft.toml")

# What is common to both trims below: a speed, no sideslip, and a constant altitude.
function steady_flight(speed_mps)
    spec = operspec(file)
    for name in ("north_state", "east_state")               # it may move over the ground
        spec.states["aircraft/navigation/$name"].steady = false
        spec.states["aircraft/navigation/$name"].known = true
    end
    spec.states["aircraft/navigation/altitude_state"].known = true
    spec.outputs["speed"].y = speed_mps
    spec.outputs["speed"].known = true
    spec.outputs["beta"].y = 0
    spec.outputs["beta"].known = true
    spec.inputs["throttle"].min = 0
    spec.inputs["throttle"].max = 1
    return spec
end

# ---- Trim: straight and level ----

spec = steady_flight(53.64)
spec.states["aircraft/attitude/angle_state"].known = [false, false, true]       # the heading
level = findop(file, spec)
display(level)

# ---- Trim: a level turn, banked 30 degrees ----

spec = steady_flight(53.64)
angles = spec.states["aircraft/attitude/angle_state"]
angles.x = [deg2rad(30), 0, 0]
angles.known = [true, false, true]
angles.steady = [true, true, false]                         # the heading keeps changing
turn = findop(file, spec)
turning_radps = turn["body_rates"][3] / (cos(turn["bank"]) * cos(turn["pitch"]))
println("\nIn the turn, the heading changes by ",
    round(rad2deg(turning_radps); digits = 2), " degrees per second")

# ---- Linearise, and look at the stability ----

function modes(system)
    println("Pole                  Time constant (s)   Period (s)   Damping")
    println("───────────────────   ─────────────────   ──────────   ───────")
    for eigenvalue in sort(system.poles; by = abs)
        imag(eigenvalue) < 0 && continue                             # one of each pair
        short(v) = string(round(v; sigdigits = 3))
        single = imag(eigenvalue) == 0
        pole = single ? short(real(eigenvalue)) :
               "$(short(real(eigenvalue))) ± $(short(imag(eigenvalue)))i"
        println(rpad(pole, 19), lpad(single ? short(-1 / real(eigenvalue)) : "", 20),
            lpad(single ? "" : short(2pi / imag(eigenvalue)), 13),
            lpad(single ? "" : short(-real(eigenvalue) / abs(eigenvalue)), 10))
    end
end

system = linearise(file, level)                                # between the points marked in the model
println("\nStraight and level: spiral, phugoid, Dutch roll, short period and roll\n")
modes(system)
println("\nIn the turn\n")
modes(linearise(file, turn))

bode = frequency_response(system)
elevator, pitch = findfirst(==("elevator.out"), system.inputs),
findfirst(==("aircraft.pitch"), system.outputs)
peak = argmax(bode.magnitude[:, pitch, elevator])
println("\nThe pitch angle reacts most to the elevator at ",
    round(bode.frequency[peak]; digits = 3), " rad/s, the phugoid")

# ---- Fly it: aileron one way and back, from level flight ----

t = 0:0.02:20
u = [
     level["throttle"] .+ 0 .* t level["elevator"] .+ 0 .* t [1 <= x < 1.5 ? 0.05 :
                                                              1.5 <= x < 2 ? -0.05 : 0.0
                                                              for x in t] 0 .* t]
out = simulate(file; inputs = [t u], from = level, stop = 20)
println("\nAfter the aileron moves, the largest bank angle is ",
    round(rad2deg(maximum(abs, out["bank"])); digits = 1), " degrees")
save_csv(joinpath(tempdir(), "six_dof_aircraft.csv"), out,
    ["speed.in", "bank.in", "pitch.in", "heading.in", "altitude.in"])

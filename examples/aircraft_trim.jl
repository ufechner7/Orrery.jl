# Trim, linearise and fly the aircraft harness from a script, as with Simulink® models.
#
# The harness has Inport blocks for what goes into the aircraft, Outport blocks for what
# comes out, and linear analysis points marked on three of its wires. Open it with
# `open_editor("examples/aircraft_trim_harness.toml")`. The aircraft is a made-up light one, and only moves up,
# down and forwards. Angles are in radians.

using SimulationLink

harness = joinpath(@__DIR__, "aircraft_trim_harness.toml")
parameters = (mass = 1200,)                         # replaces the value in the file

# ---- Trim: level flight at 60 m/s ----

spec = operspec(harness; parameters)
spec.states["aircraft/altitude"].known = true       # stay at the 1000 m in the model
spec.states["aircraft/speed"].x = 60                # a good first guess
spec.outputs["speed"].y = 60
spec.outputs["speed"].known = true
spec.outputs["alpha"].max = 0.2                     # well before a stall
spec.inputs["throttle"].min = 0
spec.inputs["throttle"].max = 1
spec.inputs["elevator"].min = -0.4
spec.inputs["elevator"].max = 0.4

trimPoint = findop(harness, spec; parameters)
display(trimPoint)

# ---- Linearise there, between the marked points ----

system = linearise(harness, trimPoint; parameters)
println()
display(system)

# Or choose the points here:
shortPeriod = linearise(
    harness, [linio("elevator", "input"), linio("aircraft/pitch_rate", "output")],
    trimPoint; parameters)

# ---- Fly it: a pulse on the elevator, starting from trim ----

t = 0:0.02:20
elevator_rad = [trimPoint["elevator"] + (1 <= x < 2 ? -0.01 : 0.0) for x in t]
throttle = fill(trimPoint["throttle"], length(t))
out = simulate(
    harness; inputs = [t elevator_rad throttle], from = trimPoint, stop = 20, parameters)

println("\nSpeed during the run:   ", round(minimum(out["speed"]); digits = 2),
    " to ", round(maximum(out["speed"]); digits = 2), " m/s")
save_csv(joinpath(tempdir(), "aircraft_trim.csv"), out, [
    "speed.in", "pitch.in", "altitude.in"])

# Bode: the frequency response of a loop, and its gain and phase margins.
#
# A PI controller, an elevator actuator, and the pitch rate response of an aircraft, in series.
# Between "error" and "pitch_rate" this is the open loop.

using Embody

model = Model("pitch_rate_loop")
add!(model, "error", Inport())
add!(model, "controller", PID(1.2, 3))
add!(model, "actuator", TransferFunction([20], [1, 20]))
add!(model, "aircraft", TransferFunction([4, 6], [1, 3, 9]))
add!(model, "pitch_rate", Outport())
connect!(model, "error.out" => "controller.in")
connect!(model, "controller.out" => "actuator.in")
connect!(model, "actuator.out" => "aircraft.in")
connect!(model, "aircraft.out" => "pitch_rate.in")

response = frequency_response(linearise(model))                    # it chooses the frequencies by itself
frequency_radps, magnitude_db, phase_deg = response.frequency,
response.magnitude[:, 1, 1], response.phase[:, 1, 1]

# Where a falling curve crosses a level, on a straight line between the points.
function crossing(values, level, other)
    k = findfirst(i -> values[i] >= level > values[i + 1], 1:(length(values) - 1))
    k === nothing && return (NaN, NaN)
    share = (values[k] - level) / (values[k] - values[k + 1])
    return frequency_radps[k] + share * (frequency_radps[k + 1] - frequency_radps[k]),
    other[k] + share * (other[k + 1] - other[k])
end
gainCrossover_radps, phaseThere_deg = crossing(magnitude_db, 0, phase_deg)
phaseMargin_deg = 180 + phaseThere_deg
phaseCrossover_radps, magnitudeThere_db = crossing(phase_deg, -180, magnitude_db)
gainMargin_db = -magnitudeThere_db

println("Frequency (rad/s)   Magnitude (dB)   Phase (degrees)")
println("─────────────────   ──────────────   ───────────────")
for k in round.(Int, range(1, length(frequency_radps); length = 9))
    println(
        lpad(round(frequency_radps[k]; sigdigits = 3), 17), lpad(round(magnitude_db[k]; digits = 1), 17),
        lpad(round(phase_deg[k]; digits = 1), 18))
end
println("\nPhase margin:   ", round(phaseMargin_deg; digits = 1),
    " degrees at ", round(gainCrossover_radps; digits = 2), " rad/s")
println("Gain margin:    ",
    isnan(gainMargin_db) ? "without limit: the phase never reaches -180 degrees" :
    "$(round(gainMargin_db; digits = 1)) dB")

# To see the curves:
# - in the editor, press Trim / linearise, linearise, and choose the Bode plot
# - or with the package Plots, which must be installed separately:
#     using Plots
#     plot(plot(frequency_radps, magnitude_db; ylabel = "dB"), plot(frequency_radps, phase_deg; ylabel = "degrees"); layout = (2, 1), xscale = :log10, legend = false)

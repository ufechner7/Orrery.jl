# Name signals, plot them, measure them, and compare two runs.

using SimulationLink

function spring(damping)
    model = Model("spring")
    add!(model, "force", Step(; time = 1, after = 4))
    add!(model, "mass", TransferFunction([1], [1, damping, 4]))
    add!(model, "view", Scope())
    connect!(model, "force.out" => "mass.in")
    connect!(model, "mass.out" => "view.in")
    return name_signal!(model, "mass.out", "position")
end

model = spring(0.4)
light, heavy = simulate(model; stop = 20), simulate(spring(1.6); stop = 20)

info = step_info(light, "position"; from = 1)           # one value is info.overshoot
display(info)
println()

display(signal_statistics(light, "position"; from = 1))
println()

frequencies = spectrum(light, "position"; from = 1)
strongest_hz = frequencies.frequency[argmax(frequencies.amplitude[2:end]) + 1]
println("Swings at:           ", round(strongest_hz; digits = 2), " Hz   (natural frequency: 2 rad/s = 0.32 Hz)")

difference = compare_results(light, heavy, "position")
println("Effect of damping:   ", round(difference.largest; digits = 2),
    " at most, at ", round(difference.at; digits = 1), " s")
println("Position at 2.5 s:   ", round(signal_at(light, "position", 2.5); digits = 3))

even = resample_signals(light, 0.1)                     # evenly spaced, for other tools
println("Evenly spaced:       ", length(even.time),
    " points, from ", length(light.time), " solver steps")

isinteractive() &&
    plot_signals(["light damping" => light, "more damping" => heavy], "position")

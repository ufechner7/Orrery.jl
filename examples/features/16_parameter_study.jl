# Run a model file many times with different values. The file itself is not changed.

using Embody

file = joinpath(@__DIR__, "..", "motor_speed.toml")     # has the variables Kp and Ki

println("Kp   Rise time (s)   Overshoot (%)")
println("──   ─────────────   ─────────────")
study = map([1, 2, 4, 8]) do Kp
    out = simulate(file; parameters = (; Kp), stop = 5)
    info = step_info(out, "motor.out"; from = 0.5)
    println(lpad(Kp, 2), lpad(round(info.rise_time; digits = 3), 16),
        lpad(round(info.overshoot; digits = 1), 16))
    "Kp = $Kp" => out
end

isinteractive() && plot_signals(study, "motor.out")

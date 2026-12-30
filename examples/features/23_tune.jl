# Tune the gains of a sampled motor controller to meet goals. The model file is not changed.
#
# This needs two more packages, once:
#   using Pkg; Pkg.add(["NOMAD", "RobustAndOptimalControl"])

using Embody, NOMAD, RobustAndOptimalControl

file = joinpath(@__DIR__, "..", "digital_motor_control.toml")     # has the variables Kp and Ki

# The target goes from 0 to 100 rad/s at 0.1 s.
result = tune(file, ["Kp" => (0.01, 100), "Ki" => (0.01, 100)];
    goals = [SettlingTime("motor.speed"; max = 0.3, from = 0.1, final = 100),
        Overshoot("motor.speed"; max = 5, from = 0.1, final = 100)],
    hard = [DiskMargin("controller.voltage"; min = 1.0)],
    stop = 0.95)                      # the load changes at 1 s
show(stdout, MIME("text/plain"), result)
println()

# The whole run, with the change of load too.
study = ["as in the file" => simulate(file),
    "tuned" => simulate(file; parameters = result.parameters)]

isinteractive() && plot_signals(study, "motor.speed")

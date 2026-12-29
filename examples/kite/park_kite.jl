# Park the V3 kite of SingleLineKites.jl, with controllers made of blocks.
#
# One controller steers the kite so that its heading stays 0, and the other holds the length of the tether
# with the torque of the winch. The flight and the gains of the heading controller are those of
# examples/parking.jl in SingleLineKites.jl. The winch controller is a simpler one, made for this example.
#
# It needs Julia 1.13. The packages are large, so the first time takes long. From this folder:
#
#   julia --project=. -e "using Pkg; Pkg.instantiate()"      (once)
#   julia --project=. -i park_kite.jl
#
# This also opens the model in the editor. Set its stop time to 60 s to fly the same flight there.

using Pkg
Pkg.activate(@__DIR__)                                  # also when it is run from an editor

@isdefined(KiteBlock) || include("kiteBlock.jl")        # once, because it registers the block

const WIND_MPS = 15.4
const TETHER_M = 250.0
const DEPOWER = 0.3
const PERIOD_S = 0.01                                   # the kite and its winch: 100 Hz
const HEADING_PERIOD_S = 0.05                           # the heading controller: 20 Hz

model = Model("kite")
add!(model, "kite", KiteBlock(;
    system_yaml = V3_KITE, wind_mps = WIND_MPS, tether_m = TETHER_M,
    depower = DEPOWER, period_s = PERIOD_S))
add!(model, "depower", Constant(DEPOWER))
connect!(model, "depower.out" => "kite.depower")

# ---- Heading: a PD controller ----

# A kite turns faster at a higher air speed, so the gain is divided by it.
add!(model, "heading_target", Constant(0))              # in radians
add!(model, "heading_error", Formula("target - heading"; inputs = "target, heading"))
add!(model, "heading_pd", PID(1.1, 0, 1.1 * 0.15; period = HEADING_PERIOD_S, filter = 10 / 0.15))
add!(model, "schedule", Formula("command * 13.1 / max(air_speed, 5)"; inputs = "command, air_speed"))
add!(model, "steering_limit", Saturation(-0.175, 0.175))
connect!(model, "heading_target.out" => "heading_error.target")
connect!(model, "kite.heading" => "heading_error.heading")
connect!(model, "heading_error.out" => "heading_pd.in")
connect!(model, "heading_pd.out" => "schedule.command")
connect!(model, "kite.air_speed" => "schedule.air_speed")
connect!(model, "schedule.out" => "steering_limit.in")
connect!(model, "steering_limit.out" => "kite.steering")

# ---- Winch: hold the length of the tether ----

# The wanted acceleration of the tether [m/s^2] acts like a spring and a damper, both for 1 rad/s. The
# torque for it is added to the one that holds the present force: acceleration * inertia / drum radius,
# with the 1 kg m^2 and 0.11 m of this winch, and no gear.
add!(model, "length_target", Constant(TETHER_M))
add!(model, "length_control",
    Formula("(target - length) - 2 * speed"; inputs = "target, length, speed"))
add!(model, "acceleration_limit", Saturation(-4, 4))
add!(model, "torque", Formula("holding + acceleration * 1 / 0.11"; inputs = "holding, acceleration"))
connect!(model, "length_target.out" => "length_control.target")
connect!(model, "kite.tether_length" => "length_control.length")
connect!(model, "kite.reel_speed" => "length_control.speed")
connect!(model, "length_control.out" => "acceleration_limit.in")
connect!(model, "kite.holding_torque" => "torque.holding")
connect!(model, "acceleration_limit.out" => "torque.acceleration")
connect!(model, "torque.out" => "kite.torque")

out = simulate(model; stop = 60)
println("After 60 s:")
println("  heading:         ", round(rad2deg(out["kite.heading"][end]); digits = 2), " degrees")
println("  elevation:       ", round(rad2deg(out["kite.elevation"][end]); digits = 2), " degrees")
println("  tether length:   ", round(out["kite.tether_length"][end]; digits = 2), " m")
println("  tether force:    ", round(out["kite.tether_force"][end]; digits = 1), " N")

if isinteractive()
    plot_signals(out, "kite.heading", "steering_limit.out",
        "kite.tether_length", "kite.tether_force"; layout = "separate")
    open_editor(model)
end

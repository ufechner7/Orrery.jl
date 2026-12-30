# Write a new type of block in Julia, with states of its own.
#
# A pendulum: its states are the angle and the rate, its input a torque.

using Embody

struct Pendulum <: AbstractBlock
    length_m::Float64
    damping::Float64                # in 1/s
    start_rad::Float64              # first angle
end

Embody.inports(::Pendulum) = (Port(:torque),)
Embody.outports(::Pendulum) = (Port(:angle),)
Embody.feedthrough(::Pendulum) = (false,)       # the angle does not depend on the torque at once
Embody.initial_continuous(block::Pendulum) = [block.start_rad, 0.0]
Embody.outputs!(y, ::Pendulum, x, z, u, t) = (y[1][] = x[1]; nothing)
function Embody.derivatives!(dx, block::Pendulum, x, z, u, t)
    dx[1] = x[2]
    dx[2] = -9.81 / block.length_m * sin(x[1]) - block.damping * x[2] + u[1][]
    return nothing
end

check_block(Pendulum(1, 0, 0.1))                        # finds common mistakes

model = Model("swing")
add!(model, "none", Constant(0))
add!(model, "pendulum", Pendulum(1, 0, 0.1))
add!(model, "angle", Outport())
connect!(model, "none.out" => "pendulum.torque")
connect!(model, "pendulum.angle" => "angle.in")

out = simulate(model; stop = 10, maxstep = 0.02)
angle_rad = out["angle"]
downward_s = [out.time[k]
              for k in 2:length(angle_rad)
              if angle_rad[k - 1] > 0 >= angle_rad[k]]
period_s = (downward_s[end] - downward_s[1]) / (length(downward_s) - 1)
println("Time of one swing:   ", round(period_s; digits = 3), " s   (in theory: ",
    round(2pi * sqrt(1 / 9.81); digits = 3), " s)")

# To use it in the editor and in model files too, see the help of register_block!

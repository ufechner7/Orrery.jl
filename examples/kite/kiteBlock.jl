# A block that holds a kite of SingleLineKites.jl, with its tether and its winch.
#
# The kite has its own solver. At each sample the block outputs the present state of the kite, and
# then lets it fly for one period with the inputs at that sample, as a loop with `step!` does.
# The parts of such a block are explained in examples/features/22_external_simulator.jl.

using SimulationLink
using SingleLineKites: SingleLineKites, calc_elevation, calc_heading, drum_params, init,
                       reel_out_speed, unstretched_length, winch_force

"""
    KiteBlock(; system_yaml, wind_mps, tether_m, depower, period_s = 0.05, longest_s = 120)

The kite of the project file `system_yaml`, settled at this wind speed at the reference height, length of
the tether and `depower` (0 to 1). `longest_s` is the longest run, for which the kite reserves its log.

Each run starts again with the settled kite, so it must start at time 0 and cannot go on from a saved state.
`trim` and `linearise` do not see the motion of the kite.

Ports: inputs `steering` (-1 to 1), `depower` (0 to 1) and `torque` of the winch [Nm], positive to reel out.
Outputs `heading` and `elevation` [rad], `air_speed` [m/s], `tether_length` without stretch [m],
`reel_speed` [m/s], positive when reeling out, `tether_force` [N], and `holding_torque`, with which the
winch would not accelerate now [Nm].
"""
struct KiteBlock <: AbstractBlock
    system_yaml::String
    wind_mps::Float64
    tether_m::Float64
    depower::Float64
    period_s::Float64
    longest_s::Float64
end
function KiteBlock(; system_yaml, wind_mps, tether_m, depower, period_s = 0.05, longest_s = 120)
    return KiteBlock(system_yaml, wind_mps, tether_m, depower, period_s, longest_s)
end

const KITE_OUTPUTS = (:heading, :elevation, :air_speed, :tether_length, :reel_speed,
    :tether_force, :holding_torque)

SimulationLink.inports(::KiteBlock) = (Port(:steering), Port(:depower), Port(:torque))
SimulationLink.outports(::KiteBlock) = map(Port, KITE_OUTPUTS)
SimulationLink.feedthrough(::KiteBlock) = (false, false, false)
SimulationLink.sample_time(block::KiteBlock) = Periodic(block.period_s)
SimulationLink.initial_discrete(::KiteBlock) = zeros(length(KITE_OUTPUTS))
function SimulationLink.outputs!(y, ::KiteBlock, x, z, u, t)
    for k in eachindex(z)
        y[k][] = z[k]
    end
    return nothing
end

# Called once for each run. The first time, this also settles the kite and saves the result on disk.
function SimulationLink.open_link(block::KiteBlock, live)
    # One period more, because the kite also takes a step at the last sample.
    return init(block.wind_mps, block.tether_m; block.system_yaml, dt = block.period_s,
        depower_setpoint = block.depower, sim_time = block.longest_s + block.period_s)
end

function SimulationLink.receive!(z, block::KiteBlock, kite, t)
    t <= block.longest_s + block.period_s / 2 ||
        error("the run is longer than `longest_s`, $(block.longest_s) s")
    isapprox(kite.sys_state.time, t; atol = block.period_s / 2) ||
        error("the kite is at $(kite.sys_state.time) s and the model at $t s; start the run at 0 s")
    drumRadius_m, gearRatio, friction_nm = drum_params(kite)
    force_n = winch_force(kite)
    z .= (calc_heading(kite), calc_elevation(kite), kite.sys_state.v_app, unstretched_length(kite),
        reel_out_speed(kite), force_n, friction_nm - drumRadius_m / gearRatio * force_n)
    return nothing
end

function SimulationLink.send!(::KiteBlock, kite, u, t)
    SingleLineKites.step!(kite; rel_steering = u[1][], rel_depower = u[2][], set_torque = u[3][])
end

# ---- For the editor and model files ----

# The kite of a new block. A model file does not name it, so the file also works on other computers.
const V3_KITE = joinpath(pkgdir(SingleLineKites), "data", "v3", "system_psm.yaml")

register_block!(KiteBlock; category = "Your own",
    summary = "A kite of SingleLineKites.jl, with its tether and winch",
    settings = [
        Setting("system_yaml", :text, V3_KITE, "The project file of the kite"; label = "Kite file"),
        Setting("wind", :number, 15.4, "In m/s, at the reference height"; label = "Wind speed (m/s)"),
        Setting("tether", :number, 250.0, "In metres, at the start"; label = "Tether length (m)"),
        Setting("depower", :number, 0.3, "At the start, 0 to 1"; label = "Depower"),
        Setting("period", :number, 0.05, "In seconds"; label = "Sample time (s)"),
        Setting("longest", :number, 120.0, "In seconds"; label = "Longest run (s)")],
    build = KiteBlock,
    values = block -> (block.system_yaml, block.wind_mps, block.tether_m, block.depower,
        block.period_s, block.longest_s))

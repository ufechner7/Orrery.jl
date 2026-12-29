# Use a simulator that has its own solver, such as a model from another package, as one block.
#
# The simulator here is a small cart that moves itself on by one step at a time. The block calls it
# at each sample: it reads the state, the controller calculates the force, and the cart takes a step
# with that force. A block for another simulator needs the same functions.

using SimulationLink

# ---- The simulator, which knows nothing about SimulationLink ----

mutable struct Cart
    position_m::Float64
    speed_mps::Float64
end

function advance!(cart::Cart, force_n, step_s)
    acceleration_mps2 = force_n / 2                     # its mass is 2 kg
    cart.position_m += cart.speed_mps * step_s + acceleration_mps2 * step_s^2 / 2
    cart.speed_mps += acceleration_mps2 * step_s
    return nothing
end

# ---- The block around it ----

struct CartBlock <: AbstractBlock
    period_s::Float64
end

SimulationLink.inports(::CartBlock) = (Port(:force),)
SimulationLink.outports(::CartBlock) = (Port(:position), Port(:speed))
SimulationLink.feedthrough(::CartBlock) = (false,)      # the force acts only from this sample on
SimulationLink.sample_time(block::CartBlock) = Periodic(block.period_s)
SimulationLink.initial_discrete(::CartBlock) = zeros(2) # a copy of the cart's state
SimulationLink.outputs!(y, ::CartBlock, x, z, u, t) = (y[1][] = z[1]; y[2][] = z[2]; nothing)

SimulationLink.open_link(::CartBlock, live) = Cart(0, 0)        # each run starts with a new cart
function SimulationLink.receive!(z, ::CartBlock, cart, t)       # first, at each sample
    z[1], z[2] = cart.position_m, cart.speed_mps
    return nothing
end
function SimulationLink.send!(block::CartBlock, cart, u, t)     # last, when the force is known
    advance!(cart, u[1][], block.period_s)
end

check_block(CartBlock(0.05))

# ---- A model with a controller that moves the cart to 1 m ----

model = Model("cart")
add!(model, "cart", CartBlock(0.05))
add!(model, "controller", Formula("8 * (1 - x) - 8 * v"; inputs = "x, v"))
add!(model, "x", Outport())
connect!(model, "cart.position" => "controller.x")
connect!(model, "cart.speed" => "controller.v")
connect!(model, "controller.out" => "cart.force")
connect!(model, "cart.position" => "x.in")

out = simulate(model; stop = 2)

# The same in a plain loop. The results agree, so the block adds no delay of its own.
cart = Cart(0, 0)
for _ in 1:40
    advance!(cart, 8 * (1 - cart.position_m) - 8 * cart.speed_mps, 0.05)
end
println("Position after 2 s, in the model:       ", round(out["x"][end]; digits = 6), " m")
println("Position after 2 s, in a plain loop:    ", round(cart.position_m; digits = 6), " m")

# For a kite with its own solver, see examples/kite.
isinteractive() && plot_signals(out, "x")

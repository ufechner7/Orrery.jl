# Complete synchronisation of two identical Lorenz oscillators, a and b.
#
#   xa' = sigma (ya - xa) + k (xb - xa)        xb' = sigma (yb - xb) + k (xa - xb)
#   ya' = xa (rho - za) - ya                   yb' = xb (rho - zb) - yb
#   za' = xa ya - beta za                      zb' = xb yb - beta zb
#
# They start at different points. The coupling k is off at first, and is switched on at 20 s.

using Embody

# Adds the three equations of one oscillator.
function add_lorenz!(model, name, start; sigma = 10, rho = 28, beta = 8 / 3)
    add!(model, "x_rate_$name", Formula("$sigma * (y - x) + k * (other - x)"; inputs = "x, y, other, k"))
    add!(model, "y_rate_$name", Formula("x * ($rho - z) - y"; inputs = "x, y, z"))
    add!(model, "z_rate_$name", Formula("x * y - $beta * z"; inputs = "x, y, z"))
    for (state, value) in zip(("x", "y", "z"), start)
        add!(model, "$state$name", Integrator(value))
        connect!(model, "$(state)_rate_$name.out" => "$state$name.in")
    end
end

# Connects its equations, and couples it to the x of the other oscillator.
function connect_lorenz!(model, name, other)
    for (rate, states) in (("x_rate", ("x", "y")), ("y_rate", ("x", "y", "z")), (
        "z_rate", ("x", "y", "z")))
        for state in states
            connect!(model, "$state$name.out" => "$(rate)_$name.$state")
        end
    end
    connect!(model, "x$other.out" => "x_rate_$name.other")
    connect!(model, "coupling.out" => "x_rate_$name.k")
end

function two_lorenz(strength; switchOn_s = 20)
    model = Model("two_lorenz")
    add!(model, "coupling", Step(; time = switchOn_s, before = 0, after = strength))
    add_lorenz!(model, "a", (1.0, 1.0, 1.0))
    add_lorenz!(model, "b", (-5.0, 3.0, 20.0))
    connect_lorenz!(model, "a", "b")
    connect_lorenz!(model, "b", "a")

    # The distance between the two oscillators. It is 0 when they are synchronised.
    add!(model,
        "distance",
        Formula("sqrt((xa - xb)^2 + (ya - yb)^2 + (za - zb)^2)";
            inputs = "xa, xb, ya, yb, za, zb"))
    for signal in ("xa", "xb", "ya", "yb", "za", "zb")
        connect!(model, "$signal.out" => "distance.$signal")
    end
    return model
end

model = two_lorenz(8)
out = simulate(model; stop = 50, maxstep = 0.01, reltol = 1e-9, abstol = 1e-9)

before = maximum(out["distance"][out.time .< 20])
println("Largest distance before coupling: ", round(before; digits = 1))
println("Distance at the end:              ", out["distance"][end])

plot_signals(out, "xa", "xb", "distance"; layout = "separate")

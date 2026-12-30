# Choose a solver: variable step, stiff, or fixed step.
#
# A very fast actuator (time constant 0.1 ms) drives a slow aircraft mode (5 s).

using Embody

model = Model("fast_and_slow")
add!(model, "command", Step(; time = 0))
add!(model, "actuator", TransferFunction([1], [1e-4, 1]))
add!(model, "aircraft", TransferFunction([1], [5, 1]))
add!(model, "y", Outport())
connect!(model, "command.out" => "actuator.in")
connect!(model, "actuator.out" => "aircraft.in")
connect!(model, "aircraft.out" => "y.in")

exact = 1 - exp(-10 / 5)                                # nearly: the actuator adds almost nothing

usual = simulate(model; stop = 10)                          # changes its step to meet the tolerances
stiff = simulate(model; stop = 10, method = "stiff")        # for fast and slow parts together
fixed = simulate(model; stop = 10, step = 2e-4, method = "rk4")     # the same work every time, as in a real-time program

println("Solver              Points   Error")
println("─────────────────   ──────   ───────")
for (name, result) in ("variable" => usual, "stiff" => stiff, "fixed step, rk4" => fixed)
    error = round(abs(result["y"][end] - exact); sigdigits = 2)
    println(rpad(name, 17), lpad(length(result.time), 9), "   ", error)
end
println("\nThe stiff solver needs far fewer steps here. In most other models the usual one is faster.")

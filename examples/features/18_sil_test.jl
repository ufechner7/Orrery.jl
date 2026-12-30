# Software in the loop (SIL): run the compiled C code in the model, in place of the controller, and compare.
#
# This needs a C compiler: gcc or clang, or on Windows also gcc in WSL.

using Embody

model = load_model(joinpath(@__DIR__, "..", "digital_motor_control.toml"))
result = sil_test(model, "controller"; stop = 2)
display(result)
println("\nPassed: ", result.passed)

# Coverage lists code that this run did not test. Here the lower voltage limit is never reached.
# A target that goes down again quickly would reach it.

isinteractive() &&
    plot_signals(["model" => result.model, "C code" => result.code], "controller.voltage")

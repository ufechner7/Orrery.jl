using Embody
using Test

# Runs every file, or only those named: Pkg.test(test_args = ["model", "order"])
const FILES = ["interface", "basic_blocks", "model", "order",
    "simulate", "signals", "postprocess", "display", "more_blocks",
    "linear", "sampled", "events", "functions", "subsystem", "tags", "conditional", "reference",
    "expressions", "nonlinear", "environment", "state", "live", "links",
    "pid", "motor_demo", "fixed_step", "stiff", "trim", "linearise", "responses",
    "tune", "harness", "six_dof", "modelfile", "ccode", "sil",
    "editor", "live_model", "examples", "parallel",
    "quality"]

@testset "Embody" begin
    @testset "$name" for name in (isempty(ARGS) ? FILES : ARGS)
        # The summary comes only at the end, so show how far it is.
        print(rpad(name, 14))
        flush(stdout)
        start_s = time()
        include("test_$name.jl")
        println(lpad(round(time() - start_s; digits = 1), 6), " s")
    end
end

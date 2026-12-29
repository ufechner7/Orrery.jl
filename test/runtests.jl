using SimulationLink, ParallelTestRunner

# Runs every file in a process of its own, several at the same time, or only those named:
#
#     Pkg.test(test_args = ["model", "order"])
#
# `--jobs=4` sets how many run at once, and `--help` shows the other options.
const FILES = ["interface", "basic_blocks", "model", "order",
    "simulate", "signals", "postprocess", "display", "more_blocks",
    "linear", "sampled", "events", "functions", "subsystem", "tags", "conditional", "reference",
    "expressions", "nonlinear", "environment", "state", "live", "links",
    "pid", "motor_demo", "fixed_step", "stiff", "trim", "linearise", "responses",
    "harness", "six_dof", "modelfile", "ccode", "sil", "editor", "live_model", "examples", "quality"]

# These compare with real time, so nothing else may run beside them.
const ALONE = ["live", "links"]

options, names = filter(startswith("-"), ARGS), filter(!startswith("-"), ARGS)
unknown = setdiff(names, FILES)
isempty(unknown) || error("there are no tests named $(join(unknown, ", "))")
testsuite = Dict(name => :(include($(joinpath(@__DIR__, "test_$name.jl"))))
for name in (isempty(names) ? FILES : names))
runtests(SimulationLink, options; testsuite, serial = ALONE, serial_position = :after)

# Software-in-the-loop (SIL) testing: docs/design/003-c-code.md.
#
# The generated C is compiled into a small program of its own. In a simulation a `CProgram` block takes the
# place of the controller, and sends its inputs to that program at every sample.

"""
    sil_test(model, subsystem = nothing; stop, tolerance = 1e-6, period = nothing, coverage = true, options...)

Test the C code of a controller by software in the loop (SIL). The model is run twice: once with the
controller `subsystem` as it is, and once with its compiled C code in its place, controlling the rest of the
model. The test passes if the inputs and outputs of the controller are the same in both at every step.

```julia
file = joinpath(pkgdir(SimulationLink), "examples", "digital_motor_control.toml")
result = sil_test(load_model(file), "controller"; stop = 3)
result.passed
plot_signals(["model" => result.model, "C code" => result.code], "controller.voltage")
```

It returns a [`SILResult`](@ref). `tolerance` is the largest difference allowed, as a part of the largest value
of each signal. Infinite values and NaN do not count for this, and must be the same in both runs. In both runs the
controller reads its inputs once per step, as it would on its processor.

With `coverage`, the result also says which lines of the C never ran, and which decisions only ever went one
way. Change the model or its inputs until they do, or that code is not tested. This needs gcc.

`subsystem` is named as in [`generate_c`](@ref). Without it the whole model is the controller, and `inputs`
gives the values of its `Inport` blocks. `period` is needed only for a controller without any sample time. The
other options are those of [`simulate`](@ref), except `from` and `save`.

A C compiler is needed: `gcc`, `clang` or `cc` in the path, the one in the environment variable `CC`, or on
Windows a `gcc` in WSL. A test on the computer says nothing about the speed or the wiring of the real processor.
"""
function sil_test(model::Model, subsystem = nothing; options...)
    test_code(model, subsystem, c_code(model, subsystem); options...)
end

function test_code(model::Model, subsystem, code::CCode; tolerance::Real = 1e-6,
        period = nothing, coverage::Bool = true, options...)
    isfinite(tolerance) && tolerance >= 0 ||
        throw(ArgumentError("`tolerance` must be 0 or a positive number, got $tolerance"))
    haskey(options, :stop) ||
        throw(ArgumentError("give a `stop` time, such as `stop = 10`"))
    for (name, reason) in (:from => "the C code always starts from its first values",
        :save => "the test compares signals that must be kept")
        haskey(options, name) &&
            throw(ArgumentError("`$name` cannot be used here: $reason"))
    end
    rate = if code.period === nothing
        period === nothing &&
            throw(ArgumentError("the controller has no sample time; choose how often it runs, such as `period = 0.01`"))
        Periodic(period)
    else
        period === nothing || Periodic(period).period == code.period ||
            throw(ArgumentError(
                "the controller runs every $(Float64(code.period)) s, so `period` cannot be $period"))
        Periodic(code.period)
    end
    subsystem === nothing && ((model, subsystem) = around_controller(model))
    path = split(string(subsystem), '/')
    inner, _ = c_scope(model, subsystem)

    compiler = find_c_compiler()
    mktempdir() do folder
        compile_controller(compiler, folder, code)
        modelResult = simulate(replace_controller(model, path, block -> hold_inputs(block, rate)); options...)
        program = CProgram(inner, rate, start_program(compiler, folder, program_name(code)))
        result = try
            simulate(replace_controller(model, path, _ -> program); options...)
        finally
            stop_program(program)
        end
        ports = unique(string(signalPort.name)
        for signalPort in (outports(program)..., inports(program)...))
        signals = [compare_samples(
                       modelResult, result, "$(join(path, '/')).$port", rate, tolerance)
                   for port in ports]
        found = coverage ? measure_coverage(compiler, folder, code, program.messages) :
                nothing
        return SILResult(all(signal -> signal.largest <= signal.allowed, signals), signals,
            length(program.messages), Float64(rate.period), found, modelResult, result)
    end
end

"""
    SILResult

What [`sil_test`](@ref) found:

- `passed`: whether all signals agree
- `signals`: for each input and output of the controller, its `name`, the `largest` difference, the time `at`
  which it was, and the difference `allowed`
- `steps`: how often the C code ran, every `period` seconds
- `coverage`: `nothing` if it was not measured, or else `lines` and `lines_run`, `branches` and `branches_taken`,
  and a list `missed` with the `line`, `text` and `reason` for each line that was not fully tested
- `model` and `code`: the [`SimulationResult`](@ref) of each run
"""
struct SILResult
    passed::Bool
    signals::Vector{@NamedTuple{
        name::String, largest::Float64, at::Float64, allowed::Float64}}
    steps::Int
    period::Float64
    coverage::Union{Nothing, NamedTuple}
    model::SimulationResult
    code::SimulationResult
end

function Base.show(io::IO, ::MIME"text/plain", result::SILResult)
    lines = ["SIL test $(result.passed ? "passed" : "FAILED"): " *
             "the C code ran $(result.steps) steps of $(neat(result.period)) s"]
    rows = [[signal.name, signal.largest <= signal.allowed ? "same" : "DIFFERS",
                neat(signal.largest),
                signal.largest > 0 ? "$(neat(signal.at)) s" : "", neat(signal.allowed)]
            for signal in result.signals]
    append!(lines,
        ["",
            table_lines(
                ["Signal", "Result", "Largest difference", "At", "Allowed"], rows; right = 3:5)...])
    coverage = result.coverage
    if coverage === nothing
        push!(lines, "", "  Coverage was not measured")
    else
        push!(lines,
            "",
            "  Coverage: $(coverage.lines_run) of $(coverage.lines) lines, " *
            "$(coverage.branches_taken) of $(coverage.branches) branches")
        missed = [[string(line.line), line.reason, line.text]
                  for line in coverage.missed]
        isempty(missed) || append!(lines,
            ["",
                table_lines(
                    ["Line", "Not tested fully", "Code"], missed; right = 1:1, most = 20)...])
        length(missed) > 20 && push!(lines, "  `coverage.missed` has them all")
    end
    print_lines(io, lines)
end
function Base.show(io::IO, result::SILResult)
    print(io, "SILResult(", result.passed ? "passed" : "failed", ")")
end

# Without a sign. Infinite if only one is finite, or if they are infinite or NaN in different ways.
function sample_difference(expected, actual)
    isequal(expected, actual) && return 0.0
    return isfinite(expected) && isfinite(actual) ? abs(expected - actual) : Inf
end

# The largest difference of a signal at the samples, just after the C code has run.
function compare_samples(model, code, name, rate, tolerance)
    start, stop = first(model.time), last(model.time)
    _, times = sample_ticks(rate.period, [1], start, stop)
    rows(result) = [searchsortedlast(result.time, t) for t in times]
    expected, actual = model.values[signal_slot(model, name).range, rows(model)],
    code.values[signal_slot(code, name).range, rows(code)]
    difference = sample_difference.(expected, actual)
    worst = argmax(difference)
    size_of(value) = isfinite(value) ? abs(value) : 0.0
    largest = max(maximum(size_of, expected), maximum(size_of, actual))
    # Rounding can leave a tiny value in place of a 0. An infinite difference is never allowed.
    allowed = clamp(tolerance * largest, 1e-12, floatmax())
    return (;
        name = String(name), largest = difference[worst], at = times[worst[2]], allowed)
end

# ---- The models of the two runs ----

# Put a model that is itself the controller into one with the same inputs and outputs.
function around_controller(model::Model)
    outer, name = Model(model.name), "controller"
    while haskey(model.numbers, name)
        name *= "_"
    end
    add!(outer, name, model)
    for (block, other) in zip(model.names, model.blocks)
        other isa Union{Inport, Outport} || continue
        add!(outer, block, other)
        connect!(outer, other isa Inport ? "$block.out" => "$name.$block" :
                        "$name.$block" => "$block.in")
    end
    return outer, name
end

# A copy of the model with `change` made to the subsystem at `path`.
function replace_controller(model::Model, path, change)
    model, k = copy(model), model.numbers[first(path)]
    block = model.blocks[k]
    model.blocks[k] = length(path) == 1 ? change(block) :
                      Subsystem(replace_controller(block.model, path[2:end], change);
        block.runs, block.states, block.outputs, block.file, block.variables)
    return model
end

# The same subsystem, but it reads its inputs only at its samples.
function hold_inputs(block::Subsystem, rate)
    model = copy(block.model)
    for i in inner_ports(block, Inport)
        name = model.names[i] * "_held"
        while haskey(model.numbers, name)
            name *= "_"
        end
        add!(model, name, ZeroOrderHold(rate.period; size = model.blocks[i].size))
        k = length(model.blocks)
        for (target, source) in collect(model.sources)
            source == (i, 1) && (model.sources[target] = (k, 1))
        end
        model.sources[(k, 1)] = (i, 1)
    end
    return Subsystem(
        model; block.runs, block.states, block.outputs, block.file, block.variables)
end

# ---- The C code as a block ----

# The engine may evaluate a block several times at one sample, until the signals settle. So the program tries
# each step on a copy of the state, and keeps that copy only when the next message says so.
mutable struct CProgram{I <: Tuple, O <: Tuple} <: AbstractBlock
    const inputs::I
    const outputs::O
    const through::Vector{Bool}         # inputs that some output depends on immediately
    const rate::Periodic
    const process::Base.Process
    const errors::IOBuffer
    const messages::Vector{String}      # the inputs of every step that counted
    last::Vector{Float64}               # the inputs of the last try
    result::Vector{Float64}             # and its outputs
    keep::Bool                          # whether that try counted
end

function CProgram(inner::Model, rate, (process, errors))
    asBlock = Subsystem(inner)
    ins, outs = inports(asBlock), outports(asBlock)
    return CProgram(ins, outs, reaches_output(inner), rate, process,
        errors, String[], [NaN], Float64[], false)
end

inports(block::CProgram) = block.inputs
outports(block::CProgram) = block.outputs
sample_time(block::CProgram) = block.rate
feedthrough(block::CProgram) = Tuple(block.through)

# For each Inport, whether any Outport depends on it immediately.
function reaches_output(model::Model)
    flat, _ = flatten(model)
    found = findall(block -> block isa Outport, flat.blocks)
    for i in found, j in feedthrough_sources(flat, i)       # it grows meanwhile

        j in found || push!(found, j)
    end
    return [i in found for i in findall(block -> block isa Inport, flat.blocks)]
end

function outputs!(y, block::CProgram, x, z, u, t)
    # The others are not known yet. They cannot change the outputs, and are sent before the step counts.
    try_step!(block,
        reduce(vcat,
            (block.through[k] ? vec(collect(u[k])) : zeros(length(u[k]))
            for k in eachindex(u));
            init = Float64[]))
    offset = 0
    for part in y
        copyto!(part, 1, block.result, offset + 1, length(part))
        offset += length(part)
    end
    return nothing
end

function update!(znext, block::CProgram, x, z, u, t)
    try_step!(block, reduce(vcat, (vec(collect(value)) for value in u); init = Float64[]))
    push!(block.messages, join(block.last, ' '))
    block.keep = true
    return nothing
end

function try_step!(block::CProgram, inputs)
    !block.keep && isequal(inputs, block.last) && return
    answer = try
        println(block.process, block.keep ? "1 " : "0 ", join(inputs, ' '))
        readline(block.process)
    catch err
        err isa Base.IOError || rethrow()
        ""
    end
    if isempty(answer)
        wait(block.process)
        error("the C code stopped after $(length(block.messages)) steps. " *
              strip(String(take!(block.errors))))
    end
    block.result, block.last, block.keep = parse.(Float64, split(answer)), inputs, false
    return
end

function stop_program(block::CProgram)
    try
        close(block.process.in)             # it then ends by itself
    catch
    end
    timedwait(() -> process_exited(block.process), 3) === :ok || kill(block.process)
    close(block.process)
end

# The program around the C code. Each line it reads has whether to keep the last step, and the inputs.
program_name(code::CCode) = "$(code.name)_sil"
function program_source(code::CCode)
    prefix = code.name
    fields(list, start) = [(replace(value.name, r"^\w+->" => start * "."), value)
                           for (_, value) in list]
    numbers(list, start) = [at(CSignal(name, value.size), k)
                            for (name, value) in fields(list, start)
                            for k in 0:(c_length(value) - 1)]
    return """
        #include <stdio.h>
        #include <string.h>
        #include "$prefix.h"

        static int read_number(double *v)
        {
            return scanf("%lf", v) == 1;
        }

        static void write_number(double v)
        {
            if (v != v) printf("nan ");
            else printf("%.17g ", v);
        }

        int main(void)
        {
            $(prefix)_state state, next;
            $(prefix)_input input;
            $(prefix)_output output;
            int keep;
            // Memory is not 0 at the start of a real program either.
            memset(&state, 0x55, sizeof state);
            memset(&output, 0x55, sizeof output);
            memset(&input, 0, sizeof input);
            $(prefix)_init(&state);
            next = state;
            while (scanf("%d", &keep) == 1) {
        $(join(("        if (!read_number(&$value)) return 1;\n" for value in numbers(code.inputs, "input"))))
                if (keep) state = next;
                next = state;
                $(prefix)_step(&next, &input, &output);
        $(join(("        write_number($value);\n" for value in numbers(code.outputs, "output"))))
                printf("\\n");
                fflush(stdout);
            }
            return 0;
        }
        """
end

# ---- The compiler ----

struct CCompiler
    prefix::Vector{String}              # before every command, to run it in WSL
    name::String
end

const NO_COMPILER = "a SIL test needs a C compiler, and none was found. Install gcc or clang and put it in the path" *
                    (Sys.iswindows() ? ", or install gcc in WSL" : "") *
                    ", then restart Julia"

function find_c_compiler()
    for name in (get(ENV, "CC", ""), "gcc", "clang", "cc")
        isempty(name) || Sys.which(name) === nothing || return CCompiler(String[], name)
    end
    wsl = CCompiler(["wsl.exe", "-e"], "gcc")
    Sys.iswindows() && Sys.which("wsl.exe") !== nothing &&
        first(run_tool(wsl, tempdir(), ["gcc", "--version"])) && return wsl
    throw(ArgumentError(NO_COMPILER))
end

function in_folder(compiler::CCompiler, folder, words)
    Cmd(Cmd([compiler.prefix; words]); dir = folder)
end

# Whether a command worked, and what it wrote.
function run_tool(compiler::CCompiler, folder, words; input = devnull)
    text = IOBuffer()
    worked = try
        success(pipeline(in_folder(compiler, folder, words); stdin = input, stdout = text, stderr = text))
    catch err
        err isa Base.IOError || rethrow()
        false
    end
    return worked, String(take!(text))
end

# Do not let the compiler join a multiplication and an addition, which would round differently.
const SIL_FLAGS = ["-std=c99", "-ffp-contract=off"]
const SIL_CHECKS = ["-fsanitize=address,undefined", "-fno-sanitize-recover=all"]

function compile_controller(compiler::CCompiler, folder, code::CCode)
    name = program_name(code)
    write(joinpath(folder, code.name * ".h"), code.header)
    write(joinpath(folder, code.name * ".c"), code.source)
    write(joinpath(folder, name * ".c"), program_source(code))
    build(flags) = run_tool(compiler,
        folder,
        [compiler.name; SIL_FLAGS; flags; code.name * ".c"; name * ".c"; "-o";
         name * ".exe";
         "-lm"])
    # The checks find wrong use of memory. Not every compiler has them.
    first(build(["-O2"; SIL_CHECKS])) &&
        first(run_tool(compiler, folder, program_words(compiler, folder, name))) && return
    worked, text = build(["-O2"])
    worked || error("the C code could not be compiled:\n$text")
    return
end
function program_words(compiler, folder, name)
    isempty(compiler.prefix) ? [joinpath(folder, name * ".exe")] : ["./$name.exe"]
end

function start_program(compiler::CCompiler, folder, name)
    errors = IOBuffer()
    return open(
        pipeline(in_folder(compiler, folder, program_words(compiler, folder, name)); stderr = errors),
        "r+"),
    errors
end

# ---- Coverage ----

# Run the same steps again in a program that counts them. It is separate because the test itself also
# tries steps that do not count. Returns `nothing` if the compiler cannot do this.
function measure_coverage(compiler::CCompiler, folder, code::CCode, messages)
    name = "$(code.name)_coverage"
    first(run_tool(compiler,
        folder,
        [compiler.name; SIL_FLAGS; "-O0"; "--coverage"; "-c"; code.name * ".c"; "-o";
         code.name * ".o"])) &&
    first(run_tool(compiler,
        folder,
        [compiler.name; SIL_FLAGS; "--coverage"; code.name * ".o";
         program_name(code) * ".c"; "-o";
         name * ".exe"; "-lm"])) || return nothing
    steps = IOBuffer(join(("1 $message\n" for message in messages)))
    first(run_tool(compiler, folder, program_words(compiler, folder, name); input = steps)) ||
        return nothing
    first(run_tool(compiler, folder, ["gcov", "-b", "-c", code.name * ".o"])) ||
        return nothing
    report = joinpath(folder, code.name * ".c.gcov")
    return isfile(report) ? read_coverage(readlines(report)) : nothing
end

function read_coverage(report)
    lines = linesRun = branches = branchesTaken = 0
    missed = @NamedTuple{line::Int, text::String, reason::String}[]
    line, text, ran = 0, "", false
    for row in report
        found = match(r"^\s*(\d+\*?|#####|=====|-):\s*(\d+):(.*)$", row)
        if found !== nothing
            count = found[1]
            line, text, ran = parse(Int, found[2]), String(strip(found[3])),
            isdigit(first(count))
            (count == "-" || line == 0) && continue
            lines += 1
            ran ? (linesRun += 1) : push!(missed, (; line, text, reason = "never ran"))
        elseif startswith(row, "branch")
            branches += 1
            if occursin(r"taken [1-9]", row)
                branchesTaken += 1
            elseif ran && !(!isempty(missed) && last(missed).line == line)
                push!(missed, (; line, text, reason = "a decision never went both ways"))
            end
        end
    end
    return (; lines, lines_run = linesRun, branches, branches_taken = branchesTaken, missed)
end

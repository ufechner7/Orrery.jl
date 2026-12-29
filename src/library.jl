# What model files and the editor know about each type of block.

"""
    Setting(name, kind, default, help; label = name, options = String[])

One value a user can choose for a block. `name` is used in files and `label` in the
editor. `kind` says how the value is written:

- `:number`: a number, vector or matrix
- `:size`: the size of a signal, `[]` for a scalar or `[3]` for a 3-vector
- `:parts`: a count of scalars, or a list of sizes, for `Mux` and `Demux`
- `:text`: text
- `:choice`: one of `options`
- `:function`: the name of a function in the Julia workspace
- `:variables`: a table of names and their values, each a number, vector, matrix or variable

A `default` of `nothing` means the block works the value out by itself.
"""
struct Setting
    name::String
    kind::Symbol
    default::Any
    help::String
    label::String
    options::Vector{String}

    function Setting(name, kind, default, help; label = name, options = String[])
        kind in (:number, :size, :parts, :text, :choice, :function, :variables) ||
            throw(ArgumentError("unknown setting kind `$kind`"))
        name in ("name", "type") &&
            throw(ArgumentError("a setting cannot be called `$name`"))
        return new(name, kind, default, help, label, options)
    end
end

struct BlockType
    name::String
    type::Type
    category::String
    summary::String
    settings::Vector{Setting}
    build::Any          # setting values, in order => block
    values::Function    # block => setting values, in order
end

const LIBRARY = BlockType[]

"""
    register_block!(type; category, summary, settings, build, values)

Make a type of block available to model files and the editor.

`settings` lists its [`Setting`](@ref)s. `build` creates a block from their
values, and `values` does the reverse, returning a tuple in the same order.
A package that defines blocks should call this from its `__init__` function.

```julia
register_block!(Gain; category = "Maths", summary = "Multiplies by a constant",
    settings = [Setting("k", :number, 1.0, "Multiplier")],
    build = k -> Gain(k), values = b -> (b.k,))
```
"""
function register_block!(
        type::Type{<:AbstractBlock}; category, summary, settings = Setting[],
        build, values, name = string(nameof(type)))
    any(t -> t.name == name, LIBRARY) && throw(ArgumentError(
        "a block type named `$name` is already registered"))
    push!(LIBRARY, BlockType(name, type, category, summary, settings, build, values))
    return nothing
end

function find_block_type(name)
    k = findfirst(t -> t.name == name, LIBRARY)
    k === nothing && throw(ArgumentError("unknown block type `$name`"))
    return LIBRARY[k]
end

function find_block_type(block::Subsystem)
    find_block_type(isempty(block.file) ? "Subsystem" : "ModelReference")
end
function find_block_type(block::AbstractBlock)
    k = findfirst(t -> block isa t.type, LIBRARY)
    k === nothing &&
        throw(ArgumentError("blocks of type `$(nameof(typeof(block)))` cannot be " *
                            "saved, because the type is not registered; see `register_block!`"))
    return LIBRARY[k]
end

# At the prompt, a block shows its settings under the names used in the editor and in files.
function Base.show(io::IO, ::MIME"text/plain", block::AbstractBlock)
    k = block isa Subsystem ? nothing : findfirst(t -> block isa t.type, LIBRARY)
    k === nothing && return show(io, block)
    type = LIBRARY[k]
    text(value) = value isa Union{Real, AbstractArray{<:Real}} && !(value isa Bool) ?
                  neat(value) :
                  value == "" ? "(none)" : value == () ? "scalar" : string(value)
    rows = [[setting.name, text(value)]
            for (setting, value) in zip(type.settings, type.values(block))]
    lines = ["$(type.name): $(lowercasefirst(type.summary))"]
    isempty(rows) || append!(lines, ["", table_lines(["Setting", "Value"], rows)...])
    print_lines(io, lines)
end
function Base.show(io::IO, ::MIME"text/plain", block::Subsystem)
    print(
        io, "Subsystem, ", block.runs == "always" ? "always running" :
                           "running when: $(block.runs)",
        ", of ")
    show(io, MIME("text/plain"), block.model)
end

function size_setting(default = ())
    Setting("size", :size, default,
        "Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix"; label = "Signal size")
end

function choice(name, default, options, help, label)
    Setting(name, :choice, default, help; label, options)
end
function limit_settings()
    (
        Setting("lower", :number, -Inf, "Lowest output, or -inf for none";
            label = "Lower limit"),
        Setting("upper", :number, Inf, "Highest output, or inf for none";
            label = "Upper limit"))
end
function reset_setting()
    choice("reset", "none", RESETS,
        "Adds an input that restarts from the initial condition", "Reset when input is")
end
count_setting(name, label) = Setting(name, :parts, 2, "How many"; label)
whole(value) = value isa Integer ? value : throw(ArgumentError("expected a whole number"))

register_block!(Constant; category = "Sources", summary = "Outputs a fixed value",
    settings = [Setting(
        "value", :number, 1.0, "Number, vector or matrix"; label = "Constant value")],
    build = Constant, values = block -> (block.value,))

register_block!(Step; category = "Sources",
    summary = "Switches from one value to another at a set time",
    settings = [
        Setting("time", :number, 1.0, "When it switches, in seconds"; label = "Step time"),
        Setting("before", :number, 0.0, "Value before the switch"; label = "Initial value"),
        Setting("after", :number, 1.0, "Value after the switch"; label = "Final value")],
    build = (time, before, after) -> Step(; time, before, after),
    values = block -> (block.time, block.before, block.after))

register_block!(Sine; category = "Sources", summary = "Outputs a sine wave",
    settings = [
        Setting("amplitude", :number, 1.0, "Height of the wave"; label = "Amplitude"),
        Setting("frequency", :number, 1.0, "In radians per second";
            label = "Frequency (rad/s)"),
        Setting("phase", :number, 0.0, "In radians"; label = "Phase (rad)"),
        Setting("bias", :number, 0.0, "Added to the wave"; label = "Bias")],
    build = (amplitude, frequency, phase, bias) -> Sine(; amplitude, frequency, phase, bias),
    values = block -> (block.amplitude, block.frequency, block.phase, block.bias))

register_block!(
    Gain; category = "Maths", summary = "Multiplies by a constant number or matrix",
    settings = [
        Setting("k", :number, 1.0,
            "Multiplier: a number, or a matrix for a matrix product"; label = "Gain"),
        Setting("size", :size, nothing,
            "Blank for automatic, 3 for a 3-vector, [3, 3] for a matrix";
            label = "Input size")],
    build = (k, size) -> size === nothing ? Gain(k) : Gain(k; size),
    values = block -> (
        block.k, block.k isa Real && block.insize == () ? nothing : block.insize))

register_block!(Sum; category = "Maths", summary = "Adds or subtracts its inputs",
    settings = [
        Setting("signs", :text, "++", "One + or - for each input"; label = "List of signs"),
        size_setting()],
    build = (signs, size) -> Sum(signs; size),
    values = block -> (join(positive ? '+' : '-' for positive in block.plus), block.size))

register_block!(Product; category = "Maths",
    summary = "Multiplies or divides its inputs, element by element",
    settings = [
        Setting("operations", :text, "**", "One * or / for each input";
            label = "List of operations"),
        size_setting()],
    build = (operations, size) -> Product(operations; size),
    values = block -> (
        join(positive ? '*' : '/' for positive in block.multiply), block.size))

register_block!(
    Saturation; category = "Limits and logic", summary = "Limits a signal to a range",
    settings = [
        Setting("lower", :number, -1.0, "Lowest output, or -inf"; label = "Lower limit"),
        Setting("upper", :number, 1.0, "Highest output, or inf"; label = "Upper limit"), size_setting()],
    build = (lower, upper, size) -> Saturation(lower, upper; size),
    values = block -> (block.lower, block.upper, block.size))

register_block!(Integrator; category = "Dynamics", summary = "Adds up its input over time",
    settings = [
        Setting("x0", :number, 0.0, "Starting value, which also sets the signal size";
            label = "Initial condition"),
        limit_settings()..., reset_setting()],
    build = (x0, lower, upper, reset) -> Integrator(x0; lower, upper, reset),
    values = block -> (block.x0, block.lower, block.upper, string(block.reset)))

register_block!(
    TransferFunction; category = "Dynamics", summary = "A linear system in powers of s",
    settings = [
        Setting("num", :number, [1.0], "Highest power of s first";
            label = "Numerator coefficients"),
        Setting("den", :number, [1.0, 1.0], "Highest power of s first";
            label = "Denominator coefficients")],
    build = TransferFunction, values = block -> (block.num, block.den))

function period_setting()
    Setting("period", :number, 0.1, "Seconds between samples"; label = "Sample time (s)")
end

register_block!(ZeroOrderHold; category = "Sampled",
    summary = "Samples its input and holds the value until the next sample",
    settings = [period_setting(), size_setting()],
    build = (period, size) -> ZeroOrderHold(period; size),
    values = block -> (Float64(block.rate.period), block.size))

function trigger_period_setting()
    Setting("period",
        :number,
        0.1,
        "Seconds between samples, or 0 inside a triggered subsystem, to run at each trigger";
        label = "Sample time (s)")
end
register_block!(
    UnitDelay; category = "Sampled", summary = "Outputs its input from one sample earlier",
    settings = [trigger_period_setting(),
        Setting("x0", :number, 0.0, "First output, which also sets the signal size";
            label = "Initial condition")],
    build = (period, x0) -> UnitDelay(period; x0),
    values = block -> (period_of(block.rate), block.x0))

# Short forms that `StateSpace` reads back as the same matrix.
one_number(value) = length(value) == 1 ? only(value) : value
zero_or_all(value) = all(iszero, value) ? 0.0 : one_number(value)

register_block!(StateSpace; category = "Dynamics",
    summary = "A linear system given by the matrices A, B, C and D",
    settings = [
        Setting("A", :number, -1.0,
            "One row and one column for each state, such as [0, 1; -4, -0.8]";
            label = "A"),
        Setting("B", :number, 1.0,
            "One row for each state, one column for each input"; label = "B"),
        Setting("C", :number, 1.0,
            "One row for each output, one column for each state"; label = "C"),
        Setting("D", :number, 0.0,
            "One row for each output, one column for each input; 0 for none"; label = "D"),
        Setting("x0", :number, 0.0, "One value for each state, or one for all";
            label = "Initial conditions")],
    build = (A, B, C, D, x0) -> StateSpace(A, B, C, D; x0),
    values = block -> (one_number(block.A), one_number(block.B), one_number(block.C),
        zero_or_all(block.D), zero_or_all(block.x0)))

parts_block(B, parts) = parts isa Integer ? B(parts) : B(parts...)
parts_value(sizes) = all(isempty, sizes) ? length(sizes) : sizes

register_block!(Mux; category = "Routing", summary = "Joins signals into one vector",
    settings = [Setting(
        "inputs", :parts, 2, "Number of scalars, or a list of sizes such as [[3], []]";
        label = "Number of inputs")],
    build = parts -> parts_block(Mux, parts), values = block -> (parts_value(block.sizes),))

register_block!(Demux; category = "Routing", summary = "Splits a vector into parts",
    settings = [Setting(
        "outputs", :parts, 2, "Number of scalars, or a list of sizes such as [[3], []]";
        label = "Number of outputs")],
    build = parts -> parts_block(Demux, parts), values = block -> (parts_value(block.sizes),))

function scope_block(parts, size, layout, labels)
    parts isa Integer ? Scope(parts; size, layout, labels) :
    size == () ? Scope(parts...; layout, labels) :
    throw(ArgumentError("give the sizes in only one of the two settings"))
end
function scope_parts(block)
    allequal(block.sizes) ? (length(block.sizes), first(block.sizes)) : (block.sizes, ())
end
register_block!(Scope; category = "Viewing", summary = "Plots one or more signals",
    settings = [
        Setting(
            "inputs", :parts, 1, "Number of signals, or a list of sizes such as [[3], []]";
            label = "Number of inputs"),
        Setting(
            "size", :size, (), "Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix";
            label = "Size of each signal"),
        choice(
            "layout", "overlay", LAYOUTS, "All in one plot, or each in its own", "Plots"),
        Setting("labels", :text, "",
            "Such as target, speed. Blank for the names of the signals connected";
            label = "Labels")],
    build = scope_block, values = block -> (
        scope_parts(block)..., block.layout, join(block.labels, ", ")))

# ---- More sources and maths ----

register_block!(
    SignalGenerator; category = "Sources", summary = "Outputs a repeating wave",
    settings = [choice("wave", "square", WAVES, "The shape", "Wave"),
        Setting(
            "amplitude", :number, 1.0, "Half the height of the wave"; label = "Amplitude"),
        Setting("frequency", :number, 1.0, "Cycles per second"; label = "Frequency (Hz)"),
        Setting("width", :number, 0.5,
            "Share of each cycle that a square wave is high, from 0 to 1";
            label = "Width"),
        Setting("bias", :number, 0.0, "Added to the wave"; label = "Bias")],
    build = (wave, amplitude, frequency, width, bias) -> SignalGenerator(
        wave; amplitude, frequency, width, bias),
    values = block -> (
        string(block.wave), block.amplitude, block.frequency, block.width, block.bias))

register_block!(
    Noise; category = "Sources", summary = "Outputs random numbers, the same in every run",
    settings = [
        Setting("deviation", :number, 1.0, "How far the numbers spread";
            label = "Standard deviation"),
        Setting("period", :number, 0.1, "Seconds between new numbers";
            label = "Sample time (s)"),
        Setting("mean", :number, 0.0, "Average of the numbers"; label = "Mean"),
        choice("kind", "normal", NOISES, "How the numbers are spread", "Distribution"),
        Setting(
            "seed", :number, 1, "Use another whole number for each block"; label = "Seed"),
        size_setting()],
    build = (deviation, period, mean, kind, seed, size) -> Noise(
        deviation, period; mean, kind, seed = whole(seed), size),
    values = block -> (block.deviation, Float64(block.rate.period), block.mean,
        block.uniform ? "uniform" : "normal", block.seed, block.size))

register_block!(
    Gravity; category = "Flight", summary = "The acceleration of gravity at an altitude",
    settings = [choice("model", "wgs84", GRAVITIES,
        "wgs84 also needs the latitude in radians; inverse_square is for a round Earth", "Model")],
    build = Gravity, values = block -> (string(block.model),))

register_block!(Atmosphere; category = "Flight",
    summary = "Density, pressure, temperature and speed of sound of the standard atmosphere, up to 84.8 km",
    settings = [Setting("temperature_offset", :number, 0.0,
        "Added to the standard temperature, such as 15 for a hot day"; label = "Temperature offset (K)")],
    build = offset -> Atmosphere(; temperature_offset = offset), values = block -> (block.temperature_offset,))

register_block!(Clock; category = "Sources", summary = "Outputs the time in seconds",
    build = Clock, values = block -> ())

function sized_block(B; category, summary)
    register_block!(B; category, summary, settings = [size_setting()],
        build = size -> B(; size), values = block -> (block.size,))
end
sized_block(Abs; category = "Maths", summary = "The absolute value")
sized_block(Sqrt; category = "Maths", summary = "The square root")

function function_block(B, default, options, summary)
    register_block!(B; category = "Maths", summary,
        settings = [
            choice("function", default, options, "Applied to every element", "Function"),
            size_setting()],
        build = (name, size) -> B(name; size), values = block -> (block.name, block.size))
end
function_block(Trigonometry, "sin",
    ["sin", "cos", "tan", "asin", "acos", "atan", "atan2", "sinh", "cosh", "tanh"],
    "Sine, cosine and other functions of angles in radians")
function_block(MathFunction, "exp",
    ["exp", "log", "log10", "square", "reciprocal", "sign", "floor", "ceil", "round"],
    "Exponential, logarithm, rounding and other functions")

register_block!(MinMax; category = "Maths", summary = "The smallest or largest input",
    settings = [choice("which", "min", ["min", "max"], "Smallest or largest", "Function"),
        count_setting("inputs", "Number of inputs"), size_setting()],
    build = (which, inputs, size) -> MinMax(which; inputs = whole(inputs), size),
    values = block -> (block.largest ? "max" : "min", length(inports(block)), block.size))

register_block!(DotProduct; category = "Maths", summary = "The dot product of two vectors",
    settings = [Setting(
        "n", :parts, 3, "Elements in each vector"; label = "Vector length")],
    build = count -> DotProduct(whole(count)), values = block -> (block.n,))

register_block!(
    CrossProduct; category = "Maths", summary = "The cross product of two 3-vectors",
    build = CrossProduct, values = block -> ())

function names_setting(name, default, label)
    Setting(name, :text, default,
        "Names, with sizes for vectors and matrices, such as position[3], mass"; label)
end

register_block!(Formula; category = "Your own", summary = "Computes a formula you type",
    settings = [
        Setting("expression", :text, "u^2",
            "Such as a * sin(b) + 1, or a > 0 ? a : 0. Separate several with ;";
            label = "Formula"),
        names_setting("inputs", "u", "Inputs")],
    build = (expression, inputs) -> Formula(expression; inputs),
    values = block -> (block.expression, write_signals(block.signals)))

register_block!(JuliaFunction; category = "Your own",
    summary = "Calls a Julia function you have written",
    settings = [
        Setting("function", :function, identity,
            "Name of a function defined at the Julia prompt"; label = "Function name"),
        names_setting("inputs", "u", "Inputs"), names_setting("outputs", "y", "Outputs")],
    build = (func, inputs, outputs) -> JuliaFunction(func; inputs, outputs),
    values = block -> (block.f, write_signals(block.inputs), write_signals(block.outputs)))

# ---- More dynamics and sampled blocks ----

register_block!(
    Derivative; category = "Dynamics", summary = "The rate of change, slightly smoothed",
    settings = [
        Setting("filter", :number, 0.01,
            "Seconds of smoothing. Smaller is more exact but slower";
            label = "Filter time (s)"),
        size_setting()],
    build = (filter, size) -> Derivative(filter; size), values = block -> (
        block.filter, block.size))

function cutoff_setting()
    Setting("cutoff", :number, 10.0, "Faster changes are removed"; label = "Cutoff (rad/s)")
end
register_block!(LowPassFilter; category = "Dynamics",
    summary = "Smooths a signal, removing fast changes",
    settings = [cutoff_setting(),
        Setting(
            "period", :number, 0.0, "Seconds between samples, or 0 for a continuous filter";
            label = "Sample time (s)"),
        size_setting()],
    build = (cutoff, period, size) -> LowPassFilter(cutoff, period; size),
    values = block -> (block.cutoff,
        block.rate isa Periodic ? Float64(block.rate.period) : 0.0, block.size))

register_block!(PID; category = "Control",
    summary = "A PID controller, continuous or sampled, with limits",
    settings = [
        Setting(
            "Kp", :number, 1.0, "Acts on the error itself"; label = "Proportional gain"),
        Setting("Ki", :number, 0.0, "Acts on the error added up over time";
            label = "Integral gain"),
        Setting("Kd", :number, 0.0, "Acts on how fast the error changes";
            label = "Derivative gain"),
        Setting("filter", :number, 100.0, "Smooths the derivative; lower is smoother";
            label = "Derivative filter (rad/s)"),
        Setting("period", :number, 0.0,
            "Seconds between samples, or 0 for a continuous controller";
            label = "Sample time (s)"),
        limit_settings()...,
        choice("anti_windup", "back-calculation", ANTI_WINDUP,
            "How to stop the integral growing at a limit", "Anti-windup"),
        Setting("tracking", :number, 0.0, "For back-calculation, or 0 to choose it";
            label = "Tracking gain (1/s)"), size_setting()],
    build = (Kp, Ki, Kd, filter, period, lower, upper, antiWindup, tracking, size) -> PID(
        Kp, Ki, Kd; filter, period, lower, upper, anti_windup = antiWindup, tracking, size),
    values = block -> (block.kp, block.ki, block.kd, block.filter,
        block.rate isa Periodic ? Float64(block.rate.period) : 0.0, block.lower, block.upper,
        block.anti_windup, block.tracking, block.size))

register_block!(
    TimeDelay; category = "Dynamics", summary = "Outputs its input from some time earlier",
    settings = [Setting("delay", :number, 1.0, "Seconds"; label = "Delay (s)"),
        Setting("x0", :number, 0.0,
            "Output until the delay has passed, which also sets the signal size";
            label = "Initial output")],
    build = (delay, x0) -> TimeDelay(delay; x0), values = block -> (block.delay, block.x0))

register_block!(
    DiscreteIntegrator; category = "Sampled", summary = "Adds up its input at each sample",
    settings = [period_setting(),
        Setting("x0", :number, 0.0, "Starting value, which also sets the signal size";
            label = "Initial condition"),
        choice("method", "forward", METHODS,
            "How the area between samples is found", "Method"),
        limit_settings()..., reset_setting()],
    build = (period, x0, method, lower, upper, reset) -> DiscreteIntegrator(
        period; x0, method, lower, upper, reset),
    values = block -> (
        Float64(block.rate.period), block.x0, block.method, block.lower, block.upper, string(block.reset)))

register_block!(DiscreteTransferFunction; category = "Sampled",
    summary = "A sampled linear system in powers of z",
    settings = [
        Setting("num", :number, [1.0], "Highest power of z first";
            label = "Numerator coefficients"),
        Setting("den", :number, [1.0, -0.5], "Highest power of z first";
            label = "Denominator coefficients"), trigger_period_setting()],
    build = DiscreteTransferFunction, values = block -> (
        block.system.num, block.system.den, period_of(block.rate)))

stateSpace = find_block_type("StateSpace")
register_block!(DiscreteStateSpace; category = "Sampled",
    summary = "A sampled linear system given by A, B, C and D",
    settings = [Setting("A", :number, 0.5, stateSpace.settings[1].help);
                stateSpace.settings[2:end]; trigger_period_setting()],
    build = (A, B, C, D, x0, period) -> DiscreteStateSpace(A, B, C, D, period; x0),
    values = block -> (stateSpace.values(block.system)..., period_of(block.rate)))

# ---- Limits, logic and tables ----

register_block!(RateLimiter; category = "Limits and logic",
    summary = "Limits how fast a signal can change",
    settings = [
        Setting("falling", :number, -1.0,
            "Fastest fall per second, 0 or less"; label = "Falling rate"),
        Setting("rising", :number, 1.0, "Fastest rise per second, 0 or more";
            label = "Rising rate"), size_setting()],
    build = (falling, rising, size) -> RateLimiter(falling, rising; size), values = block -> (
        block.falling, block.rising, block.size))

register_block!(
    DeadZone; category = "Limits and logic", summary = "Outputs zero for small inputs",
    settings = [Setting("lower", :number, -0.5, "Where the zone starts"; label = "Start"),
        Setting("upper", :number, 0.5, "Where the zone ends"; label = "End"), size_setting()],
    build = (lower, upper, size) -> DeadZone(lower, upper; size), values = block -> (
        block.lower, block.upper, block.size))

register_block!(Quantiser; category = "Limits and logic",
    summary = "Rounds to steps, like a sensor with a limited resolution",
    settings = [
        Setting("interval", :number, 0.1, "The size of a step"; label = "Interval"),
        size_setting()],
    build = (interval, size) -> Quantiser(interval; size), values = block -> (
        block.interval, block.size))

register_block!(Relay; category = "Limits and logic",
    summary = "Switches on at one value and off at a lower one",
    settings = [
        Setting("on_point", :number, 1.0,
            "Turns on when the input rises to this"; label = "Switch on at"),
        Setting("off_point", :number, 0.0,
            "Turns off when the input falls to this"; label = "Switch off at"),
        Setting("on_value", :number, 1.0, "Output while on"; label = "Output when on"),
        Setting("off_value", :number, 0.0, "Output while off"; label = "Output when off"), size_setting()],
    build = (onPoint, offPoint, onValue, offValue, size) -> Relay(
        onPoint, offPoint; on_value = onValue, off_value = offValue, size),
    values = block -> (
        block.on_point, block.off_point, block.on_value, block.off_value, block.size))

register_block!(
    Backlash; category = "Limits and logic", summary = "The play in gears or a linkage",
    settings = [
        Setting("width", :number, 1.0, "The whole gap"; label = "Width"), size_setting()],
    build = (width, size) -> Backlash(width; size), values = block -> (
        block.width, block.size))

register_block!(Switch; category = "Limits and logic",
    summary = "Passes on one of two inputs, chosen by a third",
    settings = [
        Setting("threshold", :number, 0.5,
            "The first input is used while control is at least this"; label = "Threshold"),
        size_setting()],
    build = (threshold, size) -> Switch(threshold; size), values = block -> (
        block.threshold, block.size))

register_block!(
    Compare; category = "Limits and logic", summary = "Compares two inputs, giving 1 or 0",
    settings = [
        choice("operator", ">", ["==", "!=", "<", "<=", ">", ">="],
            "First input compared with the second", "Operator"),
        size_setting()],
    build = (operator, size) -> Compare(operator; size), values = block -> (
        block.operator, block.size))

register_block!(Logic; category = "Limits and logic",
    summary = "Combines true (1) and false (0) signals",
    settings = [
        choice("operator", "and", LOGIC, "How the inputs are combined", "Operator"),
        count_setting("inputs", "Number of inputs")],
    build = (operator, inputs) -> Logic(operator; inputs = whole(inputs)),
    values = block -> (
        string(block.operator), block.operator === :not ? 2 : length(inports(block))))

function outside_setting()
    choice("outside", "hold", OUTSIDE,
        "Hold the end value, or continue the line", "Beyond the table")
end
outside_value(block) = block.extrapolate ? "extrapolate" : "hold"

register_block!(Lookup1D; category = "Tables", summary = "Reads a value from a table",
    settings = [
        Setting("x", :number, [0.0, 1.0, 2.0], "Increasing input values"; label = "Inputs"),
        Setting("values", :number, [0.0, 1.0, 4.0],
            "One output for each input"; label = "Outputs"), outside_setting(), size_setting()],
    build = (x, values, outside, size) -> Lookup1D(x, values; outside, size),
    values = block -> (block.x, block.values, outside_value(block), block.size))

register_block!(
    Lookup2D; category = "Tables", summary = "Reads a value from a table with two inputs",
    settings = [
        Setting("x", :number, [0.0, 1.0], "Increasing values, one for each row";
            label = "Row inputs (x)"),
        Setting("y", :number, [0.0, 1.0], "Increasing values, one for each column";
            label = "Column inputs (y)"),
        Setting("table", :number, [0.0 0.0; 0.0 1.0],
            "A matrix, such as [0, 1; 2, 3]"; label = "Outputs"), outside_setting()],
    build = (x, y, table, outside) -> Lookup2D(x, y, table; outside),
    values = block -> (block.x, block.y, block.table, outside_value(block)))

# ---- Routing, subsystems and viewing ----

register_block!(Selector; category = "Routing", summary = "Picks elements out of a vector",
    settings = [
        Setting(
            "indices", :number, 1, "Element numbers, such as [3, 1]"; label = "Elements"),
        Setting("n", :parts, 3, "Elements in the input"; label = "Input length")],
    build = (indices, count) -> Selector(indices, whole(count)), values = block -> (
        one_number(block.indices), block.n))

register_block!(
    BusCreator; category = "Routing", summary = "Joins named signals into a bus",
    settings = [names_setting("signals", "a, b", "Signals")],
    build = BusCreator, values = block -> (write_signals(block.signals),))

register_block!(
    BusSelector; category = "Routing", summary = "Takes signals out of a bus by name",
    settings = [names_setting("signals", "a, b", "Signals in the bus"),
        Setting("select", :text, "", "Names to output, or blank for all";
            label = "Selected signals")],
    build = BusSelector,
    values = block -> (write_signals(block.signals),
        block.selected == block.signals ? "" : join(first.(block.selected), ", ")))

register_block!(Goto; category = "Routing",
    summary = "Sends a signal to From blocks with the same tag, without a wire",
    settings = [Setting("tag", :text, "A", "Any text, such as airspeed"; label = "Tag"),
        choice("scope", "local", SCOPES,
            "local: From blocks in the same diagram. global: anywhere in the model",
            "Where the tag can be used"), size_setting()],
    build = (tag, scope, size) -> Goto(tag; scope, size), values = block -> (
        block.tag, block.scope, block.size))
register_block!(From; category = "Routing",
    summary = "Receives the signal of the Goto block with the same tag",
    settings = [
        Setting("tag", :text, "A", "The tag of a Goto block"; label = "Tag"), size_setting()],
    build = (tag, size) -> From(tag; size), values = block -> (block.tag, block.size))

sized_block(Inport; category = "Subsystems", summary = "An input of a subsystem, or of the whole model")
sized_block(Outport; category = "Subsystems", summary = "An output of a subsystem, or of the whole model")

# The contents of a subsystem are not settings; model files treat them separately.
function running_settings()
    (
        choice("runs",
            "always",
            RUNS,
            "enabled: while the enable input is above 0. rising, falling, either: once each time the trigger input crosses 0 that way",
            "Runs"),
        choice("states", "held", HELD,
            "If enabled: whether states are held or start afresh when it is enabled again",
            "States when enabled again"),
        choice("outputs", "held", HELD,
            "If enabled: whether outputs are held or become 0 while it is off",
            "Outputs while off"))
end
function example_subsystem(runs, states, outputs)
    model = Model("subsystem")
    add!(model, "in1", Inport())
    add!(model, "out1", Outport())
    return Subsystem(connect!(model, "in1.out" => "out1.in"); runs, states, outputs)
end
register_block!(Subsystem; category = "Subsystems", summary = "A diagram inside a block",
    settings = [running_settings()...], build = example_subsystem, values = block -> (
        block.runs, block.states, block.outputs))
# Building it needs to know where the file is, so model files treat that separately too.
register_block!(Subsystem; name = "ModelReference", category = "Subsystems",
    summary = "A model from a file of its own, which many models can use",
    settings = [
        Setting("file", :text, "", "Such as engine.toml, in the same folder as this model";
            label = "Model file"),
        Setting("variables", :variables, Dict{String, Any}(),
            "New values for variables of that model, such as mass = 5, K = Kp";
            label = "Variables"),
        running_settings()...],
    build = (file, variables, runs, states, outputs) -> Subsystem(
        Model("model"); runs, states, outputs, file, variables),
    values = block -> (
        block.file, block.variables, block.runs, block.states, block.outputs))

register_block!(ToWorkspace; category = "Viewing",
    summary = "Stores a signal in a Julia variable after a run",
    settings = [
        Setting(
            "variable", :text, "signal", "Holds time and values"; label = "Variable name"),
        size_setting()],
    build = (variable, size) -> ToWorkspace(variable; size), values = block -> (
        block.variable, block.size))

# ---- The world outside the model ----

function rate_setting(default = 0.02)
    Setting(
        "period", :number, default, "Seconds between samples"; label = "Sample time (s)")
end
function port_setting(default)
    Setting("port", :number, default, "Of UDP, from 1 to 65535"; label = "Port")
end
function address_setting(help = "127.0.0.1 is this computer")
    Setting("address", :text, "127.0.0.1", help; label = "Address")
end
function packet_settings()
    (choice("format", "float64", PACKETS, "How each number is written", "Format"),
        choice("byte_order", "little", ["little", "big"],
            "Which byte of a number comes first", "Byte order"))
end
byte_order(block) = block.big_endian ? "big" : "little"

register_block!(Keyboard; category = "Live",
    summary = "A control moved with two keys while the model runs",
    settings = [
        Setting("increase", :text, "ArrowUp",
            "A letter, digit, Space, or a name such as ArrowRight or PageUp";
            label = "Key to increase"),
        Setting("decrease", :text, "ArrowDown", "As above"; label = "Key to decrease"),
        Setting(
            "rate", :number, 2.0, "Change per second while a key is held"; label = "Rate"),
        choice("released", "return", ["return", "stay"],
            "return: back to the initial value, like a stick. stay: like a throttle", "When released"),
        Setting("x0", :number, 0.0, "Where it starts"; label = "Initial value"),
        Setting("lower", :number, -1.0, "Lowest output"; label = "Lower limit"),
        Setting("upper", :number, 1.0, "Highest output"; label = "Upper limit"), rate_setting()],
    build = (increase, decrease, rate, released, x0, lower, upper, period) -> Keyboard(
        increase, decrease; rate, centre = released == "return", x0, lower, upper, period),
    values = block -> (
        block.increase, block.decrease, block.speed,
        block.centre ? "return" : "stay", block.x0, block.lower,
        block.upper, Float64(block.rate.period)))

register_block!(
    Joystick; category = "Live", summary = "Reads a joystick, gamepad or USB transmitter",
    settings = [
        Setting(
            "axes", :number, 4, "How many to read, from -1 to 1"; label = "Number of axes"),
        Setting("buttons", :number, 4, "How many to read, 1 while pressed";
            label = "Number of buttons"),
        Setting("number", :number, 1, "Which one, if there are several"; label = "Device"),
        Setting("dead_zone", :number, 0.05,
            "This close to the centre counts as 0"; label = "Dead zone"),
        rate_setting()],
    build = (axes, buttons, number, deadZone, period) -> Joystick(
        period; axes = whole(axes), buttons = whole(buttons),
        number = whole(number), dead_zone = deadZone),
    values = block -> (block.axes, block.buttons, block.number,
        block.dead_zone, Float64(block.rate.period)))

register_block!(
    UDPSend; category = "Live", summary = "Sends a signal to another program or computer",
    settings = [address_setting(), port_setting(5000),
        packet_settings()..., rate_setting(), size_setting()],
    build = (address, port, format, order, period, size) -> UDPSend(
        address, whole(port); format, big_endian = order == "big", period, size),
    values = block -> (
        block.address, block.port, string(block.format), byte_order(block),
        Float64(block.rate.period), block.size))

register_block!(UDPReceive; category = "Live",
    summary = "Receives a signal from another program or computer",
    settings = [port_setting(5001), packet_settings()...,
        Setting("x0", :number, 0.0,
            "Output until data arrives, which also sets the signal size";
            label = "Initial output"), rate_setting(),
        address_setting("0.0.0.0 to receive from other computers too")],
    build = (port, format, order, x0, period, address) -> UDPReceive(
        whole(port); format, big_endian = order == "big", x0, period, address),
    values = block -> (
        block.port, string(block.format), byte_order(block), block.x0,
        Float64(block.rate.period), block.address))

register_block!(
    FlightGear; category = "Flight", summary = "Shows the aircraft in 3D in FlightGear",
    settings = [
        Setting("latitude", :number, 37.6189,
            "Of the point north = 0, east = 0, in degrees"; label = "Latitude"),
        Setting("longitude", :number, -122.375,
            "In degrees, negative to the west"; label = "Longitude"),
        address_setting(), port_setting(5500), rate_setting()],
    build = (latitude, longitude, address, port, period) -> FlightGear(
        latitude, longitude; address, port = whole(port), period),
    values = block -> (block.latitude, block.longitude, block.address,
        block.port, Float64(block.rate.period)))

register_block!(FlightGearControls; category = "Flight",
    summary = "The controls that a pilot moves in FlightGear",
    settings = [port_setting(5501), rate_setting()],
    build = (port, period) -> FlightGearControls(whole(port); period),
    values = block -> (block.port, Float64(block.rate.period)))

register_block!(ArduPilot; category = "Flight",
    summary = "Lets ArduPilot's simulator (SITL) fly the model",
    settings = [
        Setting(
            "channels", :number, 8, "How many servo outputs to use"; label = "Channels"),
        choice("output", "pwm", SERVO_OUTPUTS,
            "pwm: 1000 to 2000 µs. scaled: -1 to 1", "Output"),
        rate_setting(0.0025), port_setting(9002),
        Setting("wait", :number, 60.0, "Before the run gives up";
            label = "Seconds to wait for ArduPilot"),
        Setting("address", :text, "0.0.0.0",
            "Where to listen; 127.0.0.1 for this computer only";
            label = "Address")],
    build = (channels, output, period, port, wait, address) -> ArduPilot(
        period; channels = whole(channels), output, port = whole(port), wait, address),
    values = block -> (block.channels, block.scaled ? "scaled" : "pwm",
        Float64(block.rate.period), block.port, block.wait, block.address))

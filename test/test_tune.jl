module TuneTests

# The gains found by `tune`, against answers calculated by hand.
using Embody, Test
import Random

const EXAMPLES = joinpath(pkgdir(Embody), "examples")
const FOLDER = mktempdir()

# Write a model file in which a controller drives a plant to a target of 1.
function loop_file(name, controller, plant; variables = "Kp = 1.0", target = "", extra = "")
    path = joinpath(FOLDER, "$name.toml")
    write(path, """
    format_version = 1
    name = "$name"

    [variables]
    $variables

    [[blocks]]
    name = "target"
    type = "Constant"
    value = 1.0

    [[blocks]]
    name = "error"
    type = "Sum"
    signs = "+-"

    [[blocks]]
    name = "controller"
    $controller

    [[blocks]]
    name = "plant"
    $plant

    [[connections]]
    from = "target.out"
    to = "error.in1"

    [[connections]]
    from = "plant.out"
    to = "error.in2"

    [[connections]]
    from = "error.out"
    to = "controller.in"

    [[connections]]
    from = "controller.out"
    to = "plant.in"
    $extra
    """)
    return path
end
const GAIN = "type = \"Gain\"\nk = { param = \"Kp\" }"
const RANGE = ["Kp" => (0.1, 100)]

@testset "without the packages, the message says what to install" begin
    code = """
        using Embody
        try
            tune("any.toml", ["Kp" => (1, 2)]; goals = [DiskMargin("u"; min = 1)])
        catch err
            print(sprint(showerror, err))
        end"""
    # Only this environment, without the packages of these tests.
    said = read(`$(Base.julia_cmd()) --startup-file=no --project=$(Base.active_project()) -e $code`, String)
    @test occursin("using NOMAD, RobustAndOptimalControl", said)
end

using NOMAD: NOMAD
using RobustAndOptimalControl: RobustAndOptimalControl

# y' = Kp (1 - y): y = 1 - exp(-Kp t), and the plant's input is largest at the start, Kp.
const INTEGRATOR = loop_file("integrator", GAIN, "type = \"Integrator\"")

@testset "the best gain between two goals" begin
    # Settling takes log(50) / Kp, and it is best where both goals are equally far from their limits.
    settling_s, largest = 2.0, 8.0
    before = read(INTEGRATOR)
    state = copy(Random.default_rng())
    find(; options...) = tune(INTEGRATOR, RANGE; stop = 60, searches = 1, trials = 80,
        goals = [SettlingTime("plant.out"; max = settling_s, final = 1),
            SignalLimit("controller.out"; max = largest)], options...)
    result = find()
    @test result["Kp"] ≈ sqrt(largest * log(50) / settling_s) rtol = 0.01
    @test result[:Kp] == result["Kp"] == result.parameters.Kp
    @test result.met && result.hard_met
    @test result.goals[1].value ≈ log(50) / result["Kp"] rtol = 0.01
    @test result.goals[2].value ≈ result["Kp"] rtol = 1e-6
    @test isempty(result.notes) && 40 <= result.trials <= 100

    @test find().gains == result.gains              # the same seed
    @test find(seed = 5)["Kp"] ≈ result["Kp"] rtol = 0.01
    @test read(INTEGRATOR) == before
    @test copy(Random.default_rng()) == state       # the caller's random numbers
    out = simulate(INTEGRATOR; parameters = result.parameters, stop = 60)
    @test step_info(out, "plant.out"; final = 1).settling_time == result.goals[1].value
    text = sprint(show, MIME("text/plain"), result)
    @test occursin("all goals met", text) && occursin("at most 2 s", text)
    @test_throws "`Ki` was not tuned" result["Ki"]
end

@testset "the first search starts from the model file" begin
    path = loop_file("start", GAIN, "type = \"Integrator\""; variables = "Kp = 10.0")
    goals = [SignalLimit("controller.out"; max = 5)]
    place(limits) = only(Embody.place_in_file(Embody.TuningProblem(
        path, ["Kp" => limits], goals, [], nothing, (;), nothing, (;))))
    @test place((1, 100)) ≈ 0.5                       # by ratios
    @test place((-10, 30)) ≈ 0.5
    @test place((20, 100)) == 0 && place((1, 5)) == 1  # outside the range
    @test place((-20, -10)) == 1
    # The best of several searches, each from its own place.
    result = tune(path, RANGE; stop = 60, searches = 4, trials = 40,
        goals = [SettlingTime("plant.out"; max = 2, final = 1),
            SignalLimit("controller.out"; max = 8)])
    @test result["Kp"] ≈ sqrt(8 * log(50) / 2) rtol = 0.01
    @test 40 < result.trials <= 160
end

@testset "hard goals come first" begin
    # The input may reach 5, so settling cannot take less than log(50) / 5 s = 0.78 s.
    result = tune(INTEGRATOR, RANGE; stop = 60, searches = 1, trials = 100,
        goals = [SettlingTime("plant.out"; max = 0.1, final = 1)],
        hard = [SignalLimit("controller.out"; max = 5)])
    @test result["Kp"] ≈ 5 rtol = 0.01
    @test result["Kp"] <= 5 * (1 + 1e-9)
    @test !result.met && result.hard_met
    @test [row.met for row in result.goals] == [false, true]
    @test occursin("not all goals met", sprint(show, MIME("text/plain"), result))
end

@testset "a goal that cannot be met is reported" begin
    result = tune(INTEGRATOR, ["Kp" => (0.1, 2)]; stop = 60, searches = 1, trials = 40,
        hard = [RiseTime("plant.out"; max = 0.1, final = 1)])
    @test result["Kp"] ≈ 2 rtol = 0.01                # as near as the range allows
    @test result.goals[1].value ≈ log(9) / result["Kp"] rtol = 0.01
    @test !result.met && !result.hard_met
    @test occursin("failed", sprint(show, MIME("text/plain"), result))
    @test any(contains("end of its range"), result.notes)
    # Too short a run to settle at all.
    result = tune(INTEGRATOR, ["Kp" => (0.1, 1)]; stop = 1, searches = 1, trials = 20,
        goals = [SettlingTime("plant.out"; max = 5, final = 1)])
    @test isnan(result.goals[1].value) && !result.met
    @test occursin("not reached", sprint(show, MIME("text/plain"), result))
end

@testset "overshoot" begin
    # s (s + 1) with the gain Kp has the damping 1 / (2 sqrt(Kp)).
    path = loop_file("second_order", GAIN, "type = \"TransferFunction\"\nnum = [1.0]\nden = [1.0, 1.0, 0.0]")
    # Rising in less time takes more overshoot, so the limit of 10% decides.
    result = tune(path, RANGE; stop = 40, searches = 1, trials = 100,
        goals = [RiseTime("plant.out"; max = 0.1, final = 1)],
        hard = [Overshoot("plant.out"; max = 10, final = 1)])
    damping = -log(0.1) / hypot(pi, log(0.1))
    @test result["Kp"] ≈ 1 / (2damping)^2 rtol = 0.01
    @test result.goals[2].value ≈ 10 rtol = 0.01
end

# The disk margin from its definition, 2 / max |S - T|, on a fine grid of frequencies.
function disk_by_hand(loop, frequencies_radps)
    2 / maximum(
        w -> abs((1 - loop(w)) / (1 + loop(w))), frequencies_radps)
end

@testset "disk margin of a continuous loop" begin
    path = loop_file("disk", GAIN, "type = \"TransferFunction\"\nnum = [1.0]\nden = [1.0, 1.0, 0.0]")
    result = tune(path, RANGE; stop = 20, searches = 1, trials = 100,
        goals = [RiseTime("plant.out"; max = 0.1, final = 1)],
        hard = [DiskMargin("controller.out"; min = 0.8)])
    Kp = result["Kp"]
    grid = exp10.(range(-3, 3, 20_001))
    margin = disk_by_hand(w -> Kp / (complex(0, w) * complex(1, w)), grid)
    @test result.goals[2].value ≈ margin rtol = 1e-6
    @test margin ≈ 0.8 rtol = 0.01                    # the most speed that the margin allows
end

@testset "disk margin of a sampled loop" begin
    # An integrator behind a controller that samples every 0.1 s: L = 0.1 Kp / (z - 1), unstable from Kp = 20.
    path = loop_file("sampled", GAIN, "type = \"Integrator\"")
    text = replace(read(path, String), "to = \"plant.in\"" => """
        to = "hold.in"

        [[connections]]
        from = "hold.out"
        to = "plant.in"

        [[blocks]]
        name = "hold"
        type = "ZeroOrderHold"
        period = 0.1
        """)
    write(path, text)
    result = tune(path, RANGE; stop = 5, searches = 1, trials = 100,
        goals = [RiseTime("plant.out"; max = 0.01, final = 1)],
        hard = [DiskMargin("controller.out"; min = 1.5)])
    Kp = result["Kp"]
    margin = disk_by_hand(w -> 0.1Kp / (cis(0.1w) - 1), range(1e-3, pi / 0.1, 20_001))
    @test result.goals[2].value ≈ margin rtol = 1e-6
    # At half the sampling rate, z = -1, so the margin is 2 (2 - 0.1 Kp) / (2 + 0.1 Kp).
    @test Kp ≈ 20 * (2 - 1.5) / (2 + 1.5) rtol = 0.01
end

@testset "never an unstable loop" begin
    # y' = y + Kp (1 - y) is stable only for Kp above 1, while a small input asks for less.
    path = loop_file("unstable", GAIN, "type = \"TransferFunction\"\nnum = [1.0]\nden = [1.0, -1.0]")
    goals = [SignalLimit("controller.out"; min = -0.5, max = 0.5, to = 0)]
    result = tune(path, RANGE; stop = 1, searches = 1, trials = 100, goals)
    @test 1 - 1e-6 <= result["Kp"] <= 1.05
    @test !result.met
    @test_throws "the linear model is unstable" tune(
        path, ["Kp" => (0.1, 0.9)]; stop = 1, searches = 1, trials = 20, goals)

    # Also where the unstable part is one that no goal looks at.
    aside = """
    [[blocks]]
    name = "aside"
    type = "TransferFunction"
    num = [1.0]
    den = [1.0, -0.1]

    [[connections]]
    from = "target.out"
    to = "aside.in"
    """
    path = loop_file("hidden", GAIN, "type = \"Integrator\""; extra = aside)
    @test_throws "the linear model is unstable" tune(path, RANGE; stop = 1, searches = 1,
        trials = 20, goals = [DiskMargin("controller.out"; min = 1)])

    # A position that adds up the speed is not unstable, though its pole is at 0.
    path = loop_file("position", GAIN, "type = \"Integrator\"";
        extra = replace(aside, "den = [1.0, -0.1]" => "den = [1.0, 0.0]"))
    @test tune(path, RANGE; stop = 1, searches = 1, trials = 20,
        goals = [DiskMargin("controller.out"; min = 1)]).met
end

@testset "a run that cannot finish" begin
    # y' = y^2 + 2 - Kp y goes to infinity unless Kp^2 is above 8. At the start, the linear
    # model has the pole -Kp, so only the run shows this.
    path = joinpath(FOLDER, "escape.toml")
    write(path, """
    format_version = 1
    name = "escape"

    [variables]
    Kp = 1.0

    [[blocks]]
    name = "growth"
    type = "Formula"
    expression = "u^2 + 2"

    [[blocks]]
    name = "damping"
    type = "Gain"
    k = { param = "Kp" }

    [[blocks]]
    name = "rate"
    type = "Sum"
    signs = "+-"

    [[blocks]]
    name = "y"
    type = "Integrator"

    [[connections]]
    from = "rate.out"
    to = "y.in"

    [[connections]]
    from = "y.out"
    to = "growth.u"

    [[connections]]
    from = "y.out"
    to = "damping.in"

    [[connections]]
    from = "growth.out"
    to = "rate.in1"

    [[connections]]
    from = "damping.out"
    to = "rate.in2"
    """)
    goals = [SignalLimit("y.out"; max = 1.2)]
    @test_throws "simulation failed" tune(
        path, ["Kp" => (0.5, 2)]; stop = 20, searches = 1, trials = 20, goals)
    result = tune(path, ["Kp" => (0.5, 10)]; stop = 20, searches = 1, trials = 40, goals)
    @test result.met && result["Kp"] > sqrt(8)
end

@testset "a ready model, with a sampled controller and a limit" begin
    path = joinpath(EXAMPLES, "digital_motor_control.toml")
    result = tune(path, (Kp = (0.01, 100), Ki = (0.01, 100)); stop = 0.95, searches = 1,
        goals = [SettlingTime("motor.speed"; max = 0.3, from = 0.1, final = 100),
            Overshoot("motor.speed"; max = 5, from = 0.1, final = 100)],
        hard = [DiskMargin("controller.voltage"; min = 1.0)])
    @test result.met
    @test keys(result) == ["Kp", "Ki"]
    # The same margin at each call, also in an ill-conditioned case such as this one.
    loop = linearise(path, linio("controller.voltage", "looptransfer");
        parameters = (Kp = 0.52, Ki = 2.76))
    margins = [Embody.disk_margin(loop) for _ in 1:20]
    @test maximum(margins) - minimum(margins) < 1e-7
end

@testset "mistakes" begin
    goals = [SignalLimit("controller.out"; max = 5)]
    try_tune(; path = INTEGRATOR, ranges = RANGE, options...) = tune(
        path, ranges; stop = 1, searches = 1, trials = 10, options...)
    @test_throws "at least one goal" try_tune()
    @test_throws "no variable `K`" try_tune(; ranges = ["K" => (1, 2)], goals)
    @test_throws "lower one first" try_tune(; ranges = ["Kp" => (2, 1)], goals)
    @test_throws "lower one first" try_tune(; ranges = ["Kp" => (0, Inf)], goals)
    @test_throws "named twice" try_tune(; ranges = ["Kp" => (1, 2), "Kp" => (1, 3)], goals)
    @test_throws "both tuned and given" try_tune(; goals, parameters = (Kp = 1,))
    @test_throws "no signal named `speed`" try_tune(;
        goals = [SignalLimit("speed"; max = 1)])
    @test_throws "no signal named `speed`" try_tune(;
        goals = [DiskMargin("speed"; min = 1)])
    @test_throws "no step to measure" try_tune(;
        goals = [RiseTime("plant.out"; max = 1, final = 0)])
    @test_throws "needs a single number" try_tune(;
        path = joinpath(EXAMPLES, "motor_speed.toml"), goals = [SignalLimit("speed.in"; max = 1)])
    @test_throws "positive number" SettlingTime("y"; max = 0, final = 1)
    @test_throws "positive number" DiskMargin("y"; min = 0)
    @test_throws "`min` below `max`" SignalLimit("y"; min = 2, max = 1)
    @test_throws "needs a `min`" SignalLimit("y")
    # A signal outside the loop has no margin, which must not look like a good one.
    result = try_tune(; goals = [DiskMargin("target.out"; min = 1)])
    @test !result.met && any(contains("does not come back"), result.notes)
end

@testset "how signal limits are scored" begin
    path = INTEGRATOR
    result = simulate(path; stop = 10)                # controller.out goes from 1 to 0
    score(; limits...) = last(Embody.measure_goal(SignalLimit("controller.out"; limits...), result))
    @test score(max = 2) ≈ 0.5
    @test score(max = 0.5) ≈ 2
    @test score(min = -1, max = 1) ≈ 1
    @test score(min = 0.5) > 1 > score(min = -0.5)
    @test score(min = 0.5, to = 0.1) < 1
end

end

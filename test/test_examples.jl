module ExampleTests

# Every script in examples/features runs, gives the right answer, and can show its plot.
using Embody, Test
include("quietly.jl")

const FOLDER = joinpath(pkgdir(Embody), "examples", "features")
const SCRIPTS = filter(endswith(".jl"), readdir(FOLDER))

const CHECKS = Dict(
    "01_first_model.jl" =>
        example -> isapprox(example.out["speed"][end], 24; rtol = 0.001) &&
                   example.again["speed"] == example.out["speed"],
    "02_plot_and_measure.jl" =>
        example -> isapprox(example.strongest_hz, 1 / pi; rtol = 0.1) &&
                   isapprox(example.info.overshoot, 100exp(-pi * 0.1 / sqrt(0.99)); rtol = 0.1),
    "03_solvers.jl" =>
        example -> length(example.stiff.time) < 500 &&
                   all(result -> isapprox(result["y"][end], example.exact; atol = 1e-4),
            (
                example.usual, example.stiff, example.fixed)),
    "04_trim.jl" =>
        example -> isapprox(example.trimPoint["thrust"], example.thrustByHand_n; rtol = 1e-6) &&
                   isapprox(example.out["speed"][end], 60; atol = 1e-4),
    "05_linearise.jl" =>
        example -> isapprox(prod(example.hanging.poles), 9.81; rtol = 1e-4) &&
                   isapprox(prod(example.upright.poles), -9.81; rtol = 1e-4) &&
                   isapprox(example.toRate.C, [1 0]; atol = 1e-6),
    "06_bode.jl" =>
        example -> isapprox(example.phaseMargin_deg, margin_by_hand(); atol = 0.1) &&
                   isnan(example.gainMargin_db),
    "07_step_response.jl" =>
        example -> isapprox(
            maximum(example.response.response), 1 +
                                                exp(-pi * 1 / sqrt(1.5)); atol = 1e-3),
    "08_pid_control.jl" =>
        example -> maximum(example.good["temperature"]) < 66 < 80 <
                   maximum(example.bad["temperature"]) &&
                   isapprox(example.good["temperature"][end], 60; atol = 0.1),
    "09_sampled_control.jl" =>
        example -> isapprox(example.out["speed"][end], 100; atol = 0.1) &&
                   example.changes("smooth.out") <= 40 < 100 < example.changes("pid.out"),
    "10_own_calculations.jl" =>
        example -> isapprox(example.out.time[example.k], 15; atol = 0.1) &&
                   isapprox(
            maximum(example.out["L"]), 0.5 * example.air_density(2000) * 60^2 * 16 *
                                       1.5; rtol = 0.01),
    "11_subsystems_and_tags.jl" =>
        example -> isapprox(example.out["y"][end], 1; atol = 0.02),
    "12_enabled_and_triggered.jl" =>
        example -> isapprox(example.out["total"][end], 2; atol = 1e-5) &&
                   isapprox(example.out["last_start"][end], 2.5; atol = 1e-5),
    "13_reusable_model.jl" =>
        example -> isapprox(example.out["a"][end], 1 - exp(-4); atol = 1e-5) &&
                   isapprox(example.out["b"][end], 1 - exp(-1); atol = 1e-5),
    "14_input_data.jl" =>
        example -> isapprox(
            example.calm["pitch_rate"][findlast(<=(4), example.calm.time)], 0.02 * 10 /
                                                                            9; atol = 3e-3) &&
                   example.out["pitch_rate"] != example.calm["pitch_rate"],
    "15_new_block.jl" =>
        example -> isapprox(example.period_s, 2pi * sqrt(1 / 9.81); rtol = 0.002),
    "16_parameter_study.jl" =>
        example -> length(example.study) == 4 &&
                   all(((_, result),) -> isapprox(result["motor.out"][end], 10; rtol = 0.02), example.study),
    "17_generate_c.jl" =>
        example -> occursin("#include <math.h>", example.source) &&
                   occursin("use a DiscreteIntegrator", example.reason),
    "18_sil_test.jl" => example -> example.result.passed,
    "19_stop_and_continue.jl" =>
        example -> isapprox(example.joined["level"][end], example.atOnce["level"][end]; atol = 1e-6),
    "20_expressions_and_air.jl" =>
        example -> isapprox(example.out["speed"][end],
            fall_by_hand(example.out["altitude"][end]); rtol = 0.03) &&
                   example.fastest_mps > 1.4 * example.out["speed"][end],
    "21_real_time.jl" => example -> isapprox(example.out["level"][end], 1; atol = 0.1),
    "22_external_simulator.jl" =>
        example -> isapprox(example.out["x"][end], example.cart.position_m; atol = 1e-12) &&
                   isapprox(example.cart.position_m, 1; atol = 0.15),
    "23_tune.jl" => example -> example.result.met && length(example.study) == 2)

# The speed at which the drag equals the weight.
fall_by_hand(altitude) = sqrt(2 * 80 * 9.80 / (1.225 * exp(-altitude / 9500) * 0.7))

# The loop is (1.2 s + 3) / s * 20 / (s + 20) * (4 s + 6) / (s^2 + 3 s + 9).
function margin_by_hand()
    loop(w) = (
        s = complex(0, w); (1.2s + 3) / s * 20 / (s + 20) * (4s + 6) / (s^2 + 3s + 9))
    low, high = 1.0, 100.0
    for _ in 1:60
        middle = (low + high) / 2
        abs(loop(middle)) > 1 ? (low = middle) : (high = middle)
    end
    return 180 + rad2deg(angle(loop(low)))
end

has_compiler() =
    try
        Embody.find_c_compiler()
        true
    catch err
        err isa ArgumentError || rethrow()
        false
    end

@test Set(SCRIPTS) == Set(keys(CHECKS))
list = read(joinpath(FOLDER, "README.md"), String)
@test all(name -> occursin("]($name)", list), SCRIPTS)

# The menu without its last command, which shows it and waits for a key.
const MENU = Module(:Menu)
Base.include(line -> line == :(example_menu()) ? nothing : line, MENU,
    joinpath(dirname(FOLDER), "menu.jl"))

# These define a type of block without registering it, so the editor cannot show their models.
const WITHOUT_DIAGRAM = ["15_new_block.jl", "22_external_simulator.jl"]

@testset "menu" begin
    files = first.(MENU.example_list())
    @test all(file -> isfile(joinpath(dirname(FOLDER), file)), files)
    @test issubset(joinpath.("features", SCRIPTS), files)
    @test allunique(files)
end

@testset "$name" for name in SCRIPTS
    if name == "18_sil_test.jl" && !has_compiler()
        @test_skip false
        continue
    end
    path, example = joinpath(FOLDER, name), Module(:Example)
    output = quietly(() -> Base.include(example, path))
    @test !isempty(output)
    @test Base.invokelatest(CHECKS[name], example)
    # What the menu offers to show in the editor.
    diagrams = Base.invokelatest(MENU.find_diagrams, example)
    @test isempty(diagrams) == (name in WITHOUT_DIAGRAM)
    for (_, diagram) in diagrams
        quietly(() -> close(open_editor(
            diagram; workspace = example, window = false, wait = false)))
    end
    # The plot that it opens at the Julia prompt, but without a window.
    code = Meta.parseall(read(path, String)).args
    for command in filter(
        line -> Meta.isexpr(line, :&&) &&
                line.args[1] == :(isinteractive()), code)
        call = command.args[2]
        push!(call.args, Expr(:kw, :window, false))
        session = Core.eval(example, call)
        @test !isempty(session.plots.signals)
        close(session)
    end
end

end

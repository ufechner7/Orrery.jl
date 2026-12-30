module DisplayTests

# How results look at the prompt.
using Embody, Test
using Embody: neat, table_lines, matrix_lines, Measurements

function shown(x; options...)
    sprint(show, MIME("text/plain"), x; context = IOContext(stdout, :color => false, options...))
end

@testset "numbers" begin
    @test neat.([60.0, 1058.4, 0.1 + 0.2, -0.0, 123456.78, 1e8]) ==
          ["60", "1058.4", "0.3", "0", "123456.8", "100000000"]
    @test neat.([-1.0758e-21, 2.4e-5, 9.999999e-5, 1.5e12, NaN, -Inf]) ==
          ["-1.0758e-21", "2.4e-5", "1e-4", "1.5e12", "NaN", "-Inf"]
    @test neat(-0.25 + 3im) == "-0.25 + 3i" && neat(1 - 2im) == "1 - 2i" &&
          neat(true) == "true"
    @test neat([1.0, 2.5]) == "[1, 2.5]" && neat([1.0 0; 0 1]) == "[1 0; 0 1]"
    @test neat(collect(0:0.5:50)) == "101 values, 0 to 50"
    @test neat(zeros(9, 1, 1)) == "9 values, 0 to 0" && neat(fill(NaN, 9)) == "9 values"
end

@testset "tables" begin
    lines = table_lines(["Name", "Empty", "Value"], [["a", "", "1"], ["long", "", "10"]]; right = 3:3)
    @test lines == ["  Name   Value", "  ────   ─────", "  a          1", "  long      10"]
    @test table_lines(["Name"], [["a"], ["b"], ["c"]]; most = 1)[end] == "  ... and 2 more"
    @test isempty(table_lines(["Name"], []))

    # The names lose their subsystems if they stay different.
    text = join(matrix_lines("A", [1.0 1e-20; 0 -0.5], ["p/x", "p/y"], ["p/x", "q/x"]), "\n")
    @test text == "\n  A =\n        p/x    q/x\n    x     1      0\n    y     0   -0.5"
    wide = matrix_lines("A", ones(1, 5), ["x"], string.("name", 1:5); width = 30)
    @test all(line -> length(line) <= 30, wide)
    @test filter(contains("="), wide) ==
          ["  A =   (columns 1 to 3)", "  A =   (columns 4 to 5)"]
end

model = Model("motor")
add!(model, "u", Step(; time = 1))
add!(model, "motor", TransferFunction([2], [1, 1, 4]))
add!(model, "y", Outport())
connect!(model, "u.out" => "motor.in")
connect!(model, "motor.out" => "y.in")

@testset "models and blocks" begin
    @test startswith(shown(model), "Model \"motor\": 3 blocks, 2 connections\n\n  Block ")
    @test occursin(r"motor   TransferFunction   u.out\n", shown(model))
    loose = add!(Model("loose"), "g", Gain(2))
    @test occursin("1 block, 0 connections", shown(loose)) &&
          occursin("(not connected)", shown(loose))
    @test shown(Model("empty")) == "Model \"empty\": 0 blocks, 0 connections\n"
    @test occursin("Gain: multiplies", shown(Gain(2))) &&
          occursin(r"  k +2\n", shown(Gain(2)))
    @test occursin("running when: enabled", shown(Embody.Subsystem(loose; runs = "enabled")))
    # Every block of the library.
    @test all(Embody.LIBRARY) do type
        !isempty(shown(type.build((setting.default for setting in type.settings)...)))
    end
end

@testset "results" begin
    out = simulate(name_signal!(copy(model), "motor.out", "speed"); stop = 5)
    text = shown(out)
    @test startswith(text, "Simulation result: ") && occursin("from 0 to 5 s", text)
    @test occursin(r"motor.out   speed, y.in ", text) && count("\n", text) == 7

    few = simulate(name_signal!(copy(model), "motor.out", "speed"); stop = 5, save = ["u.out"])
    @test occursin("u.out", shown(few)) && !occursin("speed", shown(few))
    @test occursin("speed",
        shown(simulate(
            name_signal!(copy(model), "motor.out", "speed"); stop = 5, save = ["speed"])))

    big = Model("big")
    foreach(k -> add!(big, "c$k", Constant(k)), 1:50)
    @test occursin("... and 40 more", shown(simulate(big; stop = 1); limit = true, displaysize = (
        20, 80)))

    info = step_info(out, "speed"; from = 1)
    @test occursin("Step response of speed\n\n      rise_time:  ", shown(info))
    @test occursin(r"overshoot:  [\d.]+ %\n", shown(info))
    # It still works as the named tuple it holds.
    (; rise_time, overshoot) = info
    @test rise_time == info[:rise_time] == info[1] && haskey(info, :peak) &&
          length(info) == 8
    @test keys(info) == propertynames(info) && (; info...) == NamedTuple(info)
    @test info == step_info(out, "speed"; from = 1) && isequal(info, info)
    @test sprint(show, info) == sprint(show, NamedTuple(info))
    @test occursin("Hz", shown(spectrum(out, "speed")))
    @test occursin("at:  0 s", shown(compare_results(out, out, "speed")))
end

@testset "operating points and linear models" begin
    @test occursin(r"State .*Required", shown(operspec(model))) &&
          occursin("steady", shown(operspec(model)))
    point = findop(model, operspec(model))
    @test startswith(shown(point), "Operating point at 0 s\nEvery requirement is met.\n\n  State ")
    system = linearise(model, [linio("u"), linio("motor", "output")])
    text = shown(system)
    @test startswith(text, "Linear model, continuous: 2 states, 1 input, 1 output\n\n  A =\n")
    @test occursin(r"-0.5 ± 1.9365i +0.25 +2\n\n  Stable", text)
    @test occursin("Frequency response\n\n  frequency:  ", shown(frequency_response(system)))
    @test occursin(r"u +input\n +motor +output", shown([
        linio("u"), linio("motor", "output")]))
    # Titles are bold where there is colour, and nothing else changes.
    colour = shown(system; color = true)
    @test occursin("\e[1m", colour) && replace(colour, r"\e\[[\d;]*m" => "") == text
end

end

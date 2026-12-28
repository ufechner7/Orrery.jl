module ExpressionTests

using SimulationLink, Test
using SimulationLink: evaluate_expression, expression_names, parse_document,
                      format_document, NotDefined

function value(text; variables...)
    evaluate_expression(
        text, name -> get(Dict(string(k) => v for (k, v) in variables), name, NotDefined()))
end

@testset "values" begin
    @test value("2*pi*f"; f = 3) ≈ 6pi
    @test value("1/2e3") == 0.0005
    @test value("[wn^2, 2*z*wn; 0, 1]"; wn = 2, z = 0.5) == [4 2; 0 1]
    @test value("[1 -2]") == [1, -2]
    @test value("[atan2(1, 1), 2; 3, f]"; f = 1) ≈ [pi/4 2; 3 1]
    @test value("-A' * 2"; A = [1.0 2; 3 4]) == [-2 -6; -4 -8]
    @test value("A[1, 2]"; A = [1.0 2; 3 4]) == 2
    @test value("[1, 2] .^ 2") == [1, 4]
    @test expression_names("[wn^2, sin(z)]") == Set(["wn", "z"])
end

@testset "whole numbers" begin
    # They do not overflow, and give what a formula gives.
    @test value("10000000000 * 10000000000") == 1e20
    @test value("a * a"; a = 10^10) == 1e20 && value("a .* a"; a = [10^10, 2]) == [1e20, 4]
    @test value("9223372036854775807 + 1") == 2.0^63
    @test value("-a - 2"; a = typemax(Int)) == -2.0^63
    @test value("[10000000000, 1] * 10000000000") == [1e20, 1e10]
    @test isnan(value("mod(5, 0)")) && isnan(value("rem(5, 0)"))
    # A whole result can still be used as a size, a count or an element number.
    @test value("2 * n"; n = 3) === 6 && value("n / 2"; n = 6) === 3
    @test value("A[n - 1]"; A = [5, 6, 7], n = 3) === 6
    @test value("n / 4"; n = 6) === 1.5
    @test_throws "must be whole" value("A[1.5]"; A = [5, 6])
    @test_throws "cannot work out" value("A[3]"; A = [5, 6])
    path = joinpath(mktempdir(), "t.toml")
    write(path, """
    format_version = 1
    name = "t"
    [variables]
    n = 3
    [[blocks]]
    name = "m"
    type = "Mux"
    inputs = { expr = "n - 1" }
    [[blocks]]
    name = "r"
    type = "Noise"
    seed = { expr = "2 * n" }
    size = { expr = "n" }
    """)
    model = load_model(path)
    @test length(SimulationLink.inports(model.blocks[1])) == 2
    @test model.blocks[2].seed == 6 && model.blocks[2].size == (3,)
end

@testset "what is refused" begin
    for (text, message) in ("run(1)" => "unknown function `run`", "f +" => "cannot read",
        "x" => "no variable named `x`", "`ls`" => "only arithmetic", "a = 1" => "only arithmetic",
        "[1, 2] * [1, 2]" => "cannot multiply", "" => "empty")
        @test_throws message value(text)
    end
end

@testset "in a model file" begin
    text = """
    format_version = 1
    name = "t"

    [variables]
    f = 2

    [[blocks]]
    name = "s"
    type = "Sine"
    frequency = { expr = "2 * f" }

    [[blocks]]
    name = "g"
    type = "Gain"
    k = { expr = "[1, f; 0, 1]" }
    """
    path = joinpath(mktempdir(), "t.toml")
    write(path, text)
    model = load_model(path)
    @test model.blocks[1].frequency == 4
    @test model.blocks[2].k == [1 2; 0 1]
    doc = parse_document(text)
    @test parse_document(format_document(doc)) == doc
    write(path, replace(text, "2 * f" => "2 * unknown"))
    @test_throws "no variable named `unknown`" load_model(path)
    write(path, replace(text, "2 * f" => "exit(f)"))
    @test_throws "unknown function `exit`" load_model(path)
end

end

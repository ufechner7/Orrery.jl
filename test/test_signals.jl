module SignalTests

# Vector and matrix signals through whole models.
using Embody, Test

function build(blocks, connections)
    model = Model("test")
    foreach(block -> add!(model, block...), blocks)
    foreach(connection -> connect!(model, connection), connections)
    return model
end

# x' = A x
function linear(A, x0)
    build(["x" => Integrator(x0), "A" => Gain(A; size = size(x0))],
        ["x.out" => "A.in", "A.out" => "x.in"])
end

@testset "a 3-element vector integrates element by element" begin
    model = build(["rate" => Constant([1, -2, 0.5]), "x" => Integrator([0, 10, 0])],
        ["rate.out" => "x.in"])
    result = simulate(model; stop = 4)
    @test size(result["x.out"]) == (length(result.time), 3)
    @test result["x.out"] ≈ [result.time (10 .- 2 .* result.time) (0.5 .* result.time)]
end

# Turning about the z axis at rate w: a body's axes rotate at a constant rate.
const w = 0.7
const Ω = [0 -w 0; w 0 0; 0 0 0]
rotation(t) = [cos(w * t) -sin(w * t) 0; sin(w * t) cos(w * t) 0; 0 0 1]

@testset "a rotating vector" begin
    result = simulate(linear(Ω, [1, 0, 2]); stop = 10, reltol = 1e-9, abstol = 1e-11)
    exact = reduce(vcat, [(rotation(t) * [1, 0, 2])' for t in result.time])
    @test result["x.out"] ≈ exact atol = 1e-7
end

@testset "a rotation matrix" begin
    result = simulate(linear(Ω, [1 0 0; 0 1 0; 0 0 1]); stop = 10, reltol = 1e-9, abstol = 1e-11)
    @test size(result["x.out"]) == (length(result.time), 3, 3)
    @test all(isapprox(result["x.out"][k, :, :], rotation(t); atol = 1e-7)
    for (k, t) in enumerate(result.time))
end

@testset "a matrix gain can change the size" begin
    model = build(
        [
            "u" => Constant([1, 2, 3]), "K" => Gain([1 1 1; 0 0 2]), "x" =>
                Integrator([0, 0])],
        ["u.out" => "K.in", "K.out" => "x.in"])
    @test simulate(model; stop = 2)["x.out"][end, :] ≈ [12, 12]
end

@testset "size mismatches are rejected" begin
    connect(from, to) = build(["a" => from, "b" => to], ["a.out" => "b.in"])
    @test_throws "3-element vector and 2-element vector" connect(Constant([1, 2, 3]), Integrator([
        0, 0]))
    @test_throws "2-element vector and 3-element vector" connect(Constant([1, 2]), Gain(ones(2, 3)))
    @test_throws "2-element vector and 3-element vector" connect(Gain(ones(2, 3)), Integrator(zeros(3)))
    @test_throws "2×3 matrix and 3×2 matrix" connect(Constant(ones(2, 3)), Integrator(zeros(3, 2)))
    # Same number of elements, but still different kinds of signal.
    @test_throws "3-element vector and 3×1 matrix" connect(Constant(ones(3)), Integrator(zeros(3, 1)))
    @test_throws "scalar and 1-element vector" connect(Constant(1), Integrator([0]))
end

end

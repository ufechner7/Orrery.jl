module LinearTests

using Embody, Test
using Embody: feedthrough, initial_continuous, outports, inports, outputs!,
              derivatives!

function response(block; stop = 5, options...)
    model = Model("test")
    add!(model, "u", Step(time = 1))
    add!(model, "g", block)
    connect!(model, "u.out" => "g.in")
    result = simulate(model; stop, reltol = 1e-9, abstol = 1e-11, options...)
    return result.time, result["g.out"]
end
since(t) = max(t - 1, 0.0)  # time since the step

@testset "step responses match exact solutions" begin
    t, y = response(TransferFunction(3, [0.5, 1]))
    @test y ≈ (@. 3 * (1 - exp(-2 * since(t)))) atol = 1e-7

    # Underdamped second order: natural frequency 3, damping 0.2.
    w, d = 3.0, 0.2
    wd = w * sqrt(1 - d^2)
    t, y = response(TransferFunction([w^2], [1, 2d * w, w^2]))
    @test y ≈ (@. 1 -
              exp(-d * w * since(t)) *
              (cos(wd * since(t)) + d * w / wd * sin(wd * since(t)))) atol = 1e-7

    # A zero, and a leading coefficient other than 1: (4s + 2) / (2s² + 6s + 4).
    t, y = response(TransferFunction([4, 2], [2, 6, 4]))
    @test y ≈ (@. 0.5 + exp(-since(t)) - 1.5 * exp(-2 * since(t))) atol = 1e-7

    # Equal orders pass the step straight through: (s + 2) / (s + 1).
    t, y = response(TransferFunction([1, 2], [1, 1]))
    after = [k for k in eachindex(t) if t[k] > 1]
    @test y[after] ≈ [2 - exp(-since(s)) for s in t[after]] atol = 1e-7
end

@testset "structure" begin
    @test feedthrough(TransferFunction([1], [1, 1])) == (false,)
    @test feedthrough(TransferFunction([1, 0], [1, 1])) == (true,)
    @test length(initial_continuous(TransferFunction([1], [1, 2, 3, 4]))) == 3
    @test isempty(initial_continuous(TransferFunction([2], [4])))
    @test response(TransferFunction([2], [4]))[2][end] == 0.5
    # Leading zeros do not count towards the order.
    @test length(initial_continuous(TransferFunction([0, 0, 1], [0, 1, 1]))) == 1
    for block in (TransferFunction([1], [1, 1]), TransferFunction([1, 0], [1, 1]), TransferFunction(0, [
        1, 2]))
        @test check_block(block)
    end
end

@testset "errors" begin
    @test_throws "higher order (2) than the denominator (1)" TransferFunction([1, 0, 0], [
        1, 1])
    @test_throws "denominator is zero" TransferFunction([1], [0, 0])
    @test_throws "at least one coefficient" TransferFunction(Float64[], [1])
    @test_throws "at least one coefficient" TransferFunction([1], Float64[])
    @test_throws "finite" TransferFunction([1], [1, NaN])
end

@testset "state space matches exact solutions" begin
    # The same second-order system as above, in state-space form.
    w, d = 3.0, 0.2
    wd = w * sqrt(1 - d^2)
    A, B = [0 1; -w^2 -2d * w], [0, w^2]
    exact(s) = 1 - exp(-d * w * s) * (cos(wd * s) + d * w / wd * sin(wd * s))
    t, y = response(StateSpace(A, B, [1 0]))
    @test y ≈ exact.(since.(t)) atol = 1e-7

    # Both states as outputs: the second is the rate of the first.
    t, y = response(StateSpace(A, B, [1 0; 0 1]))
    @test y[:, 1] ≈ exact.(since.(t)) atol = 1e-7
    @test y[:, 2] ≈ (@. exp(-d * w * since(t)) * w^2 / wd * sin(wd * since(t))) atol = 1e-6

    # Free motion from a starting state: undamped, so x = cos(2t).
    t, y = response(StateSpace([0 1; -4 0], [0, 0], [1 0]; x0 = [1, 0]))
    @test y ≈ cos.(2 .* t) atol = 1e-6

    # Direct path: (s + 2) / (s + 1) = 1 + 1 / (s + 1).
    t, y = response(StateSpace(-1, 1, 1, 1))
    after = [k for k in eachindex(t) if t[k] > 1]
    @test y[after] ≈ [2 - exp(-since(s)) for s in t[after]] atol = 1e-7
end

@testset "state space with several inputs, and state feedback" begin
    model = Model("two inputs")
    add!(model, "u", Constant([1, 2]))
    add!(model, "g", StateSpace([-1 0; 0 -2], [1 0; 0 1], [1 1; 1 -1; 0 1], [0 1; 0 0;
                                                                             0 0]))
    connect!(model, "u.out" => "g.in")
    result = simulate(model; stop = 3, reltol = 1e-9, abstol = 1e-11)
    t, y = result.time, result["g.out"]
    a, block = (@. 1 - exp(-t)), (@. 1 - exp(-2t))
    @test y ≈ [a .+ block .+ 2 a .- block block] atol = 1e-7

    # An unstable system held by u = -K x, which moves its poles to -1 and -2.
    model = Model("feedback")
    add!(model, "g", StateSpace([0 1; 1 0], [0, 1], [1 0; 0 1]; x0 = [1, 0]))
    add!(model, "k", Gain([-3 -3]))
    add!(model, "single", Demux(1))      # a one-element vector to a scalar
    connect!(model, "g.out" => "k.in")
    connect!(model, "k.out" => "single.in")
    connect!(model, "single.out1" => "g.in")
    result = simulate(model; stop = 5, reltol = 1e-9, abstol = 1e-11)
    @test result["g.out"][:, 1] ≈ (@. 2 * exp(-result.time) - exp(-2 * result.time)) atol = 1e-7
end

@testset "state space structure" begin
    sizes(block) = (inports(block)[1].size, outports(block)[1].size)
    I2 = [1 0; 0 1]
    @test sizes(StateSpace(I2, [1, 0], [1 0])) == ((), ())
    @test sizes(StateSpace(I2, reshape([1, 0], 2, 1), [1, 0])) == ((), ())   # C as a plain vector
    @test sizes(StateSpace(I2, I2, I2)) == ((2,), (2,))
    @test sizes(StateSpace(-1, [1, 2, 3], [1, 2])) == ((3,), (2,))           # one state
    @test StateSpace(I2, I2, [1, 0], [0, 5]).D == [0 5]
    @test StateSpace(I2, I2, I2; x0 = 3).x0 == [3, 3]
    @test feedthrough(StateSpace(-1, 1, 1)) == (false,)
    @test feedthrough(StateSpace(-1, 1, 1, 2)) == (true,)
    for block in (StateSpace(-1, 1, 1), StateSpace(-1, 1, 1, 1),
        StateSpace(I2, I2, I2), StateSpace(I2, I2, I2, I2))
        @test check_block(block)
    end
    A = [-1.0 0; 0 -1]
    block = StateSpace(A, I2, I2)
    A[1] = 9
    @test block.A[1] == -1
end

@testset "state space errors" begin
    I2 = [1 0; 0 1]
    @test_throws "A must be square" StateSpace([1 2 3; 4 5 6], [1, 1], [1 1])
    @test_throws "A must be square" StateSpace([1, 2], [1, 1], [1 1])
    @test_throws "B needs 2 row(s)" StateSpace(I2, [1, 2, 3], [1 0])
    @test_throws "B needs 2 row(s)" StateSpace(I2, 1, [1 0])
    @test_throws "C needs 2 column(s)" StateSpace(I2, [1, 0], [1 0 0])
    @test_throws "D needs 1 row(s) and 2 column(s)" StateSpace(I2, I2, [1 0], 1)
    @test_throws "x0 needs one value for each of the 2 state(s)" StateSpace(I2, I2, I2; x0 = [1])
    @test_throws "B must hold only finite numbers" StateSpace(I2, [1, NaN], [1 0])
    # A direct path all the way round is an algebraic loop, and no direct path is not.
    loop(d) = (model = Model("m"); add!(model, "g", StateSpace(-1, 1, 1, d));
        connect!(model, "g.out" => "g.in"); model)
    @test_throws "algebraic loop" execution_order(loop(0.5))
    @test execution_order(loop(0)) == ["g"]
end

@testset "evaluation does not allocate" begin
    outputs_bytes(y, block, x, z, u) = @allocated outputs!(y, block, x, z, u, 0.0)
    derivatives_bytes(dx, block, x, z, u) = @allocated derivatives!(dx, block, x, z, u, 0.0)
    block = TransferFunction([1, 2, 3], [4, 5, 6])
    x, z, y, u = zeros(2), Float64[], (fill(0.0),), (fill(1.0),)
    dx = zero(x)
    outputs_bytes(y, block, x, z, u)
    derivatives_bytes(dx, block, x, z, u)
    @test outputs_bytes(y, block, x, z, u) == 0
    @test derivatives_bytes(dx, block, x, z, u) == 0

    block = StateSpace([0 1; -4 -1], [0, 1], [1 0; 0 1], [1, 0])
    y = (zeros(2),)
    outputs_bytes(y, block, x, z, u)
    derivatives_bytes(dx, block, x, z, u)
    @test outputs_bytes(y, block, x, z, u) == 0
    @test derivatives_bytes(dx, block, x, z, u) == 0
end

end

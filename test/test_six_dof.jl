module TestSixDof

# The aircraft in examples/six_dof_aircraft.toml, built from basic blocks.
using SimulationLink, Test
using LinearAlgebra: cross, norm

const FILE = joinpath(pkgdir(SimulationLink), "examples", "six_dof_aircraft.toml")

# The same aircraft, written separately with rotation matrices. The state is velocity, body rates,
# bank, pitch and heading, and position north, east and up.
function rates(x, (throttle, elevator, aileron, rudder))
    v, w, (bank, pitch, heading) = x[1:3], x[4:6], x[7:9]
    S, b, c, J = 17.09, 10.18, 1.737, [1420.9, 4067.6, 4786.0]
    V = norm(v)
    alpha, beta, load = atan(v[3], v[1]), asin(v[2] / V), 1.225 / 2 * V^2 * S
    about_x(a) = [1 0 0; 0 cos(a) -sin(a); 0 sin(a) cos(a)]
    about_y(a) = [cos(a) 0 sin(a); 0 1 0; -sin(a) 0 cos(a)]
    about_z(a) = [cos(a) -sin(a) 0; sin(a) cos(a) 0; 0 0 1]
    toEarth = about_z(heading) * about_y(pitch) * about_x(bank)
    CL = 0.41 + 4.44alpha + 0.355elevator
    CD = 0.03476 + 0.09064CL^2
    air = about_y(-alpha) * [-CD, -0.565beta + 0.157rudder, -CL] * load
    dv = (air + [4000throttle, 0, 0]) / 1247.4 + toEarth' * [0, 0, 9.80665] - cross(w, v)
    alphaRate = (v[1] * dv[3] - v[3] * dv[1]) / (v[1]^2 + v[3]^2)
    p, q, result = w .* [b, c, b] ./ 2V
    moment = load .* [b, c, b] .* [
        -0.074beta - 0.410p + 0.107result + 0.134aileron + 0.0107rudder,
        -0.683alpha - 4.36alphaRate * c / 2V - 9.96q - 0.923elevator,
        0.0702beta - 0.0575p - 0.125result - 0.0035aileron - 0.072rudder]
    dw = (moment - cross(w, J .* w)) ./ J
    turning = [1 0 -sin(pitch); 0 cos(bank) sin(bank)*cos(pitch);
               0 -sin(bank) cos(bank)*cos(pitch)]
    return [dv; dw; turning \ w; [1, 1, -1] .* (toEarth * v)]
end

@testset "large motions" begin
    # Full controls, first one way and then the other, so that every term matters.
    controls(t) = t < 1.5 ? [0.8, -0.15, 0.2, -0.2] : [0.1, 0.08, -0.25, 0.15]
    t = [0, 1.5, 1.5, 4]
    result = simulate(FILE; inputs = [t stack(controls.([0, 0, 2, 2]))'],
        stop = 4, reltol = 1e-9, abstol = 1e-9)
    state(k) = [[result["aircraft/$name.out"][k, :]
                 for name in ("translation/velocity_state", "rotation/rate_state", "attitude/angle_state")]...;
                result["aircraft/navigation/north_state.out"][k];
                result["aircraft/navigation/east_state.out"][k]; result["altitude"][k]]
    x, h = state(1), 0.002          # the file says to start from the trimmed point
    reached = 0.0
    for k in 0:1999
        t, u = k * h, controls(k * h + h / 2)
        k1 = rates(x, u)
        k2 = rates(x + h / 2 * k1, u)
        k3 = rates(x + h / 2 * k2, u)
        k4 = rates(x + h * k3, u)
        x += h / 6 * (k1 + 2k2 + 2k3 + k4)
        reached = max(reached, abs(x[7]))
    end
    @test reached > 0.8         # radians of bank
    @test state(length(result.time)) ≈ x atol = 1e-6
end

# Runs the example, which must work as printed.
const example = Module()
include("quietly.jl")
quietly(() -> Base.include(example, joinpath(pkgdir(SimulationLink), "examples", "six_dof_aircraft.jl")))

@testset "trim" begin
    level, turn = example.level, example.turn
    @test level.converged && level["speed"] ≈ 53.64 && abs(level["climb"]) < 1e-6 &&
          abs(level["bank"]) < 1e-9
    # The lift carries the weight, and the thrust overcomes the drag.
    load = 1.225 / 2 * 53.64^2 * 17.09
    @test level["throttle"] * 4000 ≈ load * (0.03476 + 0.09064 * 0.41^2) rtol = 0.02

    # The well-known rate of a level turn, which assumes no force to the side.
    @test turn.converged && turn["bank"] ≈ deg2rad(30) && abs(turn["climb"]) < 1e-6 &&
          turn["throttle"] > level["throttle"]
    @test example.turning_radps ≈ 9.80665 * tan(deg2rad(30)) / 53.64 rtol = 0.02
    result = simulate(FILE; from = turn, stop = 20)
    @test all(isapprox(deg2rad(30); atol = 1e-4), result["bank"]) &&
          all(<(0.01), abs.(result["altitude"]))
    @test result["heading"][end] ≈ 20 * example.turning_radps rtol = 1e-3
end

@testset "published modes" begin
    # Tulapurkara, Flight Dynamics II, examples 8.1 (the roots of its equation) and 9.1.
    poles = example.system.poles
    near(p) = poles[argmin(abs.(poles .- p))]
    for (published, tolerance) in (
        (-0.0089, 0.01), (-8.4345, 0.01), (-0.4867 + 2.3314im, 0.01),
        (-2.5079 + 2.5774im, 0.01), (-0.01715 + 0.21345im, 0.01))
        @test near(published) ≈ published rtol = tolerance
    end
    @test length(poles) == 8
end

@testset "only basic blocks" begin
    names = [string(nameof(typeof(b)))
             for b in SimulationLink.flatten(load_model(FILE))[1].blocks]
    @test isempty(intersect(names, ["JuliaFunction", "Formula"]))
end

end

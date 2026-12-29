module EnvironmentTests

using SimulationLink, Test

function air(altitude; options...)
    model = Model("t")
    add!(model, "h", Constant(altitude))
    add!(model, "a", Atmosphere(; options...))
    connect!(model, "h.out" => "a.altitude")
    result = simulate(model; stop = 1)
    return [result["a.$name"][1]
            for name in ("density", "pressure", "temperature", "speed_of_sound")]
end

@testset "atmosphere" begin
    check_block(Atmosphere())
    # From the tables of the International Standard Atmosphere.
    @test air(0) ≈ [1.225, 101325, 288.15, 340.294] rtol = 1e-4
    @test air(11000) ≈ [0.36392, 22632, 216.65, 295.07] rtol = 1e-4
    @test air(5000) ≈ [0.7364, 54020, 255.65, 320.5] rtol = 1e-3
    # From table I of the U.S. Standard Atmosphere, 1976, at the start of each layer.
    for (altitude, temperature, pressure) in (
        (20_000, 216.65, 5474.9), (32_000, 228.65, 868.02), (47_000, 270.65, 110.91),
        (51_000, 270.65, 66.939), (71_000, 214.65, 3.9564), (84_852, 186.946, 0.3734))
        for near in (-1e-6, 0, 1e-6)
            _, p, T, a = air(altitude + near)
            @test [p, T, a] ≈ [pressure, temperature, sqrt(1.4 * 287.05287 * temperature)] rtol = 2e-4
        end
    end
    @test air(25_000)[3] ≈ 221.65 && air(25_000; temperature_offset = 10)[3] ≈ 231.65
    @test all(isfinite, air(300_000))
    # A hot day: the same pressure, and less dense air.
    hot = air(0; temperature_offset = 20)
    @test hot[2:3] ≈ [101325, 308.15]
    @test hot[1] ≈ 1.225 * 288.15 / 308.15 rtol = 1e-4
end

function gravity(model, altitude, latitude = 0.0)
    m = Model("t")
    add!(m, "h", Constant(altitude))
    add!(m, "g", Gravity(model))
    connect!(m, "h.out" => "g.altitude")
    if model == "wgs84"
        add!(m, "l", Constant(latitude))
        connect!(m, "l.out" => "g.latitude")
    end
    return simulate(m; stop = 1)["g.g"][1]
end

@testset "gravity" begin
    foreach(model -> check_block(Gravity(model)), ("wgs84", "inverse_square"))
    # At the equator and the pole, as defined by WGS 84.
    @test gravity("wgs84", 0) ≈ 9.7803253359
    @test gravity("wgs84", 0, pi / 2) ≈ 9.8321849379
    @test gravity("wgs84", 0, pi / 4) ≈ 9.80620 atol = 1e-4
    @test gravity("wgs84", 10_000, pi / 4) ≈ 9.7754 atol = 1e-3
    @test gravity("inverse_square", 0) ≈ 9.80665
    @test gravity("inverse_square", 6_356_766) ≈ 9.80665 / 4 rtol = 1e-3
    @test_throws ArgumentError Gravity("moon")
end

end

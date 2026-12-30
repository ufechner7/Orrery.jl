module MotorDemoTests

using Embody, Test
using LinearAlgebra: exp

const FILE = joinpath(pkgdir(Embody), "examples", "digital_motor_control.toml")

# The same system without Embody. Between samples the motor is linear with constant
# inputs, so a matrix exponential gives its exact motion.
function reference(; Kp, Ki, T, samples)
    L, R, J, b, Kt = 0.005, 1.0, 0.001, 0.0001, 0.1
    A = [-R/L -Kt/L; Kt/J -b/J]         # states: current and speed
    B = [1/L 0; 0 -1/J]                 # inputs: voltage and load torque
    step = exp([A B; zeros(2, 4)] * T)
    x, integral = zeros(2), 0.0
    current, speed, voltage = Float64[], Float64[], Float64[]
    for k in 0:samples
        target, load = k * T >= 0.1 - 1e-9 ? 100.0 : 0.0, k * T >= 1 - 1e-9 ? 0.2 : 0.0
        error = target - x[2]
        v = clamp(Kp * error + integral, -24, 24)
        push!(current, x[1])
        push!(speed, x[2])
        push!(voltage, v)
        integral = clamp(integral + T * Ki * error, -24, 24)
        x = step[1:2, 1:2] * x + step[1:2, 3:4] * [v, load]
    end
    return (; current, speed, voltage)
end

@testset "agrees with an independent calculation" begin
    for (Kp, Ki, T) in ((0.3, 3.0, 0.01), (0.1, 6.0, 0.02))      # the second overshoots
        result = simulate(load_model(FILE; Kp, Ki, Ts = T); stop = 2, reltol = 1e-9, abstol = 1e-10)
        samples = round(Int, 2 / T)
        at = [findlast(t -> abs(t - k * T) < 1e-9, result.time) for k in 0:samples]
        exact = reference(; Kp, Ki, T, samples)
        @test result["motor.speed"][at] ≈ exact.speed atol = 1e-5
        @test result["motor.current"][at] ≈ exact.current atol = 1e-5
        @test result["controller.voltage"][at] ≈ exact.voltage atol = 1e-5
    end
end

@testset "the demo shows what it should" begin
    result = simulate(load_model(FILE); stop = 2)
    speed, voltage = result["motor.speed"], result["controller.voltage"]
    during(a, b) = a .<= result.time .<= b
    @test maximum(voltage) == 24                                    # reaches its limit
    @test maximum(speed) < 110                                      # without much overshoot
    @test all(≈(100; rtol = 0.01), speed[during(0.8, 0.99)])
    @test 80 < minimum(speed[during(1, 2)]) < 97                    # the load slows it
    @test speed[end] ≈ 100 rtol = 0.01                              # and it recovers
    @test result["motor.current"][end] ≈ (0.2 + 0.0001 * 100) / 0.1 rtol = 0.02
end

@testset "the file is as the editor would save it" begin
    text = replace(read(FILE, String), "\r\n" => "\n")
    @test Embody.format_document(Embody.parse_document(text)) == text
end

end

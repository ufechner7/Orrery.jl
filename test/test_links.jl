module LinkTests

using Embody, Test, Sockets
using Embody: flightgear_packet, read_flightgear_controls!, listen_on, latest,
              send_back,
              close_udp
import JSON

connect_all!(model, pairs...) = foreach(pair -> connect!(model, pair), pairs)

# A port that is free now.
function free_port()
    while true
        port, socket = rand(20_000:40_000), UDPSocket()
        found = bind(socket, ip"127.0.0.1", port)
        close(socket)
        found && return port
    end
end

@testset "all follow the rules for blocks" begin
    foreach(check_block,
        (UDPSend(), UDPSend(size = (3,)), UDPReceive(), UDPReceive(x0 = zeros(2)),
            FlightGear(), FlightGearControls(), ArduPilot(), ArduPilot(output = "scaled", channels = 1)))
    @test_throws ArgumentError UDPSend("127.0.0.1", 0)
    @test_throws ArgumentError UDPReceive(5001; format = "int")
    @test_throws ArgumentError FlightGear(95, 0)
    @test_throws ArgumentError ArduPilot(output = "volts")
end

function to_itself(port; options...)
    model = Model("t")
    add!(model, "u", Sine(frequency = 0.5))
    add!(model, "c", Constant(5.0))
    add!(model, "both", Mux(2))
    add!(model, "send", UDPSend("127.0.0.1", port; size = (2,), options...))
    add!(model, "receive", UDPReceive(port; x0 = [0.0, -1.0], options...))
    connect_all!(model, "u.out" => "both.in1", "c.out" => "both.in2", "both.out" => "send.in")
    return model
end

@testset "UDP" begin
    for (format, bigEndian) in (("float64", false), ("float32", true), ("text", false))
        result = simulate(to_itself(free_port(); format, big_endian = bigEndian);
            stop = 0.6, pace = 1, step = 0.02)
        @test result["receive"][1, :] == [0, -1]
        @test result["receive"][end, 2] == 5
        # What arrives was sent a sample or so before.
        @test result["receive"][end, 1] in Float64.(Float32.(result["u"])) ||
              result["receive"][end, 1] in result["u"]
        @test result["receive"][end, 1] > 0.2
    end
    # A run lets go of the port, also after an error.
    port = free_port()
    model = Model("t")
    add!(model, "receive", UDPReceive(port; x0 = zeros(3)))
    other = UDPSocket()
    run = @async simulate(model; stop = 20, pace = 1)
    @test timedwait(20; pollint = 0.05) do
        istaskdone(run) || (send(other, ip"127.0.0.1", port, zeros(UInt8, 7)); false)
    end == :ok
    @test_throws "received a UDP packet of 7 bytes" (try
        fetch(run)
    catch err
        throw(err.task.exception)
    end)
    @test simulate(model; stop = 0.1).time[end] == 0.1
    close(other)
    other = UDPSocket()
    @test bind(other, ip"127.0.0.1", port)
    @test_throws "cannot listen on UDP port $port" simulate(model; stop = 0.1)
    close(other)
end

@testset "FlightGear" begin
    packet = flightgear_packet(
        FlightGear(37.0, -122.0), 1000.0, 2000.0, 300.0, (0.1, 0.2, 0.3))
    number(T, start) = ntoh(only(reinterpret(T, packet[(start + 1):(start + sizeof(T))])))
    @test length(packet) == 408 && number(UInt32, 0) == 24
    # A minute of latitude is about a nautical mile.
    @test rad2deg(number(Float64, 16)) ≈ 37 + 1000 / 1849.8 / 60 atol = 1e-5
    @test rad2deg(number(Float64, 8)) ≈ -122 + 2000 / (1855.3 * 1.00121 * cosd(37)) / 60 atol = 1e-4
    @test number(Float64, 24) == 300
    @test [number(Float32, k) for k in (36, 40, 44)] ≈ [0.1, 0.2, 0.3]

    controls = zeros(UInt8, 700)
    put(start, v) = copyto!(controls, start + 1, reinterpret(UInt8, [hton(v)]))
    put(0, UInt32(27))
    foreach(((k, v),) -> put(k, v), (
        8 => 0.25, 16 => -0.5, 24 => 0.125, 160 => 0.75, 56 => 0.5))
    z = zeros(5)
    read_flightgear_controls!(z, controls)
    @test z == [0.25, -0.5, 0.125, 0.75, 0.5]
    put(0, UInt32(26))
    @test_throws "not in the form" read_flightgear_controls!(z, controls)
end

# Takes the part of ArduPilot, with its two sizes of packet.
function autopilot(port, frames, channels)
    link = listen_on("127.0.0.1", free_port())
    target = (; host = ip"127.0.0.1", port)
    givesUp = time() + 60
    lastTime, answer = -1.0, nothing
    # Whether an answer has come that is not a repeated one.
    function answered()
        packet, _, count = latest(link)
        count == 0 && return false
        answer = JSON.parse(String(copy(packet)))
        return answer["timestamp"] > lastTime
    end
    replies = map(1:frames) do k
        io = IOBuffer()
        write(io, htol(channels == 16 ? UInt16(18458) : UInt16(29569)), htol(UInt16(400)), htol(UInt32(k)))
        foreach(channel -> write(io, htol(UInt16(1000 + k + 100channel))), 0:(channels - 1))
        packet = take!(io)
        # As the real one, it repeats a frame that gets no answer. One is repeated without need.
        while true
            time() < givesUp || error("the model does not answer frame $k")
            send_back(link, target, packet)
            k == 50 && send_back(link, target, packet)
            timedwait(answered, 1; pollint = 0.001) == :ok && break
        end
        k == 50 && sleep(0.1)
        lastTime = answer["timestamp"]
        answer
    end
    close_udp(link)
    return replies
end

@testset "ArduPilot" begin
    model = Model("t")
    add!(model, "a", ArduPilot(
        0.01; port = 9010, channels = 3, output = "scaled", wait = 5))
    path = joinpath(mktempdir(), "a.toml")
    save_model(path, model)
    @test load_model(path).blocks[1] == model.blocks[1]
    inputs = (
        rates = [1.0, 2, 3], acceleration = [0.0, 0, -9.81], attitude = [0.1, 0.2, 0.3],
        velocity = [4.0, 5, 6], position = [7.0, 8, -9])
    function aircraft(port; options...)
        model = Model("t")
        add!(model, "pilot", ArduPilot(0.01; port, options...))
        for (name, v) in pairs(inputs)
            add!(model, string(name), Constant(v))
            connect!(model, "$name.out" => "pilot.$name")
        end
        return model
    end
    for (channels, output) in ((16, "pwm"), (32, "scaled"))
        port = free_port()
        run = @async simulate(aircraft(port; output, wait = 30); stop = 1, step = 0.01)
        sleep(0.2)
        replies = autopilot(port, 101, channels)
        result = fetch(run)
        # Each side waited for the other, so nothing was lost.
        @test [a["timestamp"] for a in replies] ≈ 0:0.01:1
        a = last(replies)
        @test a["imu"]["gyro"] == inputs.rates &&
              a["imu"]["accel_body"] == inputs.acceleration
        @test a["attitude"] == inputs.attitude && a["velocity"] == inputs.velocity
        @test a["position"] == inputs.position
        pulse = 1101 + 100     # the second channel in the last frame, and in the first
        firstValue, lastValue = result["pilot.servos"][1, 2],
        signal_at(result, "pilot.servos", 0.995)[2]
        change(v) = output == "pwm" ? v : 500v + 1500
        @test change(firstValue) ≈ pulse - 100
        @test change(lastValue) ≈ pulse - 100 + 99
    end
    @test_throws "has not connected" simulate(aircraft(free_port(); wait = 0.3); stop = 1)
end

end

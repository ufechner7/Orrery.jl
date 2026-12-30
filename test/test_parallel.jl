module ParallelTests

# Many runs at once, with Julia's own `Distributed`: every case must give the same as on its own.
using Embody, Test, Distributed

const MOTOR = joinpath(pkgdir(Embody), "examples", "digital_motor_control.toml")
const HARNESS = joinpath(pkgdir(Embody), "examples", "aircraft_trim_harness.toml")

const WORKERS = addprocs(2; exeflags = `--project=$(Base.active_project()) --threads=2`)

# The work, defined here and in the other processes. Each result comes with the process that made it.
@everywhere [1; WORKERS] module ParallelWork
using Embody, Distributed

run_case((file, parameters)) = (simulate(file; parameters, stop = 5), myid())
function trim_case((file, parameters))
    (
        trim(file; parameters, free = ["elevator.out", "throttle.out"],
            targets = ["speed.in" => 60, "altitude.in" => 1000]),
        myid())
end
function linearise_case((file, parameters))
    point, _ = trim_case((file, parameters))
    return linearise(file, point; parameters), myid()
end

# All cases at once on the threads of one process.
function on_threads(work, cases)
    results = map(case -> Threads.@spawn(work(case)), cases)
    return map(fetch, results), Threads.nthreads()
end
end

using Main.ParallelWork: run_case, trim_case, linearise_case, on_threads

# The result of each case on its own, in other processes, and on several threads.
function compute_all(work, cases)
    alone = map(first ∘ work, cases)
    answers = pmap(work, WorkerPool(WORKERS), cases)
    @test Set(last.(answers)) == Set(WORKERS)           # both took part
    threaded, threadCount = remotecall_fetch(on_threads, first(WORKERS), work, cases)
    @test threadCount == 2
    return alone, (first.(answers), first.(threaded))
end

const MASSES_kg = 900:100:1400

@testset "simulate" begin
    cases = [(MOTOR, (; Kp, Ki)) for Kp in (0.1, 0.3, 0.6) for Ki in (1.0, 3.0)]
    alone, together = compute_all(run_case, cases)
    for results in together, (one, other) in zip(alone, results)

        @test other.time == one.time && other["speed.in"] == one["speed.in"]
    end
    # The cases differ, so none got the settings of another.
    @test allunique(result["speed.in"] for result in alone)
end

@testset "trim" begin
    alone, together = compute_all(trim_case, [(HARNESS, (; mass)) for mass in MASSES_kg])
    for points in together, (one, other) in zip(alone, points)

        @test other.converged && other["speed.in"] ≈ 60 && other["altitude.in"] ≈ 1000
        @test all(name -> other[name] ≈ one[name], ("elevator.out", "throttle.out"))
    end
    # A heavier aircraft needs more thrust.
    @test issorted([point["throttle.out"] for point in alone]; lt = <=)
end

@testset "linearise" begin
    alone, together = compute_all(linearise_case, [(HARNESS, (; mass))
                                                   for mass in MASSES_kg])
    for systems in together, (one, other) in zip(alone, systems)

        @test (other.states, other.inputs, other.outputs) ==
              (one.states, one.inputs, one.outputs)
        @test all(
            part -> isapprox(getproperty(other, part), getproperty(one, part); rtol = 1e-8),
            (
                :A, :B, :C, :D))
    end
    @test allunique(system.A for system in alone)
end

rmprocs(WORKERS)

end

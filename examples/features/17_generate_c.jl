# Write a controller as C code, for a flight computer or another small processor.

using Embody

model = load_model(joinpath(@__DIR__, "..", "digital_motor_control.toml"))
folder = mktempdir()                                    # use a folder of your own project here
files = generate_c(model, "controller"; folder)
println("Files:    ", join(basename.(files), ", "))
println("Folder:   ", folder)

println("\nThe function to call every 0.01 s:\n")
source = read(joinpath(folder, "controller.c"), String)
println(source[first(findfirst("void controller_step", source)):end])

# Only sampled blocks can be written as C. This tries a continuous one on purpose, to show the message.
continuous = Model("continuous")
add!(continuous, "u", Inport());
add!(continuous, "x", Integrator());
add!(continuous, "y", Outport())
connect!(continuous, "u.out" => "x.in");
connect!(continuous, "x.out" => "y.in")
reason = try
    generate_c(continuous; folder)
catch err
    err.msg
end
println("On purpose: what you see for a model that cannot be written as C\n")
println(reason)

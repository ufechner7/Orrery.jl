# Sets up the screen for a short video. The editor first fills the screen. When you press Run, it moves to the left
# half, and FlightGear appears on the right.
#
#   julia --project=. docs/video/record.jl
#
# The editor opens a copy of the flying example, ready to run.
# README.md, beside this file, says what to do and when. Close the editor's window to end; FlightGear then closes too.
#
# Options:
#   --build          leaves out the FlightGear block, so that you can add it in the video
#   --no-download    FlightGear uses only the scenery that this computer has already
# If FlightGear is not found, give its program in the environment variable FGFS.

using Embody
import TOML

const EXAMPLES = joinpath(pkgdir(Embody), "examples")
const EDITOR_TITLE = "Fly the aircraft – Embody"

# ---- The model ----

function starting_model(folder; build)
    model = TOML.parsefile(joinpath(EXAMPLES, "fly_aircraft.toml"))
    if build
        filter!(block -> block["name"] != "flightgear", model["blocks"])
        filter!(connection -> !startswith(connection["to"], "flightgear."), model["connections"])
        delete!(model["layout"], "flightgear")
    end
    cp(joinpath(EXAMPLES, "six_dof_aircraft.toml"), joinpath(folder, "six_dof_aircraft.toml"))
    path = joinpath(folder, "fly_aircraft.toml")
    open(io -> TOML.print(io, model), path, "w")
    return path
end

# ---- FlightGear ----

function find_flightgear()
    haskey(ENV, "FGFS") && return ENV["FGFS"]
    found = Sys.which("fgfs")
    found === nothing || return found
    places = String["/Applications/FlightGear.app/Contents/MacOS/fgfs"]
    if Sys.iswindows()
        programs = get(ENV, "ProgramFiles", "C:\\Program Files")
        versions = filter(startswith("FlightGear"), readdir(programs))
        prepend!(places, [joinpath(programs, v, "bin", "fgfs.exe")
                          for v in reverse(versions)])
    end
    k = findfirst(isfile, places)
    k === nothing &&
        error("FlightGear was not found. Install it from https://www.flightgear.org, " *
              "or give its program in the environment variable FGFS.")
    return places[k]
end

# FlightGear's own window for new users downloads its data to this folder.
function downloaded_data()
    folder = joinpath(homedir(), "FlightGear", "Downloads")
    isdir(folder) || return String[]
    versions = filter(startswith("fgdata"), readdir(folder; join = true))
    return isempty(versions) ? String[] :
           ["--fg-root=" * replace(last(versions), "\\" => "/")]
end

function start_flightgear(folder, (width, height); download)
    # Begin with the view from behind the aircraft.
    view = joinpath(folder, "view.xml")
    write(view,
        """
<?xml version="1.0"?>
<PropertyList><sim><current-view><view-number type="int">2</view-number><view-number-raw type="int">2</view-number-raw></current-view></sim></PropertyList>
""")
    options = [downloaded_data(); "--aircraft=c172p"; "--fdm=null";
               "--native-fdm=socket,in,60,,5500,udp"
               "--lat=37.6189"; "--lon=-122.375"; "--start-date-lat=2026:06:21:10:00:00"
               "--disable-real-weather-fetch"; "--disable-ai-traffic"; "--disable-sound"
               download ? "--enable-terrasync" : "--disable-terrasync"
               "--geometry=$(width)x$(height)"; "--config=$view"]
    log = joinpath(folder, "flightgear.txt")
    return run(pipeline(`$(find_flightgear()) $options`; stdout = log, stderr = log); wait = false)
end

# ---- The windows, side by side (on Windows; elsewhere, place them by hand) ----

struct Rectangle
    left::Int32
    top::Int32
    right::Int32
    bottom::Int32
end

function screen_area()
    Sys.iswindows() || return Rectangle(0, 0, 1920, 1040)
    area = Ref(Rectangle(0, 0, 0, 0))   # without the taskbar
    ccall((:SystemParametersInfoW, "user32"), stdcall,
        Cint, (Cuint, Cuint, Ptr{Cvoid}, Cuint),
        0x30, 0, area, 0)
    return area[]
end

const BORDER = 7                    # Windows counts an invisible border as a part of each window

function find_window(title)
    Sys.iswindows() || return C_NULL
    return ccall((:FindWindowW, "user32"), stdcall, Ptr{Cvoid},
        (Ptr{Cvoid}, Cwstring), C_NULL, title)
end

function find_editor()
    window = find_window(EDITOR_TITLE)
    return window == C_NULL ? find_window("● " * EDITOR_TITLE) : window      # with changes not saved
end

# Moves a window and puts it above the others. The keys keep going to the window that has them now.
function place_window(window, left, top, width, height)
    window == C_NULL && return false
    ccall((:ShowWindow, "user32"), stdcall, Cint, (Ptr{Cvoid}, Cint), window, 4)      # no longer maximised
    ccall((:SetWindowPos, "user32"), stdcall, Cint,
        (Ptr{Cvoid}, Ptr{Cvoid}, Cint, Cint, Cint, Cint, Cuint),
        window, C_NULL, left - BORDER, top, width + 2BORDER, height + BORDER, 0x10)
    return true
end

# ---- All together ----

function main(options)
    build = "--build" in options
    folder = mktempdir()
    path = starting_model(folder; build)
    area = screen_area()
    width, height = area.right - area.left, area.bottom - area.top
    half = width ÷ 2

    println("Starting FlightGear. The first time it downloads scenery, which can take some minutes.")
    flightgear = start_flightgear(folder, (half, height - 40);
        download = !("--no-download" in options))
    try
        # Opened after FlightGear, so that the editor is in front.
        Sys.iswindows() &&
            timedwait(() -> find_window("FlightGear") != C_NULL, 120; pollint = 0.5)
        editor = open_editor(path; wait = false)
        println("The editor is open. Practise once, then record. Close the editor's window to end.")
        build &&
            println("The FlightGear block is missing. Add it and connect it, or FlightGear will not move.")
        placed = false
        while isopen(editor)
            if !placed && editor.live !== nothing
                placed = true
                place_window(
                    find_window("FlightGear"), area.left + half, area.top, half, height) &
                place_window(find_editor(), area.left, area.top, half, height) ||
                    println("Put the two windows side by side yourself: the editor on the left.")
            end
            sleep(0.05)
        end
    finally
        process_running(flightgear) && kill(flightgear)
    end
end

main(ARGS)

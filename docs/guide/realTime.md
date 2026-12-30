# Real time and links

A model can run in step with the clock, so that a person can fly it and other programs can take part. Tick **Real time** in the
toolbar, or in code use `simulate(model; stop = 60, pace = 1)`. With `pace = 0.5`, it runs at half speed. The scopes show the last 30 seconds while the
model runs, and **Pause** holds it.

## Flying with the keyboard

To try it, choose **fly aircraft** in the **Examples** list and press **Run**:

| Key | Does |
|---|---|
| Up, Down | Nose down, nose up |
| Left, Right | Roll |
| A, D | Rudder |
| W, S | More and less throttle |

The keys come from `Keyboard` blocks, which work while the editor's window is active. A `Joystick` block reads a joystick, gamepad or USB
transmitter, also in runs without the editor. Which axis is which depends on the device, so look at them in a scope first.

If the model is too slow for real time, it runs late instead of skipping, and the editor tells you how much time was lost. Windows can
also interrupt a run for some milliseconds. Real-time runs are therefore meant for pilots and other programs, not for hardware that needs
exact timing.

## FlightGear: the view in 3D

[FlightGear](https://www.flightgear.org) is a free flight simulator. The `FlightGear` block sends it the position and attitude, and it only
draws. The example has this block already. Start FlightGear with this command, then run the model:

```text
fgfs --fdm=null --native-fdm=socket,in,30,,5500,udp --timeofday=noon --lat=37.6189 --lon=-122.375
```

FlightGear's window is then the active one, so the keys no longer reach the editor. Use a `Joystick` block, put the windows side by
side and click the editor, or fly with FlightGear's own controls: the `FlightGearControls` block receives them.

In a narrow window, the editor hides its side panels during a run, to leave room for the diagram and the plots.

## ArduPilot: an autopilot flies the model

The `ArduPilot` block connects to ArduPilot's software-in-the-loop simulator (SITL). ArduPilot is the autopilot and your model the
aircraft:

1. Give the block the turn rates, the acceleration without gravity, attitude, velocity and position. The aircraft in
   the examples has all of these as outputs.
2. Connect its output `servos` to the throttle and the control surfaces. Channels 1 to 4 are normally aileron, elevator,
   throttle and rudder for a plane.
3. Press **Run**. The model waits for ArduPilot.
4. Start ArduPilot: `sim_vehicle.py -v ArduPlane --model JSON:127.0.0.1 --console --map`. If it runs in WSL or on
   another computer, use the address of the computer that runs your model, as seen from there.

The **Address** setting of the block is where it listens. With the default, `0.0.0.0`, any device on your network can reach it while
the model runs. If ArduPilot runs on this computer and outside WSL, set it to `127.0.0.1` to accept only programs on this computer.

ArduPilot sets the speed of the run, so leave **Real time** off.

## Other programs and boards

`UDPSend` and `UDPReceive` exchange numbers with any program or board on the network. A model that is only opened never sends or receives
anything. That begins when it runs, so before you run a model from someone else, look at the addresses in these blocks.

[21_real_time.jl](../../examples/features/21_real_time.jl) exchanges data with a second program.

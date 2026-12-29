# Block reference

Every block, with its settings as shown in the editor. The name in brackets is the one
used in model files. For help on using a block in code, type `?Gain` at the Julia prompt.

Ports are those of a block with its default settings; some settings add or remove ports.

This page is written by `docs/make_blocks.jl`. Do not edit it by hand.

## Sources

### Constant

Outputs a fixed value.

Inputs: none. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Constant value (`value`) | `1.0` | Number, vector or matrix |

### Step

Switches from one value to another at a set time.

Inputs: none. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Step time (`time`) | `1.0` | When it switches, in seconds |
| Initial value (`before`) | `0.0` | Value before the switch |
| Final value (`after`) | `1.0` | Value after the switch |

### Sine

Outputs a sine wave.

Inputs: none. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Amplitude (`amplitude`) | `1.0` | Height of the wave |
| Frequency (rad/s) (`frequency`) | `1.0` | In radians per second |
| Phase (rad) (`phase`) | `0.0` | In radians |
| Bias (`bias`) | `0.0` | Added to the wave |

### SignalGenerator

Outputs a repeating wave.

Inputs: none. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Wave (`wave`) | `square` | The shape. One of `sine`, `square`, `triangle`, `sawtooth` |
| Amplitude (`amplitude`) | `1.0` | Half the height of the wave |
| Frequency (Hz) (`frequency`) | `1.0` | Cycles per second |
| Width (`width`) | `0.5` | Share of each cycle that a square wave is high, from 0 to 1 |
| Bias (`bias`) | `0.0` | Added to the wave |

### Noise

Outputs random numbers, the same in every run.

Inputs: none. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Standard deviation (`deviation`) | `1.0` | How far the numbers spread |
| Sample time (s) (`period`) | `0.1` | Seconds between new numbers |
| Mean (`mean`) | `0.0` | Average of the numbers |
| Distribution (`kind`) | `normal` | How the numbers are spread. One of `normal`, `uniform` |
| Seed (`seed`) | `1` | Use another whole number for each block |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### Clock

Outputs the time in seconds.

Inputs: none. Outputs: `out`.

## Maths

### Gain

Multiplies by a constant number or matrix.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Gain (`k`) | `1.0` | Multiplier: a number, or a matrix for a matrix product |
| Input size (`size`) | automatic | Blank for automatic, 3 for a 3-vector, [3, 3] for a matrix |

### Sum

Adds or subtracts its inputs.

Inputs: `in1`, `in2`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| List of signs (`signs`) | `++` | One + or - for each input |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### Product

Multiplies or divides its inputs, element by element.

Inputs: `in1`, `in2`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| List of operations (`operations`) | `**` | One * or / for each input |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### Abs

The absolute value.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### Sqrt

The square root.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### Trigonometry

Sine, cosine and other functions of angles in radians.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Function (`function`) | `sin` | Applied to every element. One of `sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `atan2`, `sinh`, `cosh`, `tanh` |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### MathFunction

Exponential, logarithm, rounding and other functions.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Function (`function`) | `exp` | Applied to every element. One of `exp`, `log`, `log10`, `square`, `reciprocal`, `sign`, `floor`, `ceil`, `round` |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### MinMax

The smallest or largest input.

Inputs: `in1`, `in2`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Function (`which`) | `min` | Smallest or largest. One of `min`, `max` |
| Number of inputs (`inputs`) | `2` | How many |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### DotProduct

The dot product of two vectors.

Inputs: `in1` (3-element vector), `in2` (3-element vector). Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Vector length (`n`) | `3` | Elements in each vector |

### CrossProduct

The cross product of two 3-vectors.

Inputs: `in1` (3-element vector), `in2` (3-element vector). Outputs: `out` (3-element vector).

## Limits and logic

### Saturation

Limits a signal to a range.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Lower limit (`lower`) | `-1.0` | Lowest output, or -inf |
| Upper limit (`upper`) | `1.0` | Highest output, or inf |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### RateLimiter

Limits how fast a signal can change.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Falling rate (`falling`) | `-1.0` | Fastest fall per second, 0 or less |
| Rising rate (`rising`) | `1.0` | Fastest rise per second, 0 or more |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### DeadZone

Outputs zero for small inputs.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Start (`lower`) | `-0.5` | Where the zone starts |
| End (`upper`) | `0.5` | Where the zone ends |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### Quantiser

Rounds to steps, like a sensor with a limited resolution.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Interval (`interval`) | `0.1` | The size of a step |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### Relay

Switches on at one value and off at a lower one.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Switch on at (`on_point`) | `1.0` | Turns on when the input rises to this |
| Switch off at (`off_point`) | `0.0` | Turns off when the input falls to this |
| Output when on (`on_value`) | `1.0` | Output while on |
| Output when off (`off_value`) | `0.0` | Output while off |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### Backlash

The play in gears or a linkage.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Width (`width`) | `1.0` | The whole gap |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### Switch

Passes on one of two inputs, chosen by a third.

Inputs: `in1`, `control`, `in2`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Threshold (`threshold`) | `0.5` | The first input is used while control is at least this |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### Compare

Compares two inputs, giving 1 or 0.

Inputs: `in1`, `in2`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Operator (`operator`) | `>` | First input compared with the second. One of `==`, `!=`, `<`, `<=`, `>`, `>=` |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### Logic

Combines true (1) and false (0) signals.

Inputs: `in1`, `in2`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Operator (`operator`) | `and` | How the inputs are combined. One of `and`, `or`, `not`, `xor`, `nand`, `nor` |
| Number of inputs (`inputs`) | `2` | How many |

## Dynamics

### Integrator

Adds up its input over time.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Initial condition (`x0`) | `0.0` | Starting value, which also sets the signal size |
| Lower limit (`lower`) | `-inf` | Lowest output, or -inf for none |
| Upper limit (`upper`) | `inf` | Highest output, or inf for none |
| Reset when input is (`reset`) | `none` | Adds an input that restarts from the initial condition. One of `none`, `rising`, `falling`, `either` |

### TransferFunction

A linear system in powers of s.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Numerator coefficients (`num`) | `[1.0]` | Highest power of s first |
| Denominator coefficients (`den`) | `[1.0, 1.0]` | Highest power of s first |

### StateSpace

A linear system given by the matrices A, B, C and D.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| A (`A`) | `-1.0` | One row and one column for each state, such as [0, 1; -4, -0.8] |
| B (`B`) | `1.0` | One row for each state, one column for each input |
| C (`C`) | `1.0` | One row for each output, one column for each state |
| D (`D`) | `0.0` | One row for each output, one column for each input; 0 for none |
| Initial conditions (`x0`) | `0.0` | One value for each state, or one for all |

### Derivative

The rate of change, slightly smoothed.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Filter time (s) (`filter`) | `0.01` | Seconds of smoothing. Smaller is more exact but slower |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### LowPassFilter

Smooths a signal, removing fast changes.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Cutoff (rad/s) (`cutoff`) | `10.0` | Faster changes are removed |
| Sample time (s) (`period`) | `0.0` | Seconds between samples, or 0 for a continuous filter |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### TimeDelay

Outputs its input from some time earlier.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Delay (s) (`delay`) | `1.0` | Seconds |
| Initial output (`x0`) | `0.0` | Output until the delay has passed, which also sets the signal size |

## Sampled

### ZeroOrderHold

Samples its input and holds the value until the next sample.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Sample time (s) (`period`) | `0.1` | Seconds between samples |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### UnitDelay

Outputs its input from one sample earlier.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Sample time (s) (`period`) | `0.1` | Seconds between samples, or 0 inside a triggered subsystem, to run at each trigger |
| Initial condition (`x0`) | `0.0` | First output, which also sets the signal size |

### DiscreteIntegrator

Adds up its input at each sample.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Sample time (s) (`period`) | `0.1` | Seconds between samples |
| Initial condition (`x0`) | `0.0` | Starting value, which also sets the signal size |
| Method (`method`) | `forward` | How the area between samples is found. One of `forward`, `backward`, `trapezoidal` |
| Lower limit (`lower`) | `-inf` | Lowest output, or -inf for none |
| Upper limit (`upper`) | `inf` | Highest output, or inf for none |
| Reset when input is (`reset`) | `none` | Adds an input that restarts from the initial condition. One of `none`, `rising`, `falling`, `either` |

### DiscreteTransferFunction

A sampled linear system in powers of z.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Numerator coefficients (`num`) | `[1.0]` | Highest power of z first |
| Denominator coefficients (`den`) | `[1.0, -0.5]` | Highest power of z first |
| Sample time (s) (`period`) | `0.1` | Seconds between samples, or 0 inside a triggered subsystem, to run at each trigger |

### DiscreteStateSpace

A sampled linear system given by A, B, C and D.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| A (`A`) | `0.5` | One row and one column for each state, such as [0, 1; -4, -0.8] |
| B (`B`) | `1.0` | One row for each state, one column for each input |
| C (`C`) | `1.0` | One row for each output, one column for each state |
| D (`D`) | `0.0` | One row for each output, one column for each input; 0 for none |
| Initial conditions (`x0`) | `0.0` | One value for each state, or one for all |
| Sample time (s) (`period`) | `0.1` | Seconds between samples, or 0 inside a triggered subsystem, to run at each trigger |

## Routing

### Mux

Joins signals into one vector.

Inputs: `in1`, `in2`. Outputs: `out` (2-element vector).

| Setting | Default | Meaning |
|---|---|---|
| Number of inputs (`inputs`) | `2` | Number of scalars, or a list of sizes such as [[3], []] |

### Demux

Splits a vector into parts.

Inputs: `in` (2-element vector). Outputs: `out1`, `out2`.

| Setting | Default | Meaning |
|---|---|---|
| Number of outputs (`outputs`) | `2` | Number of scalars, or a list of sizes such as [[3], []] |

### Selector

Picks elements out of a vector.

Inputs: `in` (3-element vector). Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Elements (`indices`) | `1` | Element numbers, such as [3, 1] |
| Input length (`n`) | `3` | Elements in the input |

### BusCreator

Joins named signals into a bus.

Inputs: `a`, `b`. Outputs: `bus` (2-element vector).

| Setting | Default | Meaning |
|---|---|---|
| Signals (`signals`) | `a, b` | Names, with sizes for vectors and matrices, such as position[3], mass |

### BusSelector

Takes signals out of a bus by name.

Inputs: `bus` (2-element vector). Outputs: `a`, `b`.

| Setting | Default | Meaning |
|---|---|---|
| Signals in the bus (`signals`) | `a, b` | Names, with sizes for vectors and matrices, such as position[3], mass |
| Selected signals (`select`) | blank | Names to output, or blank for all |

### Goto

Sends a signal to From blocks with the same tag, without a wire.

Inputs: `in`. Outputs: none.

| Setting | Default | Meaning |
|---|---|---|
| Tag (`tag`) | `A` | Any text, such as airspeed |
| Where the tag can be used (`scope`) | `local` | local: From blocks in the same diagram. global: anywhere in the model. One of `local`, `global` |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### From

Receives the signal of the Goto block with the same tag.

Inputs: none. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Tag (`tag`) | `A` | The tag of a Goto block |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

## Viewing

### Scope

Plots one or more signals.

Inputs: `in`. Outputs: none.

| Setting | Default | Meaning |
|---|---|---|
| Number of inputs (`inputs`) | `1` | Number of signals, or a list of sizes such as [[3], []] |
| Size of each signal (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |
| Plots (`layout`) | `overlay` | All in one plot, or each in its own. One of `overlay`, `separate` |
| Labels (`labels`) | blank | Such as target, speed. Blank for the names of the signals connected |

### ToWorkspace

Stores a signal in a Julia variable after a run.

Inputs: `in`. Outputs: none.

| Setting | Default | Meaning |
|---|---|---|
| Variable name (`variable`) | `signal` | Holds time and values |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

## Flight

### Gravity

The acceleration of gravity at an altitude.

Inputs: `altitude`, `latitude`. Outputs: `g`.

| Setting | Default | Meaning |
|---|---|---|
| Model (`model`) | `wgs84` | wgs84 also needs the latitude in radians; inverse_square is for a round Earth. One of `wgs84`, `inverse_square` |

### Atmosphere

Density, pressure, temperature and speed of sound of the standard atmosphere, up to 84.8 km.

Inputs: `altitude`. Outputs: `density`, `pressure`, `temperature`, `speed_of_sound`.

| Setting | Default | Meaning |
|---|---|---|
| Temperature offset (K) (`temperature_offset`) | `0.0` | Added to the standard temperature, such as 15 for a hot day |

### FlightGear

Shows the aircraft in 3D in FlightGear.

Inputs: `north`, `east`, `altitude`, `attitude` (3-element vector). Outputs: none.

| Setting | Default | Meaning |
|---|---|---|
| Latitude (`latitude`) | `37.6189` | Of the point north = 0, east = 0, in degrees |
| Longitude (`longitude`) | `-122.375` | In degrees, negative to the west |
| Address (`address`) | `127.0.0.1` | 127.0.0.1 is this computer |
| Port (`port`) | `5500` | Of UDP, from 1 to 65535 |
| Sample time (s) (`period`) | `0.02` | Seconds between samples |

### FlightGearControls

The controls that a pilot moves in FlightGear.

Inputs: none. Outputs: `aileron`, `elevator`, `rudder`, `throttle`, `flaps`.

| Setting | Default | Meaning |
|---|---|---|
| Port (`port`) | `5501` | Of UDP, from 1 to 65535 |
| Sample time (s) (`period`) | `0.02` | Seconds between samples |

### ArduPilot

Lets ArduPilot's simulator (SITL) fly the model.

Inputs: `rates` (3-element vector), `acceleration` (3-element vector), `attitude` (3-element vector), `velocity` (3-element vector), `position` (3-element vector). Outputs: `servos` (8-element vector).

| Setting | Default | Meaning |
|---|---|---|
| Channels (`channels`) | `8` | How many servo outputs to use |
| Output (`output`) | `pwm` | pwm: 1000 to 2000 µs. scaled: -1 to 1. One of `pwm`, `scaled` |
| Sample time (s) (`period`) | `0.0025` | Seconds between samples |
| Port (`port`) | `9002` | Of UDP, from 1 to 65535 |
| Seconds to wait for ArduPilot (`wait`) | `60.0` | Before the run gives up |
| Address (`address`) | `0.0.0.0` | Where to listen; 127.0.0.1 for this computer only |

## Your own

### Formula

Computes a formula you type.

Inputs: `u`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Formula (`expression`) | `u^2` | Such as a * sin(b) + 1, or a > 0 ? a : 0. Separate several with ; |
| Inputs (`inputs`) | `u` | Names, with sizes for vectors and matrices, such as position[3], mass |

### JuliaFunction

Calls a Julia function you have written.

Inputs: `u`. Outputs: `y`.

| Setting | Default | Meaning |
|---|---|---|
| Function name (`function`) | `identity` | Name of a function defined at the Julia prompt |
| Inputs (`inputs`) | `u` | Names, with sizes for vectors and matrices, such as position[3], mass |
| Outputs (`outputs`) | `y` | Names, with sizes for vectors and matrices, such as position[3], mass |

## Control

### PID

A PID controller, continuous or sampled, with limits.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Proportional gain (`Kp`) | `1.0` | Acts on the error itself |
| Integral gain (`Ki`) | `0.0` | Acts on the error added up over time |
| Derivative gain (`Kd`) | `0.0` | Acts on how fast the error changes |
| Derivative filter (rad/s) (`filter`) | `100.0` | Smooths the derivative; lower is smoother |
| Sample time (s) (`period`) | `0.0` | Seconds between samples, or 0 for a continuous controller |
| Lower limit (`lower`) | `-inf` | Lowest output, or -inf for none |
| Upper limit (`upper`) | `inf` | Highest output, or inf for none |
| Anti-windup (`anti_windup`) | `back-calculation` | How to stop the integral growing at a limit. One of `back-calculation`, `clamping`, `none` |
| Tracking gain (1/s) (`tracking`) | `0.0` | For back-calculation, or 0 to choose it |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

## Tables

### Lookup1D

Reads a value from a table.

Inputs: `in`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Inputs (`x`) | `[0.0, 1.0, 2.0]` | Increasing input values |
| Outputs (`values`) | `[0.0, 1.0, 4.0]` | One output for each input |
| Beyond the table (`outside`) | `hold` | Hold the end value, or continue the line. One of `hold`, `extrapolate` |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### Lookup2D

Reads a value from a table with two inputs.

Inputs: `x`, `y`. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Row inputs (x) (`x`) | `[0.0, 1.0]` | Increasing values, one for each row |
| Column inputs (y) (`y`) | `[0.0, 1.0]` | Increasing values, one for each column |
| Outputs (`table`) | `[0.0, 0.0; 0.0, 1.0]` | A matrix, such as [0, 1; 2, 3] |
| Beyond the table (`outside`) | `hold` | Hold the end value, or continue the line. One of `hold`, `extrapolate` |

## Subsystems

### Inport

An input of a subsystem, or of the whole model.

Inputs: none. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### Outport

An output of a subsystem, or of the whole model.

Inputs: `in`. Outputs: none.

| Setting | Default | Meaning |
|---|---|---|
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### Subsystem

A diagram inside a block.

Its ports are the `Inport` and `Outport` blocks inside, and `enable` or `trigger` if it does not always run.

| Setting | Default | Meaning |
|---|---|---|
| Runs (`runs`) | `always` | enabled: while the enable input is above 0. rising, falling, either: once each time the trigger input crosses 0 that way. One of `always`, `enabled`, `rising`, `falling`, `either` |
| States when enabled again (`states`) | `held` | If enabled: whether states are held or start afresh when it is enabled again. One of `held`, `reset` |
| Outputs while off (`outputs`) | `held` | If enabled: whether outputs are held or become 0 while it is off. One of `held`, `reset` |

### ModelReference

A model from a file of its own, which many models can use.

Its ports are the `Inport` and `Outport` blocks inside, and `enable` or `trigger` if it does not always run.

| Setting | Default | Meaning |
|---|---|---|
| Model file (`file`) | blank | Such as engine.toml, in the same folder as this model |
| Variables (`variables`) | none | New values for variables of that model, such as mass = 5, K = Kp |
| Runs (`runs`) | `always` | enabled: while the enable input is above 0. rising, falling, either: once each time the trigger input crosses 0 that way. One of `always`, `enabled`, `rising`, `falling`, `either` |
| States when enabled again (`states`) | `held` | If enabled: whether states are held or start afresh when it is enabled again. One of `held`, `reset` |
| Outputs while off (`outputs`) | `held` | If enabled: whether outputs are held or become 0 while it is off. One of `held`, `reset` |

## Live

### Keyboard

A control moved with two keys while the model runs.

Inputs: none. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Key to increase (`increase`) | `ArrowUp` | A letter, digit, Space, or a name such as ArrowRight or PageUp |
| Key to decrease (`decrease`) | `ArrowDown` | As above |
| Rate (`rate`) | `2.0` | Change per second while a key is held |
| When released (`released`) | `return` | return: back to the initial value, like a stick. stay: like a throttle. One of `return`, `stay` |
| Initial value (`x0`) | `0.0` | Where it starts |
| Lower limit (`lower`) | `-1.0` | Lowest output |
| Upper limit (`upper`) | `1.0` | Highest output |
| Sample time (s) (`period`) | `0.02` | Seconds between samples |

### Joystick

Reads a joystick, gamepad or USB transmitter.

Inputs: none. Outputs: `axes` (4-element vector), `buttons` (4-element vector).

| Setting | Default | Meaning |
|---|---|---|
| Number of axes (`axes`) | `4` | How many to read, from -1 to 1 |
| Number of buttons (`buttons`) | `4` | How many to read, 1 while pressed |
| Device (`number`) | `1` | Which one, if there are several |
| Dead zone (`dead_zone`) | `0.05` | This close to the centre counts as 0 |
| Sample time (s) (`period`) | `0.02` | Seconds between samples |

### UDPSend

Sends a signal to another program or computer.

Inputs: `in`. Outputs: none.

| Setting | Default | Meaning |
|---|---|---|
| Address (`address`) | `127.0.0.1` | 127.0.0.1 is this computer |
| Port (`port`) | `5000` | Of UDP, from 1 to 65535 |
| Format (`format`) | `float64` | How each number is written. One of `float64`, `float32`, `text` |
| Byte order (`byte_order`) | `little` | Which byte of a number comes first. One of `little`, `big` |
| Sample time (s) (`period`) | `0.02` | Seconds between samples |
| Signal size (`size`) | scalar | Blank for a scalar, 3 for a 3-vector, [3, 3] for a matrix |

### UDPReceive

Receives a signal from another program or computer.

Inputs: none. Outputs: `out`.

| Setting | Default | Meaning |
|---|---|---|
| Port (`port`) | `5001` | Of UDP, from 1 to 65535 |
| Format (`format`) | `float64` | How each number is written. One of `float64`, `float32`, `text` |
| Byte order (`byte_order`) | `little` | Which byte of a number comes first. One of `little`, `big` |
| Initial output (`x0`) | `0.0` | Output until data arrives, which also sets the signal size |
| Sample time (s) (`period`) | `0.02` | Seconds between samples |
| Address (`address`) | `127.0.0.1` | 0.0.0.0 to receive from other computers too |

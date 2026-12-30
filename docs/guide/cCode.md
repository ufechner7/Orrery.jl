# C code

When a controller works in simulation, it still has to run on a real processor. Embody writes a sampled controller as C code, so
that you do not have to translate it by hand, and then tests that the C code does the same as the model.

The generator is tested, but not certified. Always test the code of your own controller, as shown
[below](#testing-the-c-code-in-the-loop-sil).

## Generating the code

Put the controller into a subsystem, select it, and press **C code**. The window shows the two files, and **Save both files…** puts
them in a folder. In code:

```julia
file = joinpath(pkgdir(Embody), "examples", "digital_motor_control.toml")
generate_c(load_model(file), "controller"; folder = mkpath("firmware"))
```

This writes `controller.h` and `controller.c`. Call them from your own program:

```c
#include "controller.h"

controller_state  state;
controller_input  input;
controller_output output;

controller_init(&state);                          // once, at the start

// then every CONTROLLER_PERIOD seconds, from a timer:
input.error = target - read_speed();
controller_step(&state, &input, &output);
set_voltage(output.voltage);
```

The names come from the `Inport` and `Outport` blocks. The code needs only the C mathematics library and
allocates no memory. The gains are written into it as numbers, so generate it again after changing one.

### Sample times

Blocks can have different sample times. `CONTROLLER_PERIOD` is then the longest time that fits all of them:
0.01 for blocks at 0.01 s and 0.05 s. Always call the step function that often. It counts the calls, and
runs the slower blocks in every fifth one.

## What can be converted

Most sampled blocks can be converted, and so can enabled and triggered subsystems inside the controller. A trigger is noticed at the next
call, so a pulse shorter than the period can be missed.

To be converted, the controller must:

- contain no continuous blocks. Use `DiscreteIntegrator` instead of `Integrator`, and give a `PID` a sample time;
- not be an enabled or triggered subsystem itself. Convert a subsystem around it, so that the signal that makes it run is included;
- contain no `JuliaFunction`, `RateLimiter`, or block that depends on the time, such as a `Formula` that uses `t`.

If something cannot be converted, a message names each block and says what to use instead. Between samples
the C keeps its last outputs. Put a `ZeroOrderHold` at each input to make the simulation do exactly the same.

## Testing the C code in the loop (SIL)

A software-in-the-loop (SIL) test runs your compiled C code in the model, in place of the controller. Select
the controller, press **C code**, then **Test C code (SIL)**. The model runs twice, with the controller and with
its C code. In code:

```julia
file = joinpath(pkgdir(Embody), "examples", "digital_motor_control.toml")
result = sil_test(load_model(file), "controller"; stop = 3)
result.passed                                                       # true or false
plot_signals(["model" => result.model, "C code" => result.code], "controller.voltage")
```

![The result of a SIL test: passed, with a table of the signals and the coverage](../images/silTest.jpg)

- **Passed** means that every input and output of the controller was the same in both runs, at every step. The
  largest difference allowed is a millionth of the signal's largest value. Change it with `tolerance`.
- **Coverage** lists the lines of C that never ran, and decisions that never went both ways. That code is
  not tested yet. Change the target, add a disturbance or start another way until it is.
- **Plot both runs** shows them together. Choose **Difference** to see one minus the other.

In both runs the controller reads its inputs once per step, as on a real processor. So the results can differ a
little from a normal run if the controller has a path without a sampled block.

The test needs a C compiler: gcc or clang in the path, or on Windows gcc in WSL. Coverage needs gcc.

| Simulink® feature | Here |
|---|---|
| Model in the loop: normal simulation | **Run**, or `simulate` |
| Software in the loop: SIL mode and SIL/PIL Manager | **Test C code (SIL)**, or `sil_test` |
| Code coverage in SIL | `result.coverage` |
| Processor in the loop (PIL) | Not yet |

A pass shows that the C does what the model does, in the cases you ran. It does not show that the design is
right, or how fast the code runs. Your processor, timing and wiring are not part of it, so try those on the bench.

MATLAB and Simulink are registered trademarks of The MathWorks, Inc.

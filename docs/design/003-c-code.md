# Design note 003: C code

`generate_c` writes a sampled controller as two C files. The controller can have several sample times, and
enabled and triggered subsystems. The code is in `src/ccode.jl`.

## How it works

1. Take the model inside the subsystem, whose `Inport` and `Outport` blocks become the fields of the
   input and output structures.
2. Flatten and sort it with the same functions as a simulation.
3. Keep only the blocks that an `Outport` depends on, also through states.
4. Stop with a list of every block that cannot be converted, and why.
5. For each block, in order, write the C for its outputs. Then write the outputs of the controller, and
   then each block's next states. This is the order in which the engine runs a sample.

Each block type has three small functions: `c_states`, `c_outputs` and `c_update`. A block without them
gives a clear message, so a new block is never converted wrongly.

## Several sample times

The step function is called at the base period: the longest time that divides every sample time. For each
slower rate the state has a counter, and blocks at that rate run when it is 0. Their outputs are kept in
the state, because faster blocks read them in between. All blocks run in the first call, as in a simulation.

## Enabled and triggered subsystems

The flat model has a `GateControl` for each, and its blocks know which one they belong to. It becomes a
variable such as `hold_active`, and the code of its blocks goes inside `if (hold_active)`. An inner
subsystem is decided inside the `if` of the outer one, so it stays as it was while the outer one is off.

- Only the outputs of the subsystem are kept in the state. Nothing outside can read the other signals.
- With `states = "reset"`, the states inside get their first values when it is enabled again. That includes
  subsystems inside it. Outputs that are kept do not change.
- With `outputs = "reset"`, an output is 0 while the subsystem's own signal is off. If only one around
  it is off, it keeps its value.
- A trigger compares its signal with the call before. It cannot fire in the first call.

## Formulas

A `Formula` is already a tree of operations from a fixed list, so each one is written as its C equivalent.
Brackets keep the order of calculation. A power or remainder whose C version differs from Julia's for
negative numbers has a small function of its own.

## Decisions

| Decision | Choice | Trade-off |
|---|---|---|
| Parameters | Written into the code as numbers | Simple and fast, but a new gain means generating again |
| Number type | `double` | Same results as Julia, but slow on processors without hardware for it |
| State | In a structure owned by the caller | Several copies can run at once, and nothing is hidden |
| Memory | No allocation, no global variables | Large matrices are temporary variables on the stack |
| Continuous blocks | Refused | The user chooses how to make them sampled |
| Names | Kept where C allows; other characters become their Unicode number | |

## What can differ from a simulation

- Between samples the C outputs stay as they were. In a simulation, a path with no sampled block in it
  follows its input all the time. A `ZeroOrderHold` at each input removes the difference.
- Functions such as `sin` come from the C library, so the last digit can differ.
- In a real system the output appears after the calculation time, not at once.

## How we know it is right

`test/test_ccode.jl` compiles the C with warnings as errors and, on Linux, with checks for memory errors
and undefined behaviour. It then runs the C and the Julia model with the same random inputs and compares every output at every
step, to 12 digits. The models hold every block type that can be converted, with its different settings. Others have
switched subsystems inside each other in many combinations, or blocks, connections and sample times chosen at random.
Without a C compiler this test is skipped.

## Testing in the loop

`sil_test` in `src/sil.jl` compares two runs of the whole model. In one, each input of the controller goes
through a `ZeroOrderHold`. In the other, a `CProgram` block takes the controller's place.

- **A separate program.** The C runs in its own process and exchanges lines of text with Julia. A crash in it
  cannot stop Julia, gcc in WSL works too, and a board on a serial port could later answer the same messages.
- **Trying a step.** The engine may evaluate a block several times at one sample. The program does each step on
  a copy of the state, and keeps the copy only when the next message says that the step counted.
- **Algebraic loops.** An input that no output depends on immediately is marked so, as for any block. It is
  sent as 0 until the outputs are known, and with its real value before the step counts.
- **Memory checks.** The program is compiled with checks for memory errors and undefined behaviour where the compiler has them.
- **Coverage.** The steps that counted are run again in a second program compiled for `gcov`, so tries are not included.

`test/test_sil.jl` also changes the C on purpose, and checks that the test then fails.

## Later

`RateLimiter`, `float`, and processor-in-the-loop tests with an example on a board.

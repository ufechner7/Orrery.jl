# Design note 004: saved state, real time and links

## Expressions in settings

A setting in a model file can be `{ expr = "2*pi*f" }`, next to a value and `{ param = "f" }`. Opening a model must never run code from
the file, so the text is parsed by Julia but not evaluated by it: our own small evaluator allows numbers, variables, arithmetic, matrices
and the functions of the `Formula` block. Everything else is an error.

## State

`SimulationState` holds for each block its continuous and discrete states, outputs, conditions, and for controlled subsystems whether they
are on. It also holds when the first run began, because sample times count from there. Restoring it does not run
any block again, so a run in two parts equals one long run: to the last bit with fixed steps, and within the solver's tolerance with variable steps.

An operating point is something else. It is where a *new* run starts, and holds only what makes sense there.

## Real time

After each solver step, the run sleeps until the clock has caught up. If it is more than 0.25 s late, it gives up on the lost time and
reports it, since rushing afterwards would surprise a pilot. Steps are at most 0.02 s of real time, so motion is smooth.

`LiveRun` is what a run shares with the outside: pause, stop, held keys, and the signals recorded so far. The editor's page asks for these five
times a second and gets the run so far as if it were a finished one, so scopes need no second way to draw.

## Links

A block with a link is a sampled block with four extra functions, `open_link`, `receive!`, `send!` and `close_link`:

- `receive!` writes what arrived to the block's discrete state, once per sample and before any outputs. Evaluating the model
  therefore still has no side effects, whatever the solver tries, and saved state works as for other blocks.
- `send!` runs once all signals of that sample are known.
- Links are opened when a run starts and closed when it ends, also after an error. They stay closed while a model is opened, checked,
  trimmed or linearised, and while the package is compiled.

`ArduPilot` is the only block that waits. ArduPilot does not go on without an answer either, so the two stay in step at any speed. It
repeats a frame when an answer was lost; the block then repeats its answer and the model does not move.

FlightGear's packets have the versions 24 (motion) and 27 (controls), checked with FlightGear 2024.1.

## Packages

| For | Package |
|---|---|
| Atmosphere | ISAtmosphere |
| Position on the Earth | Geodesy |
| Joystick | GLFW |
| Noise that is the same in every Julia version | StableRNGs |

Gravity is one published formula (WGS 84) and written here, because the packages for it load gravity maps from satellites.

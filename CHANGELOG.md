# Changelog

## 0.1.0 (not yet released)

The first public version. The interface may still change.

- Block diagrams, continuous or sampled at fixed rates, built in Julia code or in a graphical editor
- Variable-step, stiff and fixed-step solvers, real-time runs, and runs that stop and go on later
- Trim, linearisation, and Bode and step plots
- C code from sampled controllers, with software-in-the-loop (SIL) tests
- Atmosphere, gravity, and a six degree of freedom aircraft as an example
- Links to keyboards, joysticks, UDP, FlightGear and ArduPilot
- Examples of a block around a simulator with its own solver, one of them a kite of SingleLineKites.jl
- A menu to run the examples and show their block diagrams, `examples/menu.jl`

### Known limits

- The automatic tests run on Windows and Linux, not on macOS, and do not cover the editor's page in the browser.
- The package is not certified or qualified for producing flight software.

# Changelog

## 0.1.0 (not yet released)

The first public version. The interface may still change.

### Models and simulation

- Block diagrams, continuous or sampled at fixed rates, built in Julia code or in a graphical editor
- Vector and matrix signals, buses, subsystems that can be enabled or triggered, and models that use other model files
- Variable-step, stiff and fixed-step solvers, real-time runs, and runs that stop and go on later
- In the editor, wires that can be moved by hand

### Analysis and control design

- Trim, linearisation, and Bode and step plots
- `tune` finds the gains of a model file that meet goals: settling time, rise time, overshoot, signal limits and
  disk margin. It needs NOMAD.jl and RobustAndOptimalControl.jl, which are loaded only if you use it
- C code from sampled controllers, with software-in-the-loop (SIL) tests

### Links and examples

- Links to keyboards, joysticks, UDP, FlightGear and ArduPilot
- Atmosphere, gravity, and a six degree of freedom aircraft as an example
- Examples of a block around a simulator with its own solver, one of them a kite of SingleLineKites.jl
- A menu to run the examples and show their block diagrams, `examples/menu.jl`

### Known limits

- Algebraic loops are reported, not solved.
- `tune` checks stability and margins at one operating point, and refuses models with several sample periods.
- The automatic tests run on Windows and Linux, not on macOS, and cover only a small part of the editor's page in the browser.
- The package is not certified or qualified for producing flight software.

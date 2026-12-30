# Troubleshooting

The editor lists problems with a model under the diagram, and `simulate` reports all of them together. Each message names the block it is
about. This table explains the most common ones.

| Message or problem | What to do |
|---|---|
| input `in` is not connected | Every input needs a wire. Connect it to a `Constant` of 0 if you do not need it |
| sizes differ | Set the same size on both blocks. Use `Mux` and `Demux` to join and split signals |
| algebraic loop | Each block in the loop needs the result of the one before at the same moment. Put a block that has memory in the loop, such as a `LowPassFilter`, an `Integrator`, or in a sampled system a `UnitDelay` |
| there is no variable named `K` | Add it to the model variables, or define it at the Julia prompt |
| there is no file `engine.toml` in the folder … | See [Using a model in many places](models.md#using-a-model-in-many-places) |
| A signal may be growing without limit | The model is unstable. Check the sign of each feedback first |
| A run is very slow | Try **Variable: stiff**. See [Choosing a solver](simulation.md#choosing-a-solver) |
| cannot listen on UDP port … | Another program or run uses the port, or the system keeps it for itself. Close the other one, or choose another port in both programs |
| The keys do nothing | Tick **Real time**, and click in the editor's window |
| A short pulse is missed | Give `simulate` a smaller `maxstep` |
| Julia is not responding | Julia was closed. Save your work with **Save as**, then start the editor again |
| The editor looks the same after an update | Restart Julia |

## Algebraic loops

An algebraic loop is a circle of blocks in which each needs the result of the one before at the same moment. A `Gain` that feeds its own
input through a `Sum` is the simplest case. Embody reports such a loop and names the blocks in it, but does not solve it.

Real systems rarely respond without any delay, so the usual remedy is to model what was left out: the lag of a sensor or an actuator as a
`LowPassFilter`, or in a sampled controller the time of one sample as a `UnitDelay`.

## Getting help

`?` before a name shows its help at the Julia prompt, such as `?simulate`. If you think you have found an error in Embody, please open
an [issue](https://github.com/aryanptel/Embody.jl/issues) with the model file, the message, and the versions of Julia and Embody.

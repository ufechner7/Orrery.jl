# The editor

The editor is a window for drawing, running and examining models. Start it from the Julia prompt:

```julia
open_editor()                   # an empty diagram
open_editor("motor.toml")       # a model file, new or existing
```

The block library is on the left, the diagram in the middle, and the properties of whatever you select on the right. The window
fills the screen when it opens. Press F11 to hide the taskbar and the title bar too, and again to bring them back.

## Drawing a diagram

| To | Do |
|---|---|
| Add a block | Drag it from the library, or click it there |
| Connect | Drag from port to port. An output can feed many inputs, but an input has one source |
| Move a wire | Drag a part of it sideways. It stays there, and stretches when a block moves. To undo this later, click the wire and press **Route automatically** in the panel |
| Name a signal | Double-click its wire and type, or click the wire and use the panel. An empty name takes it away |
| Change settings | Click a block and use the panel on the right, or double-click the block |
| Hide a side panel | Click the narrow bar beside it, and again to bring it back |
| See signals | Connect them to a `Scope`, run, and double-click the scope. Or press **Plot signals** to choose any signal |
| Add a signal to a scope | Drag a wire onto the scope. It gets another input if all are taken |
| Select several blocks | Shift+click, or drag around them |
| Move the view, zoom | Right-drag, mouse wheel |
| Fit the model in the window | Space |
| Flip a block | F |
| Group blocks into a subsystem | Ctrl+G |
| Go into a subsystem, and out | Double-click, Esc |
| Copy, paste, duplicate | Ctrl+C, Ctrl+V, Ctrl+D |
| Undo, redo | Ctrl+Z, Ctrl+Y |
| Run | Ctrl+Enter |
| Open, save, save as | Ctrl+O, Ctrl+S, Ctrl+Shift+S |

Two ports can be connected only if their signals have the same size. A signal is a single number unless you set another size on
the block. [Vectors, matrices and buses](models.md#vectors-matrices-and-buses) explains this further.

The editor checks the model as you work and lists any problems under the diagram. Click a problem to see the block it is about.
A model can run once the list is empty.

## Settings

A setting can be:

- a number, a vector such as `[1, 2, 3]`, or a matrix such as `[1, 2; 3, 4]`;
- the name of a variable, such as `Kp`;
- a calculation, such as `2*pi*f` or `[wn^2, 2*zeta*wn; 0, 1]`.

A calculation can use arithmetic and functions such as `sqrt`, `sin` and `max`, but no other Julia code. This is a safety
measure: a model file from somebody else cannot run code on your computer when you open it.

## Variables and the Julia workspace

With variables you can change a value in one place and use it in many blocks. Type the name of a variable in any setting. The editor
looks for it in this order:

1. in the **model variables**, which are saved with the model. They are in the panel on the right when nothing is selected;
2. in the variables you have defined at the Julia prompt.

The editor and the Julia prompt share these variables, as Simulink® does with the MATLAB workspace. After each run, the
results are in `out`:

```julia
Kp = 3                  # type Kp in a block to use it; run again after changing it
out.time                # after a run, `out` holds the results
out["scope.in"]         # the signal shown by the scope named "scope"
```

If others should be able to run your model, store the values it needs in the model variables. Each run replaces `out`, so
copy it to another name if you want to compare two runs in Julia.

## Scopes and plots

There are two ways to look at signals:

- A **`Scope`** block belongs to the diagram and shows the signals connected to it. Drag each wire onto the scope: it adds an input when
  all are taken, and takes on the size of the signal. In its settings, **Plots** puts the signals in one plot or each in its own,
  and **Labels** names them, as in `target, speed`.
- **Plot signals** in the toolbar lists every signal of the last run. Choose the ones you want to see. A model needs no scopes at all for
  this.

![The window of Plot signals, with the speed of a motor, its target, and a table of measurements](../images/plotSignals.jpg)

Both windows have the same tools:

| To | Do |
|---|---|
| Read values | Point at the plot |
| Zoom in | Drag sideways for a time range, up or down for a range of values, or diagonally for both. The mouse wheel zooms in time |
| Move, show everything | Right-drag, double-click |
| Hide a line | Click its name |
| Read values and times exactly | **Cursors**: drag the two lines, or type their times |
| Measure | **Measure**: minimum, maximum, mean, RMS, standard deviation, peak to peak, rise time, settling time and overshoot, of what is on screen or between the cursors |
| See frequencies | **Spectrum**, of the same part. The average, at 0 Hz, is left out |
| Compare with an earlier run | Choose it in the list. **Difference** plots the latest run minus the earlier one. The last five runs are kept |
| Save | **Save…**: the numbers as CSV, or a picture on white for a document |

One plot shows up to eight lines.

## Signal names

A signal can have a name of its own, such as `pitch rate`. Double-click its wire and type the name. The name is saved with the model. It
is shown on the wire, in plots and in saved data, and it finds the signal in Julia:

```julia
model = load_model("ramp.toml")
name_signal!(model, "x.out", "height")          # the same from code
out = simulate(model; stop = 5)
out["height"][end]
```

- All branches of a wire carry the same signal, so they share the name.
- Two signals in one diagram cannot have the same name, and a name cannot contain any of `. / , [ ] "`.
- For a signal inside a subsystem, put the subsystem first: `out["controller/error"]`.
- If a block has the same name as a signal, the signal is meant. `out["block.port"]` always means that port.
- After changing a name in the editor, run again to see it in plots and in `out`.

MATLAB and Simulink are registered trademarks of The MathWorks, Inc.

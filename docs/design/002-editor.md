# Design note 002: the graphical editor

**Status:** first version built, then restyled to look and work like the Simulink® editor.

## Shape

`open_editor()` starts a small web server inside Julia and opens its page in a window of
its own, using the app mode of Edge or Chrome. The page draws and edits the model.
Julia checks it, runs it and writes the file.

| Part | Where |
|---|---|
| Block types and their settings | `src/library.jl` |
| Model files | `src/modelfile.jl` |
| Server | `src/editor.jl` |
| Page | `editor/`, plain JavaScript and SVG with no build step |

## Principles

- **The rules exist once, in Julia.** After every change the page sends the whole
  model to be checked, and gets back each block's ports and a list of problems. The
  page never decides for itself whether a connection is valid.
- **One layout for a model.** The page, the server and the file use the same
  structure, so there is nothing to convert.
- **New blocks need no page changes.** A block registered with `register_block!`
  appears in the library with its settings. `shapes.js` can add a nicer symbol.
- **`app.root` is the whole model, and `app.doc` the diagram shown.** They differ inside a
  subsystem. Julia names blocks by their full path, such as `controller/gain`.
- **Undo stores whole models.** Every change goes through `edit` or `commit` in
  `model.js`. This is simple, and cannot get out of step.

## Look

People who know the Simulink editor should feel at home, so this one follows the same
conventions: a triangle for a gain, a round sum, `1/s` for an integrator, a black bar
for a mux, open arrowheads on unconnected ports, a toolstrip, a library with pictures,
a parameter dialog on double-click and dark scope windows.

- These are common symbols of control engineering, and every one is drawn here in
  `shapes.js` and `index.html`. **Do not copy or trace** MathWorks' icons, artwork,
  logo or documentation, and do not suggest that the project is connected to them.
- A sum has its second input below when it has two inputs, and one above and one
  below when it has three. With any other number it is a box.
- The editor is always light, whatever the system theme.
- Scope lines use a fixed colour order that was checked for colour blindness on the
  dark screen. From the fifth line on they are also dashed.

## Signal names

A name belongs to an output, and is stored on each wire from it (`name` in `[[connections]]`), so it follows when blocks are
renamed, copied or grouped. In Julia it is in `Model.signals`, one table for each diagram.

## Plots

- `editor/plot.js` draws axes, `signals.js` a plot of signals with its tools, and `scopes.js` the windows.
  Scopes, the window for any signal and `plot_signals` all use the same view.
- **Julia keeps the runs and the page asks for what it shows** (`src/plots.jl`). Long signals are thinned, so the page asks
  again after zooming. Measurements use every recorded point, with the functions of `src/postprocess.jl`, so
  the page and a script always agree.
- The last five runs are kept, or fewer above 1 GB.
- **A signal is a straight line between points, and jumps where a time appears twice.** Every average is over time,
  because the solver's steps vary.
- `RecipesBase` lets the package Plots draw results without this package needing it.

## Workspace

The rules follow those of Simulink models, and are in `src/workspace.jl`.

- A name in a block means the model's own variable, or else a global variable of the
  workspace, normally `Main`. `load_model` does the same.
- Each run in the editor sets `out` in the workspace, and the variables named by
  `ToWorkspace` blocks, replacing any earlier values.
- The page asks for the variables again when its window gets the focus and before each
  run, so there is nothing to refresh by hand.
- Only plain numbers, vectors and matrices are used. Names are looked up, never run
  as code.

## Trim and linearise

The window's choices are stored in the model as `[analysis]`, and the solver in
`[simulation]`, so that the file repeats the same work. `simulation.from = "trim"` finds the
point anew at each run. The page follows block names when they change. Results go to the
workspace as `op` and `lin`. Bode and step plots are drawn by
`editor/responses.js` with the same code as scopes, from curves sent along with the linear model. The server side is `src/analysis.jl`.

Linear analysis points are marked by right-clicking a wire, or in the panel when a wire is
selected. They follow names in the same way, and go when their signal does.

## Models of the workspace

`open_editor(model)` shows a `Model` of the workspace, and both sides can change it. A model remembers how the
editor shows it: a `Drawing` (`src/drawing.jl`) holds the document of the page and `document(model)` at that
time. When these no longer agree, the model was changed in Julia. The new document then keeps the
positions, variables and expressions of blocks whose settings are the same as before. Files keep a drawing
too, so `load_model`, a change and `save_model` do not lose it.

Every drawing has a number, and the page sends the number that it has:

- After each change on the page, `check` builds the model. If nothing is wrong, the contents of the `Model`
  are replaced, so every variable that holds it sees the change. If the number is old, the page gets the
  newer document instead.
- Once a second, and only while it is visible and the user is not in the middle of something, the page asks
  for `changes`. This never changes the model, so it does not disturb a script that is running.
- The page sends one of these requests at a time, so it always knows the latest number.

Several windows can show the same model.

## Safety

- The server only accepts connections from this computer.
- Every request needs a random token, given to the page in its address. Other web
  pages can reach the server but cannot know the token.
- The server can write only the file named in `open_editor(path)`. A model used by it opens in a
  window and server of its own, by the same function. Other files are opened
  and saved by the browser's own file dialogs.
- Opening a model never runs code from it.

## Known limits

- Hand-placed wire bends are missing, and a subsystem cannot be ungrouped
  except by undoing.
- A browser does not tell where a file it opened is. A model opened that way looks for the
  files it uses in Julia's current folder, and the panel on the right says so.
- Opening and saving through file dialogs needs Edge or Chrome. Other browsers fall
  back to uploading and downloading.
- The page has no automated tests yet; the server and file format do.

MATLAB and Simulink are registered trademarks of The MathWorks, Inc.

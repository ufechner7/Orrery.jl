# Getting started

This chapter builds a small control loop, first in the editor and then in code. It takes about ten minutes and introduces
the steps that every model has in common: place blocks, connect them, run, and look at the result.

## The system

The loop makes a slow system follow a target. The system is a first-order lag, with the transfer function

```text
G(s) = 1 / (s + 1)
```

Left alone, it takes about 4 seconds to respond to a step. A PID controller compares the output with the target and drives
the system so that the difference becomes small.

## Your first model

1. At the Julia prompt, open the editor on a new file. The file is created when you first save.

   ```julia
   using Embody
   open_editor("first_loop.toml")
   ```

2. Drag these blocks from the library on the left onto the canvas, in this order from left to right:
   `Step`, `Sum`, `PID`, `TransferFunction` and `Scope`. To find a block, type its name in the search box.
   The default `TransferFunction` is already the system above.
3. Click the `Sum`. In the panel on the right, set **List of signs** to `+-`, so that it subtracts its second input
   from the first. Its output is then the error: target minus output.
4. Drag from port to port to connect the blocks: `Step` to the first input of `Sum`, `Sum` to `PID`, `PID` to
   `TransferFunction`, and `TransferFunction` to `Scope`.
5. Close the loop. Connect the output of `TransferFunction` also to the second input of `Sum`, which is below the circle.
6. Click the `PID` and set **Proportional gain** to `4`.
7. Press **Run**. A scope window opens and shows the output.

The target steps from 0 to 1 at 1 second. The output follows, but it stops at 0.8. This is not a mistake in the model. With
proportional control alone, the controller needs an error to produce an output, so some error always remains. For this
system, the output settles at

```text
Kp / (1 + Kp) = 4 / (1 + 4) = 0.8
```

An integral part removes that error, because it keeps adding to the output until the error is zero:

8. Set **Integral gain** to `3` and run again. The output now reaches 1.
9. Press **Ctrl+S** to save the model.

![The finished loop, with the scope showing that the output reaches 1](../images/firstModel.jpg)

## The same model in code

Everything the editor does is also available in Julia. These lines build the same loop:

```julia
using Embody

model = Model("first_loop")
add!(model, "target", Step(time = 1))
add!(model, "error", Sum("+-"))
add!(model, "controller", PID(4, 3))                         # proportional and integral gain
add!(model, "plant", TransferFunction([1], [1, 1]))          # 1 / (s + 1)

connect!(model, "target.out" => "error.in1")
connect!(model, "error.out" => "controller.in")
connect!(model, "controller.out" => "plant.in")
connect!(model, "plant.out" => "error.in2")                  # the feedback

out = simulate(model; stop = 10)
out["plant.out"][end]                                        # 0.9998, close to the target of 1
plot_signals(out, "target", "plant")
```

Each block has a name, and a wire goes from `"block.port"` to `"block.port"`. The result holds every signal, not only those
connected to a scope. To see this model as a diagram, call `open_editor(model)`.

## Where to go next

- [The editor](editor.md) describes the tools for drawing, plotting and measuring.
- [Building models](models.md) covers subsystems, vectors and your own calculations.
- [Analysis and control design](analysis.md) shows how to find good gains instead of guessing them, as was done here.

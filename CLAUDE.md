# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

The repository is named Orrery.jl, but the Julia package in it is **`Embody`** (`src/Embody.jl`), called `SimulationLink` before upstream (`aryanptel/Embody.jl`) renamed it: block-diagram modelling and simulation in the style of the Simulink® software, with a graphical editor, trimming, linearisation, controller tuning and C code generation.

## Commands

```bash
julia --project=. -e "using Pkg; Pkg.instantiate()"                        # once
julia --project=. test/test_model.jl                                       # one test file, seconds
julia --project=. -e 'using Pkg; Pkg.test(test_args = ["model", "order"])' # named test files, in the test sandbox
julia --project=. -e "using Pkg; Pkg.test()"                               # all tests, slow
julia --project=. -i -e "using Embody; open_editor()"                      # the editor
julia --project=. -i examples/menu.jl                                      # a menu of the examples
julia --project=. docs/make_blocks.jl                                      # rewrite docs/blocks.md
```

- Each test file is a module of its own and can be run or included directly. The exception is `test_quality.jl`, which needs Aqua and so `Pkg.test`. A new test file must be added to `FILES` in `test/runtests.jl`.
- The tests of C code (`ccode`, `sil`) need gcc, clang or `CC`. Without a compiler, the parts that compile C are skipped.
- Format with JuliaFormatter: `using JuliaFormatter; format(".")`. It is not a dependency of the project.
- Documentation website: `julia --project=docs docs/make.jl`, after `Pkg.develop(path = ".")` in that project. `docs/src/` is generated, so edit the originals.
- CI runs Julia 1.10 and the latest 1.x on Linux and Windows. Do not use features newer than 1.10.

## Architecture

The design notes in `docs/design/` (001 engine, 002 editor, 003 C code, 004 state, real time and links) explain the reasons for the design. Read the relevant one before changing that part, and update it when the design changes. `docs/review_findings.md` lists the bugs found at commit `9488072`, all fixed since, and the weak spots of the architecture.

All of `src/` is one flat module, and the order of the `include`s in `src/Embody.jl` matters.

**Pipeline:** `Model` → `flatten` (removes subsystems and `Goto`/`From`, gives blocks path names such as `controller/gain`) → sort by feedthrough (`order.jl`) → `compile` (`CompiledModel`, one `BlockRunner` per block, with views into flat signal and state arrays) → run. `simulate.jl` prepares and records a run; the step loops are in `fixed_steps.jl` and `variable_steps.jl`. Trimming and linearising use the same `CompiledModel`, with `linear_form` applied to every block. `tune.jl` searches for gains of a model file that meet goals; it needs NOMAD and RobustAndOptimalControl, which are weak dependencies reached through `ext/TuningExt.jl`. `ccode.jl` reuses flattening and sorting but not the compiled model.

**Block contract** (`interface.jl`): a block is an immutable struct that extends only the functions it needs. Rules that are easy to break:

- `outputs!`, `derivatives!` and the like have no side effects, because the solver retries steps. Memory belongs in `x` or `z`, and changes in `update!`, `accept!` or `event!`.
- A wrong `feedthrough = false` gives wrong results silently.
- A block whose output has a kink or jump that depends on signals needs `condition_count` and `conditions!`, so that the solver stops there. One that remembers the past needs `linear_form` and `keep_state`, and `resume!` if it remembers times. Nothing reports it when these are missing.
- Do not convert values to `Float64` in these functions.
- Only sampled blocks can exchange data with the outside, through `open_link`, `receive!`, `send!` and `close_link`.

**Gates:** enabled and triggered subsystems become `GateControl` and `GateOutput` blocks (`gates.jl`). They interact with the evaluation modes `:step`, `:decide` and `:follow` (explained in `compile.jl`) and with repeated steps at events. Small changes here break distant cases, so run `conditional`, `events`, `state` and `ccode` after changing it.

**Timing:** sample periods are exact fractions, counted as whole ticks of a base period. A time that occurs twice in the results is a jump, with the values before and after it.

**Adding or changing a block** touches several files:

1. The struct and its functions in `src/blocks/`, the export, and a help text (tested for every public name).
2. `register_block!` in `src/library.jl`, which puts it in the editor and in model files.
3. For sampled controllers: `c_states`, `c_outputs` and `c_update` in `src/ccode.jl`. Without them, `generate_c` refuses the block.
4. Optionally a symbol in `editor/shapes.js`. The page needs no other change.
5. `docs/blocks.md`, by running `docs/make_blocks.jl`. A test fails if it is out of date.

**Model files** are TOML (`modelfile.jl`). Loading one must never run code from it: block types and function names are looked up, and expressions go through our own evaluator (`expressions.jl`). Do not use `eval` there.

**Editor:** `src/editor.jl` is a local HTTP server, and `editor/` is plain JavaScript with no build step (reload the window after a change). Its only automated tests are those of moving wires in `test/page`, which need Node and a browser and are not part of `Pkg.test`. All rules live in Julia: the page sends the whole model after every change and shows the ports and problems it gets back. In the page, every change to the model goes through `edit` or `commit` in `model.js`, which gives undo. Do not copy MathWorks' icons, artwork or documentation.

`precompile.jl` runs the example models and creates every registered block while the package precompiles, so an error in one of those can make precompilation fail.

## Conventions

- Variables are in camelCase (`stateCount`), types in CamelCase, and functions and their options in snake_case (`save_csv`, `on_value`).
- `x`, `z`, `u`, `y` and `t` always mean continuous states, sampled states, inputs, outputs and time.
- Internal variables that hold a physical quantity end in the unit: `altitude_m`, `speed_mps`, `angle_rad`, `frequency_radps`. Options, block settings, ports, result fields and model files use plain names, with the unit in their help text. `t`, `time` and lists of times are always in seconds.
- British spelling, as in `linearise` and `Quantiser`.

## Trademark rule: Simulink®

- Simulink is a registered trademark of The MathWorks, Inc. Always use ®, never ™.
- Spell it "Simulink" with a capital S and lowercase letters. Never hyphenate it or split it across lines.
- Write the symbol directly after the name with no space, as the Unicode character `®` (for example `Simulink®`). Use `Simulink<sup>®</sup>` only where inline HTML is allowed. Save files as UTF-8.
- Mark the first occurrence in the text and any prominent use, such as titles and headers. You don't need to mark every occurrence.
- Use the name as an adjective before a generic noun (for example "Simulink® models"). Don't use it as a noun or verb, and don't add a possessive or plural form.
- If a document mentions Simulink, end it with this notice: "MATLAB and Simulink are registered trademarks of The MathWorks, Inc."
- Don't write `(r)` or `:tm:` as a substitute. Most renderers leave `(r)` as typed, and `:tm:` produces ™, which is the wrong symbol.

MATLAB and Simulink are registered trademarks of The MathWorks, Inc.

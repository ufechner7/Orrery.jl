# Review findings

These 12 bugs were found in a review of `src/` at commit `9488072` on 2026-12-28. The review was done by an AI
assistant, Claude by Anthropic, which reported reproducing each bug by running code. Line numbers refer to that commit.

**All 12 are fixed** in `SimulationLink.jl` at commit `3acc99d`, which is merged here. The examples of findings 4 to 12
were run again on that version, and gave the right results. The suggestions below are those of the review, and the
actual fixes may differ.

The [last section](#architecture-and-maintainability) is about the architecture of the code.

| # | Issue | Where | Status |
|---|---|---|---|
| 1 | [`RateLimiter` misses a change of direction](#1-ratelimiter-misses-a-change-of-direction) | `blocks/history.jl` | Fixed |
| 2 | [A SIL test can pass with wrong C code](#2-a-sil-test-can-pass-with-wrong-c-code) | `sil.jl` | Fixed |
| 3 | [Large whole numbers overflow in expressions](#3-large-whole-numbers-overflow-in-expressions) | `expressions.jl` | Fixed |
| 4 | [A fixed-step run can skip its last sample](#4-a-fixed-step-run-can-skip-its-last-sample) | `sampling.jl` | Fixed |
| 5 | [A `Relay` can start in the wrong position](#5-a-relay-can-start-in-the-wrong-position) | `blocks/signals.jl` | Fixed |
| 6 | [`maxstep` discards the solver in the file](#6-maxstep-discards-the-solver-in-the-file) | `scripts.jl` | Fixed |
| 7 | [`step_info` fails for models with an integrator](#7-step_info-fails-for-models-with-an-integrator) | `postprocess.jl` | Fixed |
| 8 | [`Noise` cannot be trimmed or linearised](#8-noise-cannot-be-trimmed-or-linearised) | `blocks/signals.jl` | Fixed |
| 9 | [`pi` and fractions are refused as variables](#9-pi-and-fractions-are-refused-as-variables) | `modelfile.jl` | Fixed |
| 10 | [`resample_signals` can refuse its own times](#10-resample_signals-can-refuse-its-own-times) | `postprocess.jl` | Fixed |
| 11 | [Continued runs stop at 10 million samples](#11-continued-runs-stop-at-10-million-samples) | `sampling.jl` | Fixed |
| 12 | [Continue in the editor can lose a run](#12-continue-in-the-editor-can-lose-a-run) | `editor.jl` | Fixed |

## Wrong results without an error

### 1. `RateLimiter` misses a change of direction

**Where:** [src/blocks/history.jl](../src/blocks/history.jl#L90), line 90

**Cause:** Each element has one condition, "limited", which is the same for rising and falling. If the limiter goes
from rising to falling within a step, the condition does not change, so the solver does not stop there.

**Example:** `Sine(amplitude = 2.0, frequency = 3.0)` into `RateLimiter(-1, 2)`, run with `simulate(m; stop = 10)`,
is wrong by up to 0.31 compared with a reference in steps of 1e-5 s. A smaller `reltol` does not help.

**Fixed** by using two conditions for each element, one for each direction, as `Saturation` does. The error in the
example is now below 2e-5.

Two related problems were fixed later:

- If the input turned within a step while the limiter was not limiting, it could start limiting too late. See issue
  [#17](https://github.com/aryanptel/SimulationLink.jl/issues/17).
- `Backlash` also had one condition for both sides, and was inaccurate without a small `maxstep`. See issue
  [#18](https://github.com/aryanptel/SimulationLink.jl/issues/18).

### 2. A SIL test can pass with wrong C code

**Where:** [src/sil.jl](../src/sil.jl#L151), line 151

**Cause:** The allowed difference is the tolerance times the largest value. If a signal is infinite at any sample, the
allowed difference is infinite too, and everything is accepted. If both runs give the same `Inf`, or both give NaN,
the difference is NaN and the test fails.

**Example:** In `compare_samples`, `[Inf, 1, 2]` from the model against `[0, 500, 7]` from the C code passes.
`[Inf, 1, 2]` against itself fails.

**Fixed** by taking the allowed difference from finite values only. Equal values, including two NaNs, count as no
difference. If only one value is finite, or both are infinite or NaN in different ways, the difference is infinite
and the test fails. The editor shows such a difference as `inf`.

### 3. Large whole numbers overflow in expressions

**Where:** [src/expressions.jl](../src/expressions.jl#L121), line 121

**Cause:** Whole numbers in an expression stay `Int`, so results wrap around at 64 bits. In a `Formula` block they
become `Float64`, and the same text gives the correct answer.

**Example:** `{ expr = "10000000000 * 10000000000" }` gives 7766279631452241920 instead of 1e20. For the same reason,
`mod(5, 0)` throws a `DivideError`, where a `Formula` gives NaN.

**Fixed** by calculating in `Float64`. A single whole result up to 2^53 is converted back to a whole number, because
settings such as a size or a port need one. Element numbers may now also be calculated, such as `A[n / 2]`.

### 4. A fixed-step run can skip its last sample

**Where:** [src/sampling.jl](../src/sampling.jl#L58), line 58

**Cause:** `step_times` replaces the time of the last step by the end of the run if they differ only by rounding, but
`sample_ticks` does not. `record_jump!` compares the two with `==`, so the sample does not run. A continued run treats
it as already done, so it is never made up for.

**Example:** `Clock` into `ZeroOrderHold(0.1)`, with `simulate(c; stop = 0.1 + 0.2, step = 0.01)`, ends at 0.2. The
variable-step solver gives 0.3.

**Fixed**, see issue [#8](https://github.com/aryanptel/SimulationLink.jl/issues/8).

**Suggested fix:** In `sample_ticks` too, move a tick within rounding of the end of the run to the end.

### 5. A `Relay` can start in the wrong position

**Where:** [src/blocks/signals.jl](../src/blocks/signals.jl#L257), line 257

**Cause:** `keep_state` does not keep whether the relay is on. `start!` then switches it off whenever its input is
between the two switching points.

**Example:** `Sine(amplitude = 2.0)` into `Relay(1, -1)`, with `o = operating_point(q; time = 3.0)`. The point says
that the relay's output is 1, but `simulate(q; from = o, start = 3.0, stop = 3.1)` begins at 0. Continuing from a
`SimulationResult` is correct.

**Fixed**, see issue [#9](https://github.com/aryanptel/SimulationLink.jl/issues/9).

**Suggested fix:** Keep the state in `keep_state` and `restore_state!`, and do not let `start!` change a restored state.
`RelayStart` should use it too, so that `linearise` sees the right output.

### 6. `maxstep` discards the solver in the file

**Where:** [src/scripts.jl](../src/scripts.jl#L40), line 40

**Cause:** If `simulate(path; ...)` is given `step`, `method` or `maxstep`, all solver settings in the file are ignored.
The help text says that the file's solver is used unless another is given.

**Example:** For a file with `solver = "stiff"` and a time constant of 1e-5 s, `simulate(f)` records 511 points, but
`simulate(f; maxstep = 0.002)` records 28523, because it uses the ordinary solver.

**Fixed**, see issue [#10](https://github.com/aryanptel/SimulationLink.jl/issues/10).

**Suggested fix:** Keep the file's `method` and `step` if only `maxstep` is given.

### 7. `step_info` fails for models with an integrator

**Where:** [src/postprocess.jl](../src/postprocess.jl#L198), line 198

**Cause:** The check for an unstable model compares the poles exactly with 0 or 1. Rounding can put the pole of an
integrator at about -1e-16, which passes the check. The final value is then calculated with a singular matrix.

**Example:** A model with an integrator and a lag had the calculated poles -0.143 and -6.7e-16. `step_info` gave a final
value of 1.196e16 instead of NaN. With other values it threw a `SingularException`.

**Fixed**, see issue [#11](https://github.com/aryanptel/SimulationLink.jl/issues/11).

**Suggested fix:** Use `is_stable`, which already allows for rounding.

## Errors and lost results in valid use

### 8. `Noise` cannot be trimmed or linearised

**Where:** [src/blocks/signals.jl](../src/blocks/signals.jl#L117), line 117

**Cause:** Trimming and linearising change every sampled state by a small amount. `Noise` keeps the state of its random
numbers there, and `update!` cannot convert the changed value to a whole number.

**Example:** `linearise(m)`, `trim(m)` and `findop(m, operspec(m))` throw an `InexactError` if the model contains
`Noise(1.0, 0.1)`.

**Fixed**, see issue [#12](https://github.com/aryanptel/SimulationLink.jl/issues/12).

**Suggested fix:** Give `Noise` a `linear_form` without memory that outputs its mean, with matching `keep_state` and
`restore_state!`.

### 9. `pi` and fractions are refused as variables

**Where:** [src/modelfile.jl](../src/modelfile.jl#L439), line 439

**Cause:** `plain` has no method for real numbers other than `AbstractFloat` and `Integer`. The same values are accepted
if they come from the workspace.

**Example:** `load_model("a.toml"; k = pi)`, `load_model("a.toml"; k = 1//3)` and
`simulate("a.toml"; parameters = (k = pi,))` throw a `MethodError`.

**Fixed**, see issue [#13](https://github.com/aryanptel/SimulationLink.jl/issues/13).

**Suggested fix:** Add `plain(value::Real) = Float64(value)`.

### 10. `resample_signals` can refuse its own times

**Where:** [src/postprocess.jl](../src/postprocess.jl#L105), line 105

**Cause:** `resample_signals(result, step)` allows for rounding when it counts the times, so the last one can be just after
the end of the run. It is then refused with "the times must be in order, and within the run".

**Example:** A result that ends at `3 * 0.3`, which is 0.8999999999999999, resampled with a step of 0.3.

**Fixed**, see issue [#14](https://github.com/aryanptel/SimulationLink.jl/issues/14).

**Suggested fix:** Limit the times to `last(result.time)`.

### 11. Continued runs stop at 10 million samples

**Where:** [src/sampling.jl](../src/sampling.jl#L28), lines 28 and 53

**Cause:** The limit on samples, and that on fixed steps, counts from the start of the first run instead of from where this
run begins.

**Example:** A model with `ZeroOrderHold(0.001)`, continued from 20000 s to 20000.1 s, needs about 100 samples. It
throws "this run needs about 2.0e7 samples, and the limit is 10000000". At 1 kHz, no run can go on past 10000 s.

**Fixed**, see issue [#15](https://github.com/aryanptel/SimulationLink.jl/issues/15).

**Suggested fix:** Apply the limit to the time from `now` to `t1`, and make only the ticks and steps after `now`.

### 12. Continue in the editor can lose a run

**Where:** [src/editor.jl](../src/editor.jl#L631), line 631

**Cause:** A run can be continued if the model has the same blocks, even if a wire was moved. Joining the two results
also needs the same inputs, and this is only checked after the simulation.

**Example:** Run a model with `a.out` wired to `i.in`, move the wire to `b.out`, and continue. The new part is simulated,
then lost with the error "the results do not hold the same signals".

**Fixed**, see issue [#16](https://github.com/aryanptel/SimulationLink.jl/issues/16).

**Suggested fix:** Check this before the run, or join only the signals that both results have.

## Architecture and maintainability

The package is maintainable, and its design is sound. The main risk is subtle numerical code that no person has
reviewed yet. This assessment is based on reading the compiler, both step loops and the block interface in full, and
parts of the other files.

### What works well

- **Clear pipeline:** a model is flattened, sorted, compiled and then run. Simulation, trimming and linearising share the
  compiled model, and the C code generator reuses flattening and sorting.
- **Small block contract:** a block extends only the functions it needs. The step loops never name an ordinary type of
  block. The special cases are structural: subsystems, tags, ports and gates.
- **One source of rules:** Julia checks the model, and the editor's page only shows the result.
- **Readable code:** the longest function, apart from the registration of blocks, has about 84 lines. Comments and design
  notes explain the reasons.
- **Good tests:** many compare with exact solutions, and the C code is compared with the simulation.

### What makes maintenance harder

1. **Hidden rules in the block contract.** Authors of blocks must know when to add conditions, `linear_form` or
   `keep_state`, and forgetting one can go unnoticed. Issues 1, 5 and 8 are of this kind.
2. **Complex mutable state in the engine.** Gates, the evaluation modes (`:step`, `:decide` and `:follow`), `on` and
   `wasOn`, and repeated steps interact in `compile.jl` and `variable_steps.jl`. A small change there can break a
   distant case.
3. **Times are compared in several ways.** Some places use `==` and others `16eps(t)`. This caused issue 4.
4. **Knowledge of a block is spread out.** Its behaviour, registration, C code and symbol are in up to four files.
   `ccode.jl` (1096 lines) and `library.jl` (800 lines) grow with the number of blocks.
5. **Dependence on details of the solver.** The search for events changes `solver.opts.dtmin` and `force_dtmin`
   directly, so an update of OrdinaryDiffEq could break it.
6. **One flat module.** All files share one namespace, so only convention keeps the layers apart. This is acceptable at
   the present size.
7. **The editor's page has no automated tests**, although it has about 3200 lines of JavaScript.

### Recommendations, in order

1. Fix the 12 issues above, each with a regression test. (The fixes are done.)
2. Add a test that takes every registered block through simulation at two tolerances, trimming, linearising, and a stop
   and continue. This should catch most bugs caused by the hidden rules.
3. Put all comparisons of times in one helper function.
4. Have a person review `compile.jl`, `gates.jl` and `variable_steps.jl` first.
5. Split `ccode.jl` into the writer and the code for each block, and add a few browser tests for the editor.

Restructuring the engine is not recommended: it would risk more than it gains.

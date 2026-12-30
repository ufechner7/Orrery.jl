"""
    Embody

Block-diagram modelling and simulation of dynamic systems.

Models can be built in code or in the graphical editor (`open_editor()`), then simulated.
See `docs/design/001-engine.md` for the design.
"""
module Embody

using LinearAlgebra: I, eigvals, issuccess, lu, mul!, norm
import HTTP, ISAtmosphere, JSON, Random, TOML
import Geodesy, GLFW
using Base.CoreLogging: NullLogger, current_logger, with_logger
using Sockets: UDPSocket, bind, getaddrinfo, recvfrom, send
using StableRNGs: StableRNG
using RecipesBase: @recipe, @series
using OrdinaryDiffEqRosenbrock: Rodas5P
using OrdinaryDiffEqTsit5: Tsit5
using NonlinearSolveFirstOrder: Dogbox, FastShortcutBoundedPolyalg
using SciMLBase: NonlinearFunction, NonlinearLeastSquaresProblem, ODEFunction, ODEProblem,
                 ReturnCode, add_tstop!,
                 change_t_via_interpolation!, check_error, derivative_discontinuity!, init,
                 solve, step!

export AbstractBlock, Port, Continuous, Periodic, Triggered, check_block
export Model, add!, connect!, check_model, execution_order
export simulate, SimulationResult, save_csv, SimulationState, final_state, save_state,
       load_state
export name_signal!
export signal_at, resample_signals, signal_statistics, step_info, spectrum, compare_results,
       plot_signals
export trim, operating_point, OperatingPoint, linearise, linearize, LinearModel,
       frequency_response, step_response
export tune, TuningResult, SettlingTime, RiseTime, Overshoot, SignalLimit, DiskMargin
export operspec, addoutputspec!, findop, linio, setlinio!, getlinio, sim
export generate_c, sil_test, SILResult
export open_editor, load_model, save_model, register_block!, Setting
export Constant, Step, Sine, Clock, SignalGenerator, Noise
export Gain, Sum, Product, Abs, Sqrt, Trigonometry, MathFunction, MinMax, DotProduct,
       CrossProduct, Formula, JuliaFunction
export Gravity, Atmosphere, FlightGear, FlightGearControls, ArduPilot
export Keyboard, Joystick, UDPSend, UDPReceive
export Integrator, Derivative, TransferFunction, StateSpace, LowPassFilter, TimeDelay
export ZeroOrderHold, UnitDelay, DiscreteIntegrator, DiscreteTransferFunction,
       DiscreteStateSpace
export PID, Saturation, RateLimiter, DeadZone, Quantiser, Relay, Backlash, Switch, Compare,
       Logic, Lookup1D, Lookup2D
export Mux, Demux, Selector, BusCreator, BusSelector, Goto, From, Subsystem, ModelReference,
       Inport, Outport, Scope, ToWorkspace

include("interface.jl")
include("display.jl")
include("check.jl")
include("blocks/basic.jl")
include("blocks/math.jl")
include("blocks/routing.jl")
include("blocks/linear.jl")
include("blocks/sampled.jl")
include("blocks/pid.jl")
include("blocks/functions.jl")
include("blocks/logic.jl")
include("blocks/tables.jl")
include("blocks/history.jl")
include("blocks/buses.jl")
include("blocks/formula.jl")
include("blocks/signals.jl")
include("blocks/environment.jl")
include("blocks/links.jl")
include("blocks/subsystem.jl")
include("blocks/tags.jl")
include("points.jl")
include("model.jl")
include("gates.jl")
include("flatten.jl")
include("order.jl")
include("sampling.jl")
include("compile.jl")
include("live.jl")
include("results.jl")
include("state.jl")
include("simulate.jl")
include("fixed_steps.jl")
include("variable_steps.jl")
include("inputs.jl")
include("trim.jl")
include("findop.jl")
include("linearise.jl")
include("responses.jl")
include("postprocess.jl")
include("library.jl")
include("workspace.jl")
include("expressions.jl")
include("modelfile.jl")
include("drawing.jl")
include("ccode.jl")
include("sil.jl")
include("editor.jl")
include("plots.jl")
include("analysis.jl")
include("scripts.jl")
include("tune.jl")
include("precompile.jl")

end

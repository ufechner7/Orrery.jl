# What `tune` needs from other packages: the search, and the disk margin of a loop.
module TuningExt

using Embody: Embody, LinearModel
using NOMAD: NomadProblem, solve
using RobustAndOptimalControl: diskmargin, ss

# The loop of a "looptransfer" point includes the minus sign of negative feedback, and
# `diskmargin` expects it without.
function Embody.disk_margin(system::LinearModel)
    (; A, B, C, D, period) = system
    loop = -(period == 0 ? ss(A, B, C, D) : ss(A, B, C, D, period))
    # By default the margin is up to 0.1% too large, by an amount that differs from call to call.
    return Float64(diskmargin(loop; rtolinf = 1e-8).margin)
end

# Search the cube from 0 to 1 for the lowest score, beginning at `start`.
function Embody.search_cube(score, start::Vector{Float64}, trials::Integer, seed::Integer)
    failure = nothing
    # An error must not go through NOMAD, which is a C++ library. So keep it, let the rest of the
    # search pass without trying anything more, and throw it at the end.
    function evaluate(place)
        failure === nothing || return false, true, [Inf]
        try
            return true, true, [score(copy(place))]
        catch err
            failure = err
            return false, true, [Inf]
        end
    end
    count = length(start)
    problem = NomadProblem(count, 1, ["OBJ"], evaluate;
        lower_bound = zeros(count), upper_bound = ones(count))
    problem.options.display_degree = 0
    problem.options.max_bb_eval = trials
    problem.options.seed = mod(seed, 2^31)
    # First a few places all over the cube. Where no run near `start` can finish, the scores there
    # are all the same and don't show which way to go.
    problem.options.lh_search = (min(10 * count, trials ÷ 4), 0)
    solve(problem, start)
    failure === nothing || throw(failure)
    return nothing
end

end

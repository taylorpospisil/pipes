module PipesSolver

include("solver.jl")
include("wilson.jl")
include("incremental_solver.jl")

# Allow iteration over a States object (delegates to the wrapped matrix).
Base.iterate(s::States, args...) = iterate(s.states, args...)

export solve, solve_all, puzzle, wilson_sample,
       enumerate_all, count_backtracks, random_dfs_sample,
       solve_incremental, solve_incremental_all,
end

const UP    = (-1, 0)
const DOWN  = (1, 0)
const LEFT  = (0, -1)
const RIGHT = (0, 1)

const OPENINGS = Dict(
    # Straights
    '┃' => [UP, DOWN],
    '━' => [LEFT, RIGHT],
    # Corners
    '┏' => [DOWN, RIGHT],
    '┓' => [DOWN, LEFT],
    '┗' => [UP, RIGHT],
    '┛' => [UP, LEFT],
    # Ts
    '┣' => [UP, DOWN, RIGHT],
    '┫' => [UP, DOWN, LEFT],
    '┳' => [DOWN, LEFT, RIGHT],
    '┻' => [UP, LEFT, RIGHT],
    # Ends
    '╻' => [DOWN],
    '╹' => [UP],
    '╸' => [LEFT ],
    '╺' => [RIGHT],
    # Wall
    'X' => [],
)

include("IncrementalConnectivity.jl")
using .IncrementalConnectivity

# Canonical ordering of pipe types (index 1–15 maps to bit positions 0–14)
const PIPE_CHARS = ['┃','━','┏','┓','┗','┛','┣','┫','┳','┻','╻','╹','╸','╺','X']

# Number of openings for each pipe type in PIPE_CHARS order (precomputed to avoid allocation)
const PIPE_OPENINGS = Int8[length(OPENINGS[c]) for c in PIPE_CHARS]
const CHAR_TO_MASK = Dict{Char,UInt16}(cc => UInt16(1) << (ii-1) for (ii, cc) in enumerate(PIPE_CHARS))
char_mask(cc::Char) = CHAR_TO_MASK[cc]
only_char(mm::UInt16) = PIPE_CHARS[trailing_zeros(mm) + 1]  # assumes exactly 1 bit set

# Maps each pipe char to the UInt16 mask of its rotation group
const TYPE_MASK = let
    groups = [['┃','━'], ['┏','┓','┗','┛'], ['┣','┫','┳','┻'], ['╻','╹','╸','╺'], ['X']]
    mask = Dict{Char,UInt16}()
    for gg in groups, cc in gg
        mask[cc] = reduce(|, char_mask(x) for x in gg)
    end
    mask
end

# NEIGHBOR_MASK[ci, di] = mask of pipe types compatible with PIPE_CHARS[ci] in direction _DIRS[di]
const _DIRS = [UP, DOWN, LEFT, RIGHT]
const DIR_IDX = Dict(dir => ii for (ii,dir) in enumerate(_DIRS))
const NEIGHBOR_MASK = let
    m = zeros(UInt16, 15, 4)
    for (ci, c) in enumerate(PIPE_CHARS), (di, d) in enumerate(_DIRS)
        has_open = d in OPENINGS[c]
        opp = (-d[1], -d[2])
        for (ni, nc) in enumerate(PIPE_CHARS)
            if has_open == (opp in OPENINGS[nc])
                m[ci,di] |= UInt16(1) << (ni-1)
            end
        end
    end
    m
end

# OPP_DIR_IDX[di] = direction index opposite to di (UP↔DOWN, LEFT↔RIGHT)
const OPP_DIR_IDX = Int8[2, 1, 4, 3]

# OPENS_IN[di] = mask of all pipe types that have direction _DIRS[di] as an opening
const OPENS_IN = let
    m = zeros(UInt16, 4)
    for (ci, c) in enumerate(PIPE_CHARS), (di, d) in enumerate(_DIRS)
        if d in OPENINGS[c]
            m[di] |= UInt16(1) << (ci-1)
        end
    end
    m
end

# Build a Connectivity from the current states matrix.  The node_oe for each
# cell is initialised to the maximum open-ends across its remaining possibilities,
# so both incremental and non-incremental callers start from the same upper bound.
function _connectivity_from_states(states::Matrix{UInt16}; incremental::Bool=false)
    n     = length(states)
    total = count(idx -> !(count_ones(states[idx]) == 1 && only_char(states[idx]) == 'X'),
                  CartesianIndices(states))
    node_oe = [max_openings(states[k]) for k in 1:n]
    return Connectivity(n, total; node_oe=node_oe, incremental=incremental)
end

struct States
    states::Matrix{UInt16}
end

function puzzle(initial_board::Matrix)
    return States(map(c -> TYPE_MASK[c], initial_board))
end

function issolved(states)
    return all(s -> count_ones(s) == 1, states) && is_valid_state(states)
end

# Returns a UInt16 mask of pipe types compatible with `mask` in direction `dir`
function possible_neighboring_states(mask::UInt16, dir::Tuple{Int,Int})
    possible_neighboring_states(mask, DIR_IDX[dir])
end

# Hot-path variant: accepts direction index directly, avoiding the DIR_IDX dict lookup
function possible_neighboring_states(mask::UInt16, di::Int)
    result = UInt16(0)
    m = mask
    while m != 0
        idx = trailing_zeros(m) + 1
        result |= NEIGHBOR_MASK[idx, di]
        m &= m - UInt16(1)
    end
    return result
end

# Helper: returns a Vector{UInt16} where each element has exactly one bit set
function each_singleton(mask::UInt16)
    result = UInt16[]
    m = mask
    while m != 0
        tz = trailing_zeros(m)
        push!(result, UInt16(1) << tz)
        m &= m - UInt16(1)
    end
    return result
end

# Returns the maximum number of openings across all pipe types in mask (no allocation).
function max_openings(mask::UInt16)
    result = Int8(0)
    m = mask
    while m != 0
        idx = trailing_zeros(m) + 1
        oe = PIPE_OPENINGS[idx]
        oe > result && (result = oe)
        m &= m - UInt16(1)
    end
    return Int(result)
end

# Returns the CartesianIndex of the unsolved cell (count_ones > 1) with fewest possibilities,
# or nothing if all cells are solved.
# TODO: investigate maintaining a priority queue of unsolved cells to avoid a full scan here.
function _most_constrained(states::Matrix{UInt16})
    best_idx   = CartesianIndex(0, 0)
    best_count = typemax(Int)
    for idx in CartesianIndices(states)
        c = count_ones(states[idx])
        if 1 < c < best_count
            best_idx   = idx
            best_count = c
        end
    end
    best_count == typemax(Int) ? nothing : best_idx
end

# Helper: returns a Vector{Char} for each set bit in mask
function each_char(mask::UInt16)
    chars = Char[]
    m = mask
    while m != 0
        idx = trailing_zeros(m) + 1
        push!(chars, PIPE_CHARS[idx])
        m &= m - UInt16(1)
    end
    return chars
end

"""
    enumerate_all(n, wrapped)

Count all distinct pipe puzzle solutions on an n×n grid.
When `wrapped=false` the grid is bordered with X walls (non-toroidal);
when `wrapped=true` no walls are added (toroidal).
"""
function enumerate_all(n::Int, wrapped::Bool)
    all_pipes_mask = reduce(|, char_mask(c) for c in PIPE_CHARS if c != 'X')
    x_mask = char_mask('X')
    if wrapped
        board = fill(all_pipes_mask, n, n)
    else
        board = fill(x_mask, n+2, n+2)
        for i in 2:n+1, j in 2:n+1
            board[i,j] = all_pipes_mask
        end
    end
    return sum(1 for _ in solve_all(States(board)))
end

"""
    count_backtracks(puz)

Solve `puz`, counting dead-end branches pruned until the first solution is found
(or the entire search space is exhausted if no solution exists).
Returns the number of backtracks as an `Int`.
"""
function count_backtracks(puz)
    backtracks = Ref(0)
    for _ in solve_all(puz; on_backtrack = () -> (backtracks[] += 1))
        break
    end
    return backtracks[]
end

"""
    solve_all(puzzle; on_backtrack=nothing, shuffle_branches=false)

Generator that yields all possible solutions for the pipe puzzle.
Returns a `Channel{States}` that can be iterated over.
`on_backtrack`, if provided, is called with no arguments each time a dead-end branch is pruned.
When `shuffle_branches=true`, branch choices are pushed in a random order so the first solution
returned comes from a randomly-ordered DFS (used by `random_dfs_sample`).
"""
function solve_all(puzzle; on_backtrack=nothing, shuffle_branches=false)
    Channel{States}() do channel
        stack = [(copy(puzzle.states), collect(filter(idx -> count_ones(puzzle.states[idx]) == 1, CartesianIndices(puzzle.states))))]

        while !isempty(stack)
            (states, queue) = pop!(stack)

            if !propagate_constraints!(states, queue) || !is_valid_state(states)
                on_backtrack !== nothing && on_backtrack()
                continue
            end

            if issolved(states)
                put!(channel, States(states))
            else # Branch on most constrained state
                best_idx = _most_constrained(states)
                best_idx === nothing && continue

                options = each_singleton(states[best_idx])
                if shuffle_branches
                    for i in length(options):-1:1
                        j = rand(1:i)
                        options[i], options[j] = options[j], options[i]
                    end
                end
                for choice_mask in options
                    new_states = copy(states)
                    new_states[best_idx] = choice_mask
                    push!(stack, (new_states, [best_idx]))
                end
            end
        end
    end
end

"""
    solve(puzzle)

Attempt to solve the pipe puzzle using a combination of constraint propagation
and iterative backtracking. Enforces connectivity constraints to ensure a single
non-cyclic component.

Returns the first solved state matrix found, or `nothing` if no solution exists.
"""
function solve(puzzle)
    for solution in solve_all(puzzle)
        return solution
    end
    return nothing
end

"""
    random_dfs_sample(initial_state)

Draw a single solution from the DFS tree with random child ordering.  At each
branch point the options are pushed onto the stack in a random permutation, so
the *first* solution returned comes from a randomly-ordered DFS exploration.

This is biased: solutions reachable via many siblings are undersampled because
the randomly-ordered DFS is more likely to reach them only after finding another
solution first.
"""
function random_dfs_sample(initial_state::States)
    for sol in solve_all(initial_state; shuffle_branches=true)
        return sol
    end
    return nothing
end

"""
    propagate_constraints!(states, queue)

Iteratively applies constraints to the board. If a cell is determined
(has only 1 possibility or the remaining possibilites ensure one
connection is fixed), it restricts the possibilities of its neighbors.

Returns `true` if successful, `false` if a contradiction is found.
"""
function propagate_constraints!(states, queue)
    n, m = size(states)
    while !isempty(queue)
        idx = pop!(queue)

        # Due to backtracking we can run into contradictions so we
        # detect them here
        states[idx] == 0 && return false

        current_possible = states[idx]

        for dir in _DIRS
            ni = mod1(idx[1] + dir[1], n)
            nj = mod1(idx[2] + dir[2], m)
            neighbor_idx = CartesianIndex(ni, nj)
            existing = states[neighbor_idx]
            allowed = possible_neighboring_states(current_possible, dir)
            new_set = existing & allowed

            # Again contradiction detection
            new_set == 0 && return false

            if new_set != existing
                states[neighbor_idx] = new_set
                push!(queue, neighbor_idx)
            end
        end
    end
    return true
end

# Returns (neighbor_idx, direction) pairs for all valid neighbors of idx in an n×m grid.
# wrapped=true: toroidal addressing (mod1). wrapped=false: bounds-checked.
# The solver always uses wrapped=true because non-wrapped puzzles are
# represented with X-wall border cells, so every cell has 4 valid neighbors.
function neighbors(idx::CartesianIndex{2}, n::Int, m::Int; wrapped::Bool=true)
    nbrs = Tuple{CartesianIndex{2}, Tuple{Int,Int}}[]
    for d in (UP, DOWN, LEFT, RIGHT)
        ni, nj = idx[1] + d[1], idx[2] + d[2]
        if wrapped
            push!(nbrs, (CartesianIndex(mod1(ni, n), mod1(nj, m)), d))
        elseif 1 <= ni <= n && 1 <= nj <= m
            push!(nbrs, (CartesianIndex(ni, nj), d))
        end
    end
    return nbrs
end

neighbors(idx, states::Matrix) = neighbors(idx, size(states, 1), size(states, 2))

function is_valid_state(states)
    any(s -> s == 0, states) && return false

    c   = _connectivity_from_states(states; incremental=false)
    lin = LinearIndices(states)
    n, m = size(states)

    for idx in CartesianIndices(states)
        count_ones(states[idx]) == 1 || continue
        s = only_char(states[idx])
        s == 'X' && continue
        i = lin[idx]

        for dir in _DIRS
            ni = mod1(idx[1] + dir[1], n)
            nj = mod1(idx[2] + dir[2], m)
            nbr = CartesianIndex(ni, nj)
            j = lin[nbr]
            i > j && continue  # each undirected edge once

            count_ones(states[nbr]) == 1 || continue
            sn = only_char(states[nbr])
            sn == 'X' && continue

            has_open     = dir               in OPENINGS[s]
            nbr_has_open = (-dir[1],-dir[2]) in OPENINGS[sn]
            has_open != nbr_has_open && return false
            !has_open && continue

            !valid_connection(c, i, j) && return false
            combine!(c, i, j)
        end
    end

    return true
end

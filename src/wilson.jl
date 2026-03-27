# Direction → pipe character lookup.
# Key: Set of (Δrow, Δcol) tuples indicating which neighbors are connected.
const DIR_TO_PIPE = Dict(
    Set([UP, DOWN])             => '┃',
    Set([LEFT, RIGHT])          => '━',
    Set([DOWN, RIGHT])          => '┏',
    Set([DOWN, LEFT])           => '┓',
    Set([UP, RIGHT])            => '┗',
    Set([UP, LEFT])             => '┛',
    Set([UP, DOWN, RIGHT])      => '┣',
    Set([UP, DOWN, LEFT])       => '┫',
    Set([DOWN, LEFT, RIGHT])    => '┳',
    Set([UP, LEFT, RIGHT])      => '┻',
    Set([DOWN])                 => '╻',
    Set([UP])                   => '╹',
    Set([LEFT])                 => '╸',
    Set([RIGHT])                => '╺',
)

"""
    wilson_sample(n, m=n; wrapped=false)

Generate a random Pipes puzzle solution on an `n×m` grid using a
degree-constrained loop-erased random walk (Wilson's algorithm variant).

During the walk, steps that would land on a tree node already at degree 3 are
avoided, so the walk itself never creates a degree-4 cross piece.  If the walk
gets stuck with no valid moves (all reachable tree nodes are saturated), it is
abandoned and restarted from a new cell — the committed tree is preserved.

The resulting distribution is not strictly uniform over spanning trees with
max degree ≤ 3, but is diverse and efficient for large grids.

Set `wrapped=true` for a toroidal grid (edges wrap around); otherwise the grid
is bordered with wall (`X`) tiles.
"""
function wilson_sample(n::Int, m::Int=n; wrapped::Bool=false, max_iters=1000)
    for _ in 1:max_iters
        result = _wilson_attempt(n, m, wrapped)
        result !== nothing && return result
    end
    return nothing
end

function _wilson_attempt(n::Int, m::Int, wrapped::Bool)
    # connections[i,j] = set of directions (Δrow,Δcol) that cell (i,j) is connected to
    connections = [Set{Tuple{Int,Int}}() for _ in CartesianIndices((n, m))]
    in_tree     = falses(n, m)

    # Seed the tree with one random cell
    in_tree[rand(CartesianIndices((n, m)))] = true

    all_cells = vec(collect(CartesianIndices((n, m))))
    max_steps = n * m * 4  # generous upper bound for one loop-erased walk

    while !all(in_tree)
        # Pick a random unvisited starting point
        current = rand(filter(idx -> !in_tree[idx], all_cells))

        # Loop-erased random walk until we reach the tree
        path      = [current]           # cells visited (loop-erased)
        path_dirs = Tuple{Int,Int}[]    # direction from path[k] → path[k+1]
        path_pos  = Dict(current => 1)  # cell → 1-based index in path

        stuck = false
        steps = 0
        while !in_tree[current]
            steps += 1
            steps > max_steps && (stuck = true; break)
            nbrs = neighbors(current, n, m; wrapped=wrapped)
            isempty(nbrs) && return nothing  # isolated cell (shouldn't happen for n,m ≥ 2)

            # Avoid stepping onto a tree node already at degree 3: landing there
            # would add a 4th connection, requiring a cross piece with no tile.
            valid = filter(((nc, _),) -> !(in_tree[nc] && length(connections[nc]) >= 3), nbrs)

            if isempty(valid)
                # Every reachable tree node is saturated.  Abandon this walk and
                # restart from a different cell (committed tree is preserved).
                stuck = true
                break
            end

            next_cell, d = rand(valid)

            if haskey(path_pos, next_cell)
                # Erase the loop: keep path[1..loop_start], drop the rest
                loop_start = path_pos[next_cell]
                for cell in path[loop_start+1:end]
                    delete!(path_pos, cell)
                end
                resize!(path, loop_start)
                resize!(path_dirs, loop_start - 1)
                current = next_cell
            else
                push!(path, next_cell)
                push!(path_dirs, d)
                path_pos[next_cell] = length(path)
                current = next_cell
            end
        end

        stuck && continue  # restart

        # Commit the loop-erased path to the tree
        for k in 1:length(path)-1
            cell, next_cell, d = path[k], path[k+1], path_dirs[k]
            in_tree[cell] = true
            push!(connections[cell], d)
            push!(connections[next_cell], (-d[1], -d[2]))
        end
    end

    # Convert edge sets to pipe characters
    board = Matrix{Char}(undef, n, m)
    for idx in CartesianIndices((n, m))
        board[idx] = DIR_TO_PIPE[connections[idx]]
    end

    return States(map(char_mask, board))
end

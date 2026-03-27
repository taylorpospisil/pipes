function _commit!(states::Matrix{UInt16}, c::Connectivity, li::Int,
                  nbrs::Matrix{Int}, il::ILog)
    smask = states[li]
    smask == CHAR_TO_MASK['X'] && return true   # wall cell
    for di in 1:4
        nbr_li  = nbrs[li, di]
        sn_mask = states[nbr_li]
        count_ones(sn_mask) == 1 || continue
        sn_mask == CHAR_TO_MASK['X'] && continue   # neighbor is wall

        connects   = (smask   & OPENS_IN[di])              != 0
        connects_b = (sn_mask & OPENS_IN[OPP_DIR_IDX[di]]) != 0
        connects == connects_b || return false   # mismatch → contradiction
        connects   || continue                   # no edge between them

        find_set(c, li) == find_set(c, nbr_li) && continue   # edge already committed
        valid_connection(c, li, nbr_li)         || return false
        combine!(c, li, nbr_li, il)
    end
    return true
end

function _propagate!(states::Matrix{UInt16}, c::Connectivity,
                     queue::Vector{Int},
                     nbrs::Matrix{Int}, il::ILog, cl::CLog,
                     n_unsolved::Ref{Int})
    while !isempty(queue)
        li = pop!(queue)
        states[li] == 0 && return false
        cur = states[li]

        for di in 1:4
            nbr_li   = nbrs[li, di]
            existing = states[nbr_li]
            new_set  = existing & possible_neighboring_states(cur, di)
            new_set == 0 && return false

            if new_set != existing
                was_multi = count_ones(existing) > 1
                push!(cl, nbr_li => existing)
                states[nbr_li] = new_set

                if count_ones(new_set) == 1
                    was_multi && (n_unsolved[] -= 1)
                    update_node_oe!(c, nbr_li, max_openings(new_set), il) || return false
                    _commit!(states, c, nbr_li, nbrs, il) || return false
                else
                    update_node_oe!(c, nbr_li, max_openings(new_set), il) || return false
                end

                push!(queue, nbr_li)
            end
        end
    end
    return true
end

function _inc_solved(c::Connectivity, n_unsolved::Int, first_non_wall::Int)
    n_unsolved == 0    || return false
    c.num_comps == 1   || return false
    first_non_wall == 0 && return true   # no non-wall cells (degenerate)
    return c.open_ends[find_set(c, first_non_wall)] == 0
end

struct PendingChoice
    cp   :: Checkpoint
    idx  :: Int        # linear index into states
    mask :: UInt16
end

"""
    solve_incremental_all(puz)

Like `solve_all` but avoids deep-copying state at every branch point by using
a union-by-rank DSU with an undo log.  Returns a `Channel{States}`.

The search loop mirrors `solve_all` directly:
- `solve_all`             pushes `(states_copy, [seed_idx])` for each branch choice.
- `solve_incremental_all` pushes `PendingChoice(cp, li, mask)`: roll back to
  the checkpoint, apply the mask, then propagate from `li`.
"""
function solve_incremental_all(puz::States)
    Channel{States}() do ch
        states  = copy(puz.states)
        lin     = LinearIndices(states)
        nrows, ncols = size(states)
        n       = length(states)
        c       = _connectivity_from_states(states; incremental=true)
        il      = ILog();  sizehint!(il, n * 8)
        cl      = CLog();  sizehint!(cl, n * 4)

        # Precompute neighbor table: nbrs[li, di] = linear index of wrapped neighbor
        nbrs = Matrix{Int}(undef, n, 4)
        for ci in CartesianIndices(states)
            li = lin[ci]
            for di in 1:4
                d = _DIRS[di]
                nbrs[li, di] = lin[CartesianIndex(mod1(ci[1]+d[1], nrows),
                                                  mod1(ci[2]+d[2], ncols))]
            end
        end

        x_mask = CHAR_TO_MASK['X']
        fw_ci  = findfirst(s -> s != x_mask, states)
        first_non_wall = fw_ci === nothing ? 0 : lin[fw_ci]

        # n_unsolved tracks cells with count_ones > 1; decremented by _propagate!
        n_unsolved = Ref(count(s -> count_ones(s) > 1, states))

        # Commit all initially-determined cells
        for li in 1:n
            count_ones(states[li]) == 1 || continue
            _commit!(states, c, li, nbrs, il) || return
        end

        # Initial constraint propagation from all determined cells
        init_q = Int[li for li in 1:n if count_ones(states[li]) == 1]
        _propagate!(states, c, init_q, nbrs, il, cl, n_unsolved) || return

        if _inc_solved(c, n_unsolved[], first_non_wall)
            put!(ch, States(copy(states)))
            return
        end

        best_ci = _most_constrained(states)
        best_ci === nothing && return
        best = lin[best_ci]
        cp0  = checkpoint(il, cl, n_unsolved[])

        stack = PendingChoice[];  sizehint!(stack, n)
        opts  = states[best]
        while opts != 0
            tz = trailing_zeros(opts)
            push!(stack, PendingChoice(cp0, best, UInt16(1) << tz))
            opts &= opts - UInt16(1)
        end

        queue = Int[];  sizehint!(queue, n)   # reused propagation queue

        while !isempty(stack)
            pending = pop!(stack)
            rollback!(c, states, il, cl, pending.cp)
            n_unsolved[] = pending.cp.n_unsolved

            push!(cl, pending.idx => states[pending.idx])
            count_ones(states[pending.idx]) > 1 && (n_unsolved[] -= 1)
            states[pending.idx] = pending.mask
            new_oe = max_openings(pending.mask)

            ok  = update_node_oe!(c, pending.idx, new_oe, il)
            ok  = ok && _commit!(states, c, pending.idx, nbrs, il)
            empty!(queue); push!(queue, pending.idx)
            ok  = ok && _propagate!(states, c, queue, nbrs, il, cl, n_unsolved)
            !ok && continue

            if _inc_solved(c, n_unsolved[], first_non_wall)
                put!(ch, States(copy(states)))
                continue
            end

            best_ci = _most_constrained(states)
            best_ci === nothing && continue
            best   = lin[best_ci]
            cp_now = checkpoint(il, cl, n_unsolved[])

            opts = states[best]
            while opts != 0
                tz = trailing_zeros(opts)
                push!(stack, PendingChoice(cp_now, best, UInt16(1) << tz))
                opts &= opts - UInt16(1)
            end
        end
    end
end

"""
    solve_incremental(puz)

Returns the first solution via the incremental DSU solver, or `nothing`.
"""
function solve_incremental(puz::States)
    for sol in solve_incremental_all(puz)
        return sol
    end
    return nothing
end

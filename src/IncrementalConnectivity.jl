module IncrementalConnectivity

export Connectivity, combine!, find_set, valid_connection, update_node_oe!
export ILog, CLog, Checkpoint, checkpoint, rollback!

# ── Undo log types ─────────────────────────────────────────────────────────────
# ilog: (field_tag, index, old_int_value)
#   tags: 1=parents, 2=ranks, 3=open_ends, 4=node_oe, 5=size, 6=num_comps
# clog: linear_index => old cell mask

const ILog = Vector{NTuple{3,Int}}
const CLog = Vector{Pair{Int,UInt16}}

struct Checkpoint; imark::Int; cmark::Int; n_unsolved::Int; end

checkpoint(il::ILog, cl::CLog, n_unsolved::Int) = Checkpoint(length(il), length(cl), n_unsolved)


mutable struct Connectivity
    parents    :: Vector{Int}
    ranks      :: Vector{Int}
    open_ends  :: Vector{Int}  # aggregate open-ends at component root
    node_oe    :: Vector{Int}  # per-node open-ends upper bound (incremental only)
    size       :: Vector{Int}  # component size (valid only at root)
    num_comps  :: Int
    total_nodes:: Int
    incremental:: Bool         # false → path compression; true → no compression + loggable
end

# Basic constructor: initializes all nodes as singletons with zero
# open_ends. Supply node_oe explicitly when you need per-node tracking
# (incremental mode).
function Connectivity(n::Int, total::Int;
                      node_oe::Vector{Int}=zeros(Int, n),
                      incremental::Bool=false)
    Connectivity(collect(1:n), zeros(Int, n),
                 copy(node_oe), copy(node_oe),
                 ones(Int, n), total, total, incremental)
end

function find_set(c::Connectivity, i::Int)
    if c.incremental # turn off path compression
        while c.parents[i] != i
            i = c.parents[i]
        end
        return i
    else
        if c.parents[i] != i
            c.parents[i] = find_set(c, c.parents[i])
        end
        return c.parents[i]
    end
end

function valid_connection(c::Connectivity, i::Int, j::Int)
    ri = find_set(c, i)
    rj = find_set(c, j)
    ri == rj && return false
    new_oe = c.open_ends[ri] + c.open_ends[rj] - 2
    new_oe < 0  && return false
    new_oe == 0 && return c.size[ri] + c.size[rj] == c.total_nodes
    return true
end

# Non-incremental: mutates without logging.
function combine!(c::Connectivity, i::Int, j::Int)
    ri = find_set(c, i)
    rj = find_set(c, j)
    if c.ranks[ri] < c.ranks[rj]; ri, rj = rj, ri; end
    c.parents[rj]   = ri
    c.open_ends[ri] += c.open_ends[rj] - 2
    c.size[ri]      += c.size[rj]
    if c.ranks[ri] == c.ranks[rj]; c.ranks[ri] += 1; end
    c.num_comps -= 1
end

# Incremental: logs every mutation so rollback! can reverse them.
function combine!(c::Connectivity, i::Int, j::Int, il::ILog)
    ri, rj = find_set(c, i), find_set(c, j)
    if c.ranks[ri] < c.ranks[rj]; ri, rj = rj, ri; end
    push!(il, (1, rj, c.parents[rj]));    c.parents[rj]   = ri
    push!(il, (3, ri, c.open_ends[ri]));  c.open_ends[ri] += c.open_ends[rj] - 2
    push!(il, (5, ri, c.size[ri]));       c.size[ri]      += c.size[rj]
    if c.ranks[ri] == c.ranks[rj]
        push!(il, (2, ri, c.ranks[ri]));  c.ranks[ri] += 1
    end
    push!(il, (6, 0, c.num_comps));       c.num_comps -= 1
end

# Tightens the per-node open-ends upper bound and propagates the delta
# to the component root's aggregate. Returns false if the root
# aggregate goes negative (contradiction). Incremental only — logs
# both writes for rollback.
function update_node_oe!(c::Connectivity, i::Int, new_oe::Int, il::ILog)
    old_oe = c.node_oe[i]
    new_oe == old_oe && return true
    r = find_set(c, i)
    push!(il, (4, i, old_oe));           c.node_oe[i]   = new_oe
    push!(il, (3, r, c.open_ends[r]));   c.open_ends[r] += new_oe - old_oe
    oe = c.open_ends[r]
    oe < 0  && return false
    oe == 0 && return c.size[r] == c.total_nodes   # sealed component must span all nodes
    return true
end

# Restores both the DSU fields (via il) and the cell possibility masks
# (via cl) to their state at checkpoint cp. Logs are trimmed to cp
# after restoration.
function rollback!(c::Connectivity, states::Matrix, il::ILog, cl::CLog, cp::Checkpoint)
    for k in length(cl):-1:cp.cmark+1
        li, s = cl[k]; states[li] = s
    end
    resize!(cl, cp.cmark)
    for k in length(il):-1:cp.imark+1
        tag, i, v = il[k]
        if     tag == 1; c.parents[i]   = v
        elseif tag == 2; c.ranks[i]     = v
        elseif tag == 3; c.open_ends[i] = v
        elseif tag == 4; c.node_oe[i]   = v
        elseif tag == 5; c.size[i]      = v
        else             c.num_comps    = v
        end
    end
    resize!(il, cp.imark)
end

end # module

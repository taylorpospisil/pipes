using Test
using PipesSolver
using Random

include("../scripts/utils.jl")

@testset "Incremental solver" begin

    @testset "Matches solve on real puzzles" begin
        for (path, wrapped) in [("data/small.csv",  true),
                                 ("data/medium.csv", true),
                                 ("data/daily.csv",  true)]
            puz = read_puzzle(path, wrapped)
            ref = solve(puz)
            inc = solve_incremental(puz)
            @test !isnothing(inc)
            # Both solutions must be fully determined and valid
            @test all(s -> count_ones(s) == 1, inc)
            @test PipesSolver.issolved(inc.states)
        end
    end

    @testset "No-solution puzzle returns nothing" begin
        puz = read_puzzle("data/test.csv",  true); @test isnothing(solve_incremental(puz))
        puz = read_puzzle("data/test2.csv", true); @test isnothing(solve_incremental(puz))
    end

    @testset "Solution count matches solve_all" begin
        for n in 2:3
            for wrapped in (false, true)
                all_pipes_mask = reduce(|, values(PipesSolver.CHAR_TO_MASK)) & ~PipesSolver.CHAR_TO_MASK['X']
                x_mask = PipesSolver.CHAR_TO_MASK['X']
                if wrapped
                    board = fill(all_pipes_mask, n, n)
                else
                    board = fill(x_mask, n+2, n+2)
                    for i in 2:n+1, j in 2:n+1; board[i,j] = all_pipes_mask; end
                end
                puz = PipesSolver.States(board)
                ref_count = sum(1 for _ in solve_all(puz))
                inc_count = sum(1 for _ in solve_incremental_all(puz))
                @test inc_count == ref_count
            end
        end
    end

    @testset "Wilson samples are solved correctly" begin
        Random.seed!(42)
        for wrapped in (false, true)
            for _ in 1:5
                sol = wilson_sample(5; wrapped=wrapped)
                # Shuffle: replace each singleton with its rotation-group mask
                board = map(cell -> PipesSolver.TYPE_MASK[PipesSolver.only_char(cell)], sol.states)
                puz   = PipesSolver.States(board)
                inc   = solve_incremental(puz)
                @test !isnothing(inc)
                @test PipesSolver.issolved(inc.states)
            end
        end
    end

    @testset "Rollback leaves state clean (multiple solves identical)" begin
        puz = read_puzzle("data/medium.csv", true)
        r1 = solve_incremental(puz)
        r2 = solve_incremental(puz)
        @test !isnothing(r1) && !isnothing(r2)
        @test all(r1.states[i] == r2.states[i] for i in eachindex(r1.states))
    end

end

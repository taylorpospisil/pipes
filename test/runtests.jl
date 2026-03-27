using PipesSolver
using Test
using DelimitedFiles
using Random

# Include utils to get read_puzzle
include("../scripts/utils.jl")

@testset "PipesSolver.jl" begin
    include("test_incremental_connectivity.jl")
    include("test_incremental_solver.jl")

    function count_independent_states(states)
        return prod(BigInt, count_ones(s) for s in states)
    end

    @testset "Solvability" begin
        @testset "Small Puzzle (Wrapped)" begin
            puz = read_puzzle("data/small.csv", true)
            solved = solve(puz)
            @test count_independent_states(solved) == 1
        end

        @testset "Medium Puzzle (Wrapped)" begin
            puz = read_puzzle("data/medium.csv", true)
            solved = solve(puz)
            @test count_independent_states(solved) == 1
        end

        @testset "Daily Puzzle (Wrapped)" begin
            puz = read_puzzle("data/daily.csv", true)
            solved = solve(puz)
            @test count_independent_states(solved) == 1
        end
    end

    @testset "No solution" begin
        puz = read_puzzle("data/test.csv", true)
        solved = solve(puz)
        @test isnothing(solved)
    end

    @testset "No solution" begin
        puz = read_puzzle("data/test2.csv", true)
        solved = solve(puz)
        @test isnothing(solved)
    end

    @testset "count_backtracks" begin
        @testset "Returns an Int" begin
            puz = read_puzzle("data/small.csv", true)
            n = count_backtracks(puz)
            @test n isa Int
            @test n >= 0
        end

        @testset "No-solution puzzle still returns a count" begin
            puz = read_puzzle("data/test.csv", true)
            n = count_backtracks(puz)
            @test n isa Int
            @test n > 0
        end
    end

    @testset "Wilson's algorithm" begin
        @testset "Non-wrapped sample is solved" begin
            Random.seed!(42)
            s = wilson_sample(4; wrapped=false)
            @test all(cell -> count_ones(cell) == 1, s)
        end

        @testset "Wrapped sample is solved" begin
            Random.seed!(42)
            s = wilson_sample(4; wrapped=true)
            @test all(cell -> count_ones(cell) == 1, s)
        end

        @testset "No cross pieces" begin
            Random.seed!(0)
            for _ in 1:20
                s = wilson_sample(5; wrapped=false)
                for cell in s
                    pipe = PipesSolver.only_char(cell)
                    pipe == 'X' && continue
                    @test length(PipesSolver.OPENINGS[pipe]) < 4
                end
            end
        end

        @testset "Result is a valid solution" begin
            Random.seed!(7)
            for _ in 1:5
                s = wilson_sample(4; wrapped=true)
                @test PipesSolver.issolved(s.states)
            end
        end
    end

end

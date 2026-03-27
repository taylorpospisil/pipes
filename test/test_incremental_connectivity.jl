using Test
using PipesSolver.IncrementalConnectivity

@testset "IncrementalConnectivity Tests" begin

    @testset "Incremental mode: combine! with undo log and rollback!" begin
        c  = Connectivity(4, 4; incremental=true)
        il = ILog()
        cl = CLog()
        for i in 1:4; c.open_ends[i] = 2; end

        cp = checkpoint(il, cl, 0)

        # Connect 1-2 and 2-3 in incremental mode
        @test valid_connection(c, 1, 2)
        combine!(c, 1, 2, il)
        @test find_set(c, 1) == find_set(c, 2)
        @test c.num_comps == 3
        combine!(c, 2, 3, il)
        @test c.size[find_set(c, 1)] == 3
        @test c.num_comps == 2

        # Roll back to before any connections
        rollback!(c, Matrix{UInt16}(undef, 0, 0), il, cl, cp)
        @test find_set(c, 1) != find_set(c, 2)
        @test c.size[1] == 1
        @test c.num_comps == 4
    end

    @testset "Incremental mode: no path compression" begin
        c = Connectivity(4, 4; incremental=true)
        # Build chain 4→3→2→1 manually
        c.parents[2] = 1
        c.parents[3] = 2
        c.parents[4] = 3
        # find_set must walk the chain without collapsing it
        @test find_set(c, 4) == 1
        @test c.parents[4] == 3   # NOT compressed to 1
        @test c.parents[3] == 2   # NOT compressed to 1
    end

    @testset "Non-incremental mode: path compression" begin
        c = Connectivity(4, 4; incremental=false)
        c.parents[2] = 1
        c.parents[3] = 2
        c.parents[4] = 3
        @test find_set(c, 4) == 1
        @test c.parents[4] == 1   # compressed
        @test c.parents[3] == 1   # compressed
    end

    @testset "num_comps tracks merges in incremental mode" begin
        c  = Connectivity(4, 4; incremental=true)
        il = ILog()
        cl = CLog()
        for i in 1:4; c.open_ends[i] = 2; end
        @test c.num_comps == 4  # initialised to total (== n here)
        combine!(c, 1, 2, il); @test c.num_comps == 3
        combine!(c, 3, 4, il); @test c.num_comps == 2
        combine!(c, 2, 3, il); @test c.num_comps == 1
    end



    @testset "Constructor and Initialization" begin
        n = 5
        c = Connectivity(n, n)
        @test length(c.parents) == n
        @test length(c.open_ends) == n
        @test c.total_nodes == n
        @test all(c.parents[i] == i for i in 1:n)
        @test all(c.size[i] == 1 for i in 1:n)
    end

    @testset "Find Set" begin
        c = Connectivity(5, 5)
        @test find_set(c, 1) == 1
        
        # Manually link for testing
        c.parents[2] = 1
        @test find_set(c, 2) == 1
    end

    @testset "Valid Connection & Combine" begin
        # 4 nodes. 
        # 1-2
        # 3-4
        
        c = Connectivity(4, 4)
        # Initialize open ends (simulate pipes with 2 ends each)
        for i in 1:4; c.open_ends[i] = 2; end
        
        # Connect 1 and 2
        @test valid_connection(c, 1, 2)
        combine!(c, 1, 2)
        @test find_set(c, 1) == find_set(c, 2)
        @test c.size[find_set(c, 1)] == 2
        # Open ends: 2 + 2 - 2 = 2
        @test c.open_ends[find_set(c, 1)] == 2

        # Connect 3 and 4
        @test valid_connection(c, 3, 4)
        combine!(c, 3, 4)
        
        # Connect (1-2) with (3-4)
        @test valid_connection(c, 2, 3)
        combine!(c, 2, 3)
        @test c.size[find_set(c, 1)] == 4
        # Open ends: 2 (from 1-2) + 2 (from 3-4) - 2 = 2
        @test c.open_ends[find_set(c, 1)] == 2
        
        # Now we have 1-2-3-4 line. Open ends at 1 and 4.
        # Closing the loop (1-4) should not be VALID because it uses all nodes (size 4 == total 4)
        # and open ends will go to 0.
        @test !valid_connection(c, 1, 4)
    end

    @testset "Invalid Premature Loop" begin
        # 3 nodes in a triangle. Total active nodes 4.
        # 1-2-3-1 loop. Node 4 isolated.
        
        c = Connectivity(4, 4)
        for i in 1:4; c.open_ends[i] = 2; end
        
        combine!(c, 1, 2)
        combine!(c, 2, 3)
        
        # Try to connect 3 to 1.
        # Size will be 3. Total active nodes 4.
        # Should be INVALID.
        
        @test !valid_connection(c, 1, 3)
    end

    @testset "Cycle Detection" begin
        # 4 nodes. 1-2. 3-4.
        # Try to connect 1-2 again (cycle).
        c = Connectivity(4, 4)
        for i in 1:4; c.open_ends[i] = 2; end
        combine!(c, 1, 2)
        
        # Connecting 1 and 2 again.
        # root_i == root_j.
        # Size 2. Total 4.
        # Should be INVALID.
        @test !valid_connection(c, 1, 2)
    end
    
    @testset "Invalid Full Loop" begin
        c = Connectivity(4, 4)
        for i in 1:4; c.open_ends[i] = 1; end

        @test !valid_connection(c, 1, 2)
    end
end

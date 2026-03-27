using Plots

function plot_matrix_sets(matrix_of_sets)
    """
    Plot a matrix where each cell contains Unicode characters from the corresponding set.

    Parameters:
    - matrix_of_sets: Matrix where each element is a Set/collection of Unicode characters
    """

    rows, cols = size(matrix_of_sets)
    point_size = floor(Int, 64 / rows)

    # Create empty plot
    plot(aspect_ratio=:equal,
         xlims=(0, cols),
         ylims=(0, rows),
         showaxis=false,
         grid=false,
         legend=false,
         background_color=:white)

    # Plot each cell
    for i in 1:rows, j in 1:cols
        # Get the set for this position
        char_set = matrix_of_sets[i, j]
        cell_x = j - 1
        cell_y = rows - i # Flip y to match matrix indexing

        if !isempty(char_set)
            chars = sort(collect(char_set)) # sort for consistent ordering
            n_chars = length(chars)
            
            cols_per_cell = ceil(Int, sqrt(n_chars))
            rows_per_cell = ceil(Int, n_chars / cols_per_cell)
            
            char_positions = []
            for (idx, char) in enumerate(chars)
                row_idx = div(idx-1, cols_per_cell) + 1
                col_idx = mod(idx-1, cols_per_cell) + 1
                
                x_offset = (col_idx - 0.5) * 1 / cols_per_cell
                y_offset = (rows_per_cell - row_idx + 0.5) * 1 / rows_per_cell
                
                push!(char_positions, (cell_x + x_offset, cell_y + y_offset))
            end
            
            # Calculate font size based on number of characters

            # Plot each character
            for (idx, char) in enumerate(chars)
                x_pos, y_pos = char_positions[idx]
                if length(chars) == 1
                    color = :green
                else
                    color = :blue
                end
                annotate!(x_pos, y_pos, text(string(char), color, pointsize=point_size, :center))
            end
        end

        # Draw cell border
        cell_x = (j-1) * (1 + 0)
        cell_y = (rows-i) * (1 + 0)
        plot!([cell_x, cell_x + 1, cell_x + 1, cell_x, cell_x],
              [cell_y, cell_y, cell_y + 1, cell_y + 1, cell_y],
              color=:gray, linewidth=1, alpha=0.5)
    end

    return current()
end

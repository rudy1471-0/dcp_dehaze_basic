`timescale 1ns/1ps
// dark_channel_stream.v
// Streaming dark channel: D(x,y) = min over a (2R+1)x(2R+1) window of min(R,G,B).
// Pixels outside the image are ignored (identical to replicate padding for a min filter).
//
// The module scans a padded frame of (W+R) x (H+R) positions. Real pixels are taken
// from the input stream (in_valid/in_ready); padding positions are generated internally
// as 255 while in_ready is low. Storage: 2R line-buffer rows of 8 bits and an RGB delay
// line of R*(W+R)+R pixels. No frame buffer.
//
// Output: one pixel per image position in raster order, with the dark channel value and
// the original RGB of the same pixel. scan_done pulses once the frame has fully left
// this module (plus a short guard time), after which the next frame is accepted.
module dark_channel_stream #(
    parameter W = 640,
    parameter H = 480,
    parameter R = 7            // window radius, 1..7
) (
    input  wire        clk,
    input  wire        rst,        // synchronous, active high
    input  wire        in_valid,
    output wire        in_ready,
    input  wire [23:0] in_rgb,     // {R,G,B}
    output reg         out_valid,
    output reg  [7:0]  out_dark,
    output wire [23:0] out_rgb,
    output reg         out_first,  // with out_valid: pixel (0,0)
    output reg         out_last,   // with out_valid: pixel (W-1,H-1)
    output reg         scan_done
);
    localparam PW    = W + R;
    localparam PH    = H + R;
    localparam N     = 2 * R;                 // stored taps per direction
    localparam DEPTH = R * PW + R;            // RGB delay in scan steps
    localparam DAW   = $clog2(DEPTH);
    localparam GUARD = 5'd31;

    // ---------------- scan controller ----------------
    reg [11:0] sx, sy;
    reg        waiting;
    reg [4:0]  wait_cnt;

    wire real_px = (sx < W) && (sy < H);
    assign in_ready = !waiting && real_px && !rst;
    wire step = !waiting && !rst && (real_px ? in_valid : 1'b1);

    always @(posedge clk) begin
        scan_done <= 1'b0;
        if (rst) begin
            sx <= 12'd0; sy <= 12'd0; waiting <= 1'b0; wait_cnt <= 5'd0;
        end else if (waiting) begin
            wait_cnt <= wait_cnt + 5'd1;
            if (wait_cnt == GUARD) begin
                waiting <= 1'b0; scan_done <= 1'b1;
            end
        end else if (step) begin
            if (sx == PW - 1) begin
                sx <= 12'd0;
                if (sy == PH - 1) begin
                    sy <= 12'd0; waiting <= 1'b1; wait_cnt <= 5'd0;
                end else begin
                    sy <= sy + 12'd1;
                end
            end else begin
                sx <= sx + 12'd1;
            end
        end
    end

    // ---------------- stage A: min(R,G,B) ----------------
    wire [7:0] c_r = in_rgb[23:16], c_g = in_rgb[15:8], c_b = in_rgb[7:0];
    wire [7:0] m_rg  = (c_r < c_g) ? c_r : c_g;
    wire [7:0] m_rgb = (m_rg < c_b) ? m_rg : c_b;

    reg        vA;
    reg [7:0]  m_a;
    reg [11:0] sx_a, sy_a;
    always @(posedge clk) begin
        vA <= step;
        if (step) begin
            m_a  <= real_px ? m_rgb : 8'hFF;
            sx_a <= sx;
            sy_a <= sy;
        end
    end

    // ---------------- stage B: horizontal minimum ----------------
    reg [7:0] h [0:N-1];                      // h[k] = value at column sx_a-1-k of this row
    wire [127:0] hbus;
    assign hbus[7:0] = m_a;
    genvar k;
    generate
        for (k = 0; k < 15; k = k + 1) begin : g_h
            if (k < N) begin : g_used
                assign hbus[8*(k+1) +: 8] = (sx_a > k) ? h[k] : 8'hFF;
            end else begin : g_pad
                assign hbus[8*(k+1) +: 8] = 8'hFF;
            end
        end
    endgenerate
    wire [7:0] hmin;
    min_tree16 u_hmin (.din(hbus), .dout(hmin));

    reg            vB;
    reg [7:0]      hmin_b;
    reg [11:0]     sx_b, sy_b;
    reg [8*N-1:0]  col_b;                     // slot k = hmin of row sy-1-k at this column
    reg [8*N-1:0]  lb [0:PW-1];               // line buffers (infers block RAM)
    integer j;
    always @(posedge clk) begin
        vB     <= vA;
        hmin_b <= hmin;
        sx_b   <= sx_a;
        sy_b   <= sy_a;
        col_b  <= lb[sx_a];
        if (vA) begin
            h[0] <= m_a;
            for (j = 1; j < N; j = j + 1) h[j] <= h[j-1];
        end
    end

    // ---------------- stage C: vertical minimum ----------------
    wire [127:0] vbus;
    assign vbus[7:0] = hmin_b;
    generate
        for (k = 0; k < 15; k = k + 1) begin : g_v
            if (k < N) begin : g_used
                assign vbus[8*(k+1) +: 8] = (sy_b > k) ? col_b[8*k +: 8] : 8'hFF;
            end else begin : g_pad
                assign vbus[8*(k+1) +: 8] = 8'hFF;
            end
        end
    endgenerate
    wire [7:0] vmin;
    min_tree16 u_vmin (.din(vbus), .dout(vmin));

    always @(posedge clk) begin
        if (vB) lb[sx_b] <= {col_b[8*(N-1)-1:0], hmin_b};
        out_dark  <= vmin;
        if (rst) begin
            out_valid <= 1'b0; out_first <= 1'b0; out_last <= 1'b0;
        end else begin
            out_valid <= vB && (sx_b >= R) && (sy_b >= R);
            out_first <= vB && (sx_b == R) && (sy_b == R);
            out_last  <= vB && (sx_b == PW - 1) && (sy_b == PH - 1);
        end
    end

    // ---------------- RGB delay line (aligns the centre pixel with its dark value) ----
    reg [23:0]    dl [0:DEPTH-1];             // infers block RAM, read-first
    reg [DAW-1:0] ptr;
    reg [23:0]    rgb_old, rgb_d1, rgb_d2;
    always @(posedge clk) begin
        if (rst) begin
            ptr <= {DAW{1'b0}};
        end else if (step) begin
            rgb_old <= dl[ptr];
            dl[ptr] <= in_rgb;
            ptr     <= (ptr == DEPTH - 1) ? {DAW{1'b0}} : ptr + 1'b1;
        end
        rgb_d1 <= rgb_old;
        rgb_d2 <= rgb_d1;
    end
    assign out_rgb = rgb_d2;
endmodule

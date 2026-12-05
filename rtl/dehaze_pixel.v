`timescale 1ns/1ps
// dehaze_pixel.v
// Per-pixel transmission estimate and scene-radiance recovery, 4 pipeline stages.
//
//   Amax  = max(Ar,Ag,Ab), treated as 1 if 0
//   ratio = min( (dark * RECIP[Amax]) >> 8 , 256 )          U1.8, 256 = 1.0
//   t     = max( 256 - ((OMEGA*ratio + 128) >> 8) , T0 )    U1.8
//   Jc    = clamp( Ac + (((Ic - Ac) * RECIP[t] + 128) >>> 8) , 0, 255 )
//   RECIP[x] = round(65536 / x), x = 1..256  (so RECIP[t]/256 = 1/t)
//
// in_A must be stable while pixels are in flight (it may change between frames,
// at least 4 clocks before the first pixel of the next frame).
module dehaze_pixel #(
    parameter OMEGA = 243,     // 0.95 * 256, rounded
    parameter T0    = 26       // 0.10 * 256, rounded
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        in_valid,
    input  wire [7:0]  in_dark,
    input  wire [23:0] in_rgb,
    input  wire [23:0] in_A,
    output reg         out_valid,
    output reg  [23:0] out_rgb,
    output reg  [8:0]  out_t          // transmission of the output pixel (debug)
);
    // reciprocal table, 257 x 17 bits
    reg [16:0] recip [0:256];
    integer i;
    initial begin
        recip[0] = 17'd65536;
        for (i = 1; i <= 256; i = i + 1) recip[i] = (65536 + i / 2) / i;
    end

    // frame constants
    wire [7:0] a_r = in_A[23:16], a_g = in_A[15:8], a_b = in_A[7:0];
    wire [7:0] a_rg  = (a_r > a_g) ? a_r : a_g;
    wire [7:0] a_max = (a_rg > a_b) ? a_rg : a_b;
    reg  [8:0]  amax_q;
    reg  [16:0] recip_a;
    always @(posedge clk) begin
        amax_q  <= (a_max == 8'd0) ? 9'd1 : {1'b0, a_max};
        recip_a <= recip[amax_q];
    end

    // stage 1: ratio = dark / Amax
    wire [24:0] p1 = in_dark * recip_a;
    reg         v1;
    reg [8:0]   ratio;
    reg [23:0]  rgb1;
    // stage 2: transmission
    wire [16:0] p2 = OMEGA * ratio + 17'd128;
    wire [9:0]  tq = 10'd256 - {1'b0, p2[16:8]};
    reg         v2;
    reg [8:0]   t2;
    reg [23:0]  rgb2;
    // stage 3: reciprocal of t
    reg         v3;
    reg [16:0]  rt;
    reg [8:0]   t3;
    reg [23:0]  rgb3;

    function [7:0] recon;
        input [7:0]  ic;
        input [7:0]  ac;
        input [16:0] r;
        reg signed [9:0]  d;
        reg signed [27:0] p;
        reg signed [27:0] s;
        begin
            d = $signed({2'b00, ic}) - $signed({2'b00, ac});
            p = d * $signed({1'b0, r});
            s = ((p + 28'sd128) >>> 8) + $signed({20'd0, ac});
            if (s < 0)        recon = 8'd0;
            else if (s > 255) recon = 8'd255;
            else              recon = s[7:0];
        end
    endfunction

    always @(posedge clk) begin
        ratio <= (p1[24:8] > 17'd256) ? 9'd256 : p1[16:8];
        rgb1  <= in_rgb;

        t2    <= (tq < T0) ? T0 : tq[8:0];
        rgb2  <= rgb1;

        rt    <= recip[t2];
        t3    <= t2;
        rgb3  <= rgb2;

        out_rgb <= {recon(rgb3[23:16], a_r, rt), recon(rgb3[15:8], a_g, rt), recon(rgb3[7:0], a_b, rt)};
        out_t   <= t3;

        if (rst) begin
            v1 <= 1'b0; v2 <= 1'b0; v3 <= 1'b0; out_valid <= 1'b0;
        end else begin
            v1 <= in_valid; v2 <= v1; v3 <= v2; out_valid <= v3;
        end
    end
endmodule

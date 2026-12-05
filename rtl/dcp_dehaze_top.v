`timescale 1ns/1ps
// dcp_dehaze_top.v
// Basic Dark Channel Prior dehazing, fully streaming, board independent.
//
//   pixel in -> dark channel (15x15) -> transmission -> radiance recovery -> pixel out
//
// Atmospheric light A = RGB of the pixel with the largest dark-channel value
// (first one in raster order on ties). It is measured during a frame and applied
// to the NEXT frame. For a still image, send the image twice and keep the second
// output frame. After reset A = (255,255,255).
//
// Input : in_valid / in_ready handshake, 24-bit {R,G,B}, W*H pixels per frame, raster order.
// Output: out_valid with 24-bit {R,G,B}, W*H pixels per frame, raster order.
module dcp_dehaze_top #(
    parameter W = 640,
    parameter H = 480,
    parameter R = 7
) (
    input  wire        clk100,
    input  wire        rst,
    input  wire        in_valid,
    output wire        in_ready,
    input  wire [23:0] in_rgb,
    output wire        out_valid,
    output wire [23:0] out_rgb,
    output reg         frame_done,   // pulse: frame finished, atm_light updated
    output reg  [23:0] atm_light     // A used for the frame currently being output
);
    wire        dc_valid, dc_first, dc_last, dc_done;
    wire [7:0]  dc_dark;
    wire [23:0] dc_rgb;

    dark_channel_stream #(.W(W), .H(H), .R(R)) u_dark (
        .clk(clk100), .rst(rst),
        .in_valid(in_valid), .in_ready(in_ready), .in_rgb(in_rgb),
        .out_valid(dc_valid), .out_dark(dc_dark), .out_rgb(dc_rgb),
        .out_first(dc_first), .out_last(dc_last), .scan_done(dc_done)
    );

    // atmospheric light: running maximum of the dark channel
    reg [7:0]  best_d;
    reg [23:0] best_rgb, a_next;
    wire better = dc_first || (dc_dark > best_d);
    always @(posedge clk100) begin
        frame_done <= 1'b0;
        if (rst) begin
            atm_light <= 24'hFFFFFF;
            a_next    <= 24'hFFFFFF;
            best_d    <= 8'd0;
            best_rgb  <= 24'hFFFFFF;
        end else begin
            if (dc_valid) begin
                if (better) begin //When better is true, it saves D in best_d and the pixel’s RGB in best_rgb.
                    best_d   <= dc_dark; 
                    best_rgb <= dc_rgb;
                end
                if (dc_last) a_next <= better ? dc_rgb : best_rgb; //On the last pixel of the frame, the winner is copied to a_next.
            end
            if (dc_done) begin
                atm_light  <= a_next;
                frame_done <= 1'b1;
            end
        end
    end

    dehaze_pixel u_pix (
        .clk(clk100), .rst(rst),
        .in_valid(dc_valid), .in_dark(dc_dark), .in_rgb(dc_rgb), .in_A(atm_light),
        .out_valid(out_valid), .out_rgb(out_rgb), .out_t()
    );
endmodule

`timescale 1ns/1ps
// min_tree16.v - combinational minimum of 16 unsigned 8-bit values (4 comparator levels).
// Unused inputs must be tied to 8'hFF.
module min_tree16 (
    input  wire [127:0] din,   // 16 x 8-bit, slot k = din[8*k +: 8]
    output wire [7:0]   dout
);
    wire [63:0] l1;
    wire [31:0] l2;
    wire [15:0] l3;
    genvar i;
    generate
        for (i = 0; i < 8; i = i + 1) begin : g1
            assign l1[8*i +: 8] = (din[16*i +: 8] < din[16*i+8 +: 8]) ? din[16*i +: 8] : din[16*i+8 +: 8];
        end
        for (i = 0; i < 4; i = i + 1) begin : g2
            assign l2[8*i +: 8] = (l1[16*i +: 8] < l1[16*i+8 +: 8]) ? l1[16*i +: 8] : l1[16*i+8 +: 8];
        end
        for (i = 0; i < 2; i = i + 1) begin : g3
            assign l3[8*i +: 8] = (l2[16*i +: 8] < l2[16*i+8 +: 8]) ? l2[16*i +: 8] : l2[16*i+8 +: 8];
        end
    endgenerate
    assign dout = (l3[7:0] < l3[15:8]) ? l3[7:0] : l3[15:8];
endmodule

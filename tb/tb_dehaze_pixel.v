// tb_dehaze_pixel.v - self-checking test of dehaze_pixel with vectors from the Python model.
// Each vector: {A[23:0], dark[7:0], rgb[23:0], expected[23:0]}.
`timescale 1ns/1ps
module tb_dehaze_pixel;
    localparam NV = 4180;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg         rst = 1'b1, in_valid = 1'b0;
    reg  [7:0]  in_dark = 8'd0;
    reg  [23:0] in_rgb = 24'd0, in_A = 24'd0;
    wire        out_valid;
    wire [23:0] out_rgb;
    wire [8:0]  out_t;

    dehaze_pixel dut (.clk(clk), .rst(rst), .in_valid(in_valid), .in_dark(in_dark),
                      .in_rgb(in_rgb), .in_A(in_A), .out_valid(out_valid), .out_rgb(out_rgb), .out_t(out_t));

    reg [79:0] vec [0:NV-1];
    reg [8*200-1:0] dir;
    integer i, errors = 0;

    initial begin
        if (!$value$plusargs("dir=%s", dir)) dir = "";
        $readmemh({dir, "pixel_vectors.hex"}, vec);
        repeat (3) @(posedge clk);
        @(negedge clk) rst = 1'b0;
        for (i = 0; i < NV; i = i + 1) begin
            @(negedge clk);
            in_A = vec[i][79:56];
            repeat (3) @(negedge clk);           // let the frame constants settle
            in_dark = vec[i][55:48]; in_rgb = vec[i][47:24]; in_valid = 1'b1;
            @(negedge clk) in_valid = 1'b0;
            while (!out_valid) @(negedge clk);
            if (out_rgb !== vec[i][23:0] || out_t < 9'd26 || out_t > 9'd256) begin
                errors = errors + 1;
                if (errors < 10) $display("ERROR: vector %0d A=%h dark=%h rgb=%h got %h expected %h t=%0d",
                    i, vec[i][79:56], vec[i][55:48], vec[i][47:24], out_rgb, vec[i][23:0], out_t);
            end
        end
        if (errors == 0) $display("RESULT: PASS  (dehaze_pixel, %0d vectors)", NV);
        else             $display("RESULT: FAIL  (dehaze_pixel, %0d errors)", errors);
        $finish;
    end
endmodule

// tb_dark_channel.v - self-checking test of dark_channel_stream against the Python model.
// Checks the dark value, the aligned RGB pixel, the first/last flags and the pixel count.
`timescale 1ns/1ps
module tb_dark_channel;
    parameter W = 64;
    parameter H = 48;
    localparam NPIX = W * H;

    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg         rst = 1'b1, in_valid = 1'b0;
    reg  [23:0] in_rgb = 24'd0;
    wire        in_ready, out_valid, out_first, out_last, scan_done;
    wire [7:0]  out_dark;
    wire [23:0] out_rgb;

    dark_channel_stream #(.W(W), .H(H), .R(7)) dut (
        .clk(clk), .rst(rst), .in_valid(in_valid), .in_ready(in_ready), .in_rgb(in_rgb),
        .out_valid(out_valid), .out_dark(out_dark), .out_rgb(out_rgb),
        .out_first(out_first), .out_last(out_last), .scan_done(scan_done)
    );

    reg [23:0] img  [0:NPIX-1];
    reg [7:0]  expd [0:NPIX-1];
    reg [8*64-1:0]  name;
    reg [8*200-1:0] dir;
    reg [8*400-1:0] base;
    integer out_cnt = 0, errors = 0, n, f;
    reg done = 1'b0;

    always @(posedge clk) if (!rst && out_valid) begin
        if (out_cnt < NPIX) begin
            if (out_dark !== expd[out_cnt] || out_rgb !== img[out_cnt] ||
                out_first !== (out_cnt == 0) || out_last !== (out_cnt == NPIX - 1)) begin
                errors = errors + 1;
                if (errors < 10) $display("ERROR: pixel %0d dark %h (exp %h) rgb %h (exp %h) first %b last %b",
                    out_cnt, out_dark, expd[out_cnt], out_rgb, img[out_cnt], out_first, out_last);
            end
        end
        out_cnt = out_cnt + 1;
    end
    always @(posedge clk) if (scan_done) done <= 1'b1;

    initial begin
        if (!$value$plusargs("name=%s", name)) name = "random";
        if (!$value$plusargs("dir=%s", dir)) dir = "";
        $sformat(base, "%0s%0s_%0dx%0d", dir, name, W, H);
        $readmemh({base, "_in.hex"},   img);
        $readmemh({base, "_dark.hex"}, expd);
        repeat (5) @(posedge clk);
        @(negedge clk) rst = 1'b0;
        for (f = 0; f < 2; f = f + 1) begin      // two frames back to back
            out_cnt = 0; done = 1'b0; n = 0;
            while (n < NPIX) begin
                @(negedge clk);
                in_valid = ($random % 4 != 0);
                in_rgb   = img[n];
                @(posedge clk);
                if (in_valid && in_ready) n = n + 1;
            end
            @(negedge clk) in_valid = 1'b0;
            wait (done);
            @(posedge clk);
            if (out_cnt != NPIX) begin
                errors = errors + 1;
                $display("ERROR: frame %0d produced %0d pixels", f, out_cnt);
            end
        end
        if (errors == 0) $display("RESULT: PASS  (dark channel, %0s)", base);
        else             $display("RESULT: FAIL  (dark channel, %0s, %0d errors)", base, errors);
        $finish;
    end
endmodule

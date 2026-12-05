// tb_dcp_top.v - self-checking system testbench.
// Sends the image twice (pass 1 measures A, pass 2 uses it) and compares every output
// pixel of both passes, and the measured atmospheric light, with the Python golden model.
// Select a test with  +name=<image>  (default "hazy") and parameters W, H.
// Vector files are read from the simulator's working directory, or from +dir=<path/>.
`timescale 1ns/1ps
module tb_dcp_top;
    parameter W = 640;
    parameter H = 480;
    parameter GAPS = 1;                 // 1 = insert random idle cycles on the input
    localparam NPIX = W * H;

    reg clk = 1'b0;
    always #5 clk = ~clk;               // 100 MHz

    reg         rst = 1'b1;
    reg         in_valid = 1'b0;
    reg  [23:0] in_rgb = 24'd0;
    wire        in_ready, out_valid, frame_done;
    wire [23:0] out_rgb, atm_light;

    dcp_dehaze_top #(.W(W), .H(H), .R(7)) dut (
        .clk100(clk), .rst(rst),
        .in_valid(in_valid), .in_ready(in_ready), .in_rgb(in_rgb),
        .out_valid(out_valid), .out_rgb(out_rgb),
        .frame_done(frame_done), .atm_light(atm_light)
    );

    reg [23:0] img  [0:NPIX-1];
    reg [23:0] exp1 [0:NPIX-1];
    reg [23:0] exp2 [0:NPIX-1];
    reg [23:0] expA [0:0];
    reg [8*64-1:0]  name;
    reg [8*200-1:0] dir;
    reg [8*400-1:0] base;

    integer pass = 0, out_cnt = 0, errors = 0, max_err = 0, frames = 0;
    integer cyc = 0, cyc_start = 0, fd, i, e, c;

    always @(posedge clk) cyc <= cyc + 1;

    // output checker
    reg [23:0] expv;
    always @(posedge clk) if (!rst && out_valid) begin
        if (out_cnt >= NPIX) begin
            errors = errors + 1;
            if (errors < 10) $display("ERROR: extra output pixel in pass %0d", pass);
        end else begin
            expv = (pass == 0) ? exp1[out_cnt] : exp2[out_cnt];
            if (out_rgb !== expv) begin
                errors = errors + 1;
                if (errors < 10) $display("ERROR: pass %0d pixel %0d (x=%0d y=%0d) got %h expected %h",
                                          pass + 1, out_cnt, out_cnt % W, out_cnt / W, out_rgb, expv);
            end
            for (c = 0; c < 3; c = c + 1) begin
                e = out_rgb[8*c +: 8] - expv[8*c +: 8];
                if (e < 0) e = -e;
                if (e > max_err) max_err = e;
            end
            if (pass == 1) $fdisplay(fd, "%06x", out_rgb);
        end
        out_cnt = out_cnt + 1;
    end

    always @(posedge clk) if (frame_done) frames = frames + 1;

    task send_frame;
        integer n;
        begin
            n = 0;
            while (n < NPIX) begin
                @(negedge clk);
                if (GAPS && ($random % 8 == 0)) begin
                    in_valid = 1'b0;
                end else begin
                    in_valid = 1'b1;
                    in_rgb   = img[n];
                end
                @(posedge clk);
                if (in_valid && in_ready) n = n + 1;
            end
            @(negedge clk);
            in_valid = 1'b0;
        end
    endtask

    initial begin
        if (!$value$plusargs("name=%s", name)) name = "hazy";
        if (!$value$plusargs("dir=%s", dir)) dir = "";
        $sformat(base, "%0s%0s_%0dx%0d", dir, name, W, H);
        $display("TEST %0s", base);
        $readmemh({base, "_in.hex"},   img);
        $readmemh({base, "_exp1.hex"}, exp1);
        $readmemh({base, "_exp2.hex"}, exp2);
        $readmemh({base, "_A.hex"},    expA);
        fd = $fopen("out_pass2.hex", "w");

        repeat (5) @(posedge clk);
        @(negedge clk) rst = 1'b0;

        for (pass = 0; pass < 2; pass = pass + 1) begin
            out_cnt = 0;
            cyc_start = cyc;
            send_frame;
            wait (frames == pass + 1);
            repeat (4) @(posedge clk);
            if (out_cnt != NPIX) begin
                errors = errors + 1;
                $display("ERROR: pass %0d produced %0d pixels, expected %0d", pass + 1, out_cnt, NPIX);
            end
            if (atm_light !== expA[0]) begin
                errors = errors + 1;
                $display("ERROR: atmospheric light %h, expected %h", atm_light, expA[0]);
            end
            $display("pass %0d: %0d pixels, %0d clock cycles, A = %h", pass + 1, out_cnt, cyc - cyc_start, atm_light);
        end
        $fclose(fd);
        $display("max pixel error = %0d, mismatches = %0d", max_err, errors);
        if (errors == 0) $display("RESULT: PASS  (%0s)", base);
        else             $display("RESULT: FAIL  (%0s)", base);
        $finish;
    end

    initial begin
        #2000000000;
        $display("RESULT: FAIL (timeout)");
        $finish;
    end
endmodule

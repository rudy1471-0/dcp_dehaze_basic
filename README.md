# Basic DCP image dehazing (streaming, board independent)

A minimal Dark Channel Prior dehazer in synthesizable Verilog-2005. It needs no frame
buffer, no external memory and no vendor IP. Default size is 640 x 480 RGB888 at a
100 MHz clock (`clk100`); width, height and window radius are parameters.

## What it does

    pixel in -> min(R,G,B) -> 15x15 minimum (dark channel) -> transmission -> recovery -> pixel out

| Step | Definition (integers, 256 = 1.0) |
|---|---|
| Dark channel | `D = min over 15x15 of min(R,G,B)`, out-of-image pixels ignored |
| Atmospheric light | `A` = RGB of the pixel with the largest `D` (first in raster order) |
| Transmission | `ratio = min((D * RECIP[max(Ar,Ag,Ab)]) >> 8, 256)`, `t = max(256 - ((243*ratio + 128) >> 8), 26)` |
| Recovery | `Jc = clamp(Ac + (((Ic - Ac) * RECIP[t] + 128) >> 8), 0, 255)` |
| Reciprocal table | `RECIP[x] = round(65536 / x)`, x = 1..256 |

omega = 243/256 = 0.949, t0 = 26/256 = 0.102.

## Simplifications compared with the full specification

- No guided filter. Transmission is the raw 15x15 patch estimate, so block/halo
  artefacts appear near depth edges.
- Atmospheric light is the single brightest dark-channel pixel, not the top 0.1% set.
- Transmission uses one scalar (the largest channel of A) and reuses the dark channel.
- A is measured on one frame and applied to the next. For a still image, send it twice
  and keep the second output. The first output uses A = (255,255,255).
- 8-bit fixed point with a 257-entry reciprocal table; no dividers.

## Storage (640 x 480)

| Memory | Size |
|---|---|
| Line buffers, 14 rows x 647 x 8 bit | 72,464 bits |
| RGB delay line, 4,536 x 24 bit | 108,864 bits |
| Reciprocal table, 257 x 17 bit | 4,369 bits |

## Files

    rtl/min_tree16.v            16-input minimum tree
    rtl/dark_channel_stream.v   padded scan, 15x15 minimum, RGB alignment
    rtl/dehaze_pixel.v          transmission and recovery pipeline
    rtl/dcp_dehaze_top.v        top level, atmospheric light
    tb/tb_dehaze_pixel.v        4,180 vectors incl. A = 0, saturation cases
    tb/tb_dark_channel.v        dark channel vs Python, 9 images
    tb/tb_dcp_top.v             full system vs Python, both passes
    python/dcp_model.py         bit-exact integer model + float version
    python/gen_vectors.py       test images and golden hex vectors
    python/hex2png.py           view a simulation output as PNG
    vectors/                    generated inputs and expected outputs
    constraints/generic_clock_template.xdc
    run_all.sh                  runs everything with Icarus Verilog

## Top-level interface (`dcp_dehaze_top`)

| Port | Dir | Meaning |
|---|---|---|
| `clk100`, `rst` | in | clock; synchronous active-high reset |
| `in_valid`, `in_ready`, `in_rgb[23:0]` | in/out/in | input pixel `{R,G,B}`, raster order; a pixel is taken when both are high |
| `out_valid`, `out_rgb[23:0]` | out | output pixel, raster order, W*H per frame |
| `frame_done` | out | one-clock pulse after each frame |
| `atm_light[23:0]` | out | A being applied |

`in_ready` goes low while the module inserts its own padding (7 cycles per row, 7 rows
per frame). A source that cannot pause, such as a camera, needs a small FIFO or blanking.

## Running the tests

Icarus Verilog (what the results below came from):

    ./run_all.sh

Vivado XSim:

1. Create an RTL project with any Artix-7 part. Add the four files in `rtl/` as design sources.
2. Add the three files in `tb/` as simulation sources. Add all `vectors/*.hex` files as
   simulation sources too, so Vivado copies them into the simulation directory.
3. Set `tb_dcp_top` as simulation top and run with `run all`. It reads `hazy_640x480_*.hex`
   and prints `RESULT: PASS` or `RESULT: FAIL`.
4. For the small images set generics `W=64 H=48` and add `-testplusarg name=random`
   (or black, white, grey, hgrad, vgrad, checker, edges, hazy) under
   Simulation Settings > xsim.simulate.xsim.more_options.
5. For the other benches set `tb_dark_channel` or `tb_dehaze_pixel` as top.
6. `out_pass2.hex` is written to the simulation directory. View it with
   `python3 python/hex2png.py out_pass2.hex 640 480 out.png`.

## Not done

- Not run in Vivado: no XSim run, synthesis, utilisation or timing results exist yet.
- 100 MHz timing closure is unverified. The longest paths are the two minimum trees.
- No board, pins or video interface. `constraints/generic_clock_template.xdc` holds the clock only.

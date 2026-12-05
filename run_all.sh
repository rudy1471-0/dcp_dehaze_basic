#!/bin/sh
# Runs every testbench with Icarus Verilog. Requires: iverilog, python3 (numpy, pillow).
set -e
cd "$(dirname "$0")"
[ -f vectors/pixel_vectors.hex ] || (cd python && python3 gen_vectors.py)
mkdir -p build
RTL="rtl/min_tree16.v rtl/dark_channel_stream.v rtl/dehaze_pixel.v rtl/dcp_dehaze_top.v"
iverilog -g2005 -Wall -o build/pix.vvp tb/tb_dehaze_pixel.v $RTL
vvp -n build/pix.vvp +dir=vectors/ | grep -E "ERROR|RESULT"
iverilog -g2005 -Wall -o build/dark.vvp tb/tb_dark_channel.v $RTL
for n in black white grey hgrad vgrad checker random edges hazy; do
  vvp -n build/dark.vvp +dir=vectors/ +name=$n | grep -E "ERROR|RESULT"
done
iverilog -g2005 -Wall -P tb_dcp_top.W=64 -P tb_dcp_top.H=48 -o build/top_small.vvp tb/tb_dcp_top.v $RTL
for n in black white grey hgrad vgrad checker random edges hazy; do
  vvp -n build/top_small.vvp +dir=vectors/ +name=$n | grep -E "ERROR|RESULT"
done
iverilog -g2005 -Wall -o build/top.vvp tb/tb_dcp_top.v $RTL
(cd build && vvp -n top.vvp +dir=../vectors/ +name=hazy | grep -E "ERROR|RESULT|pass |max")
python3 python/hex2png.py build/out_pass2.hex 640 480 build/rtl_output_640x480.png

"""Convert a testbench output hex file (one RRGGBB per line) to PNG.
Usage: python3 hex2png.py out.hex width height out.png"""
import sys
import numpy as np
from PIL import Image
path, w, h, png = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
px = [int(l, 16) for l in open(path) if l.strip()]
a = np.array([[(p >> 16) & 255, (p >> 8) & 255, p & 255] for p in px], dtype=np.uint8).reshape(h, w, 3)
Image.fromarray(a).save(png)

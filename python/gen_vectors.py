"""Generate test images and golden vectors (hex) for the Verilog testbenches.
Usage: python3 gen_vectors.py [output_dir]     (default ../vectors)"""
import os, sys
import numpy as np
from PIL import Image
import dcp_model as m

out_dir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'vectors')
os.makedirs(out_dir, exist_ok=True)
rng = np.random.default_rng(1)


def scene(w, h):
    """Colourful haze-free scene J, and a hazy version I = J*t + A*(1-t), haze thicker toward the top."""
    y, x = np.mgrid[0:h, 0:w]
    j = np.zeros((h, w, 3), dtype=np.float64)
    bs = max(w // 16, 4)
    blk = ((x // bs) + (y // bs))
    j[:, :, 0] = 40 + 180 * ((blk % 3) == 0) + 20 * np.sin(x / 7.0)
    j[:, :, 1] = 30 + 170 * ((blk % 3) == 1) + 20 * np.cos(y / 5.0)
    j[:, :, 2] = 20 + 190 * ((blk % 3) == 2)
    j[(x // bs) % 5 == 4] *= 0.25                      # dark stripes
    j = np.clip(j, 0, 255)
    t = 0.25 + 0.7 * (y / (h - 1))                     # far (top) = hazy
    A = np.array([225.0, 228.0, 232.0])
    i = j * t[:, :, None] + A * (1 - t[:, :, None])
    i[0:max(h // 12, 2), :, :] = A                     # strip of pure haze / sky
    return np.clip(np.rint(j), 0, 255).astype(np.uint8), np.clip(np.rint(i), 0, 255).astype(np.uint8)


def images(w, h):
    y, x = np.mgrid[0:h, 0:w]
    z = np.zeros((h, w, 3), dtype=np.uint8)
    d = {}
    d['black'] = z.copy()
    d['white'] = z + 255
    d['grey'] = z + 128
    d['hgrad'] = np.repeat((x * 255 // (w - 1))[:, :, None], 3, axis=2).astype(np.uint8)
    d['vgrad'] = np.repeat((y * 255 // (h - 1))[:, :, None], 3, axis=2).astype(np.uint8)
    d['checker'] = np.repeat(((((x // 8) + (y // 8)) % 2) * 255)[:, :, None], 3, axis=2).astype(np.uint8)
    d['random'] = rng.integers(0, 256, (h, w, 3), dtype=np.uint8)
    e = z + 20
    e[:, w // 2:, :] = (240, 200, 60)
    e[h // 2:, :, 2] = 250
    d['edges'] = e
    d['hazy'] = scene(w, h)[1]
    return d


def wr_rgb(path, img):
    with open(path, 'w') as f:
        for p in img.reshape(-1, 3):
            f.write('%02x%02x%02x\n' % (p[0], p[1], p[2]))


def emit(name, img):
    h, w, _ = img.shape
    tag = '%s_%dx%d' % (name, w, h)
    dark = m.dark_channel(img)
    A = m.estimate_A(img, dark)
    f1 = m.dehaze(img, (255, 255, 255))     # first pass: A = reset value
    f2 = m.dehaze(img, A)                   # second pass: measured A
    wr_rgb(os.path.join(out_dir, tag + '_in.hex'), img)
    wr_rgb(os.path.join(out_dir, tag + '_exp1.hex'), f1)
    wr_rgb(os.path.join(out_dir, tag + '_exp2.hex'), f2)
    with open(os.path.join(out_dir, tag + '_dark.hex'), 'w') as f:
        f.write('\n'.join('%02x' % v for v in dark.ravel()) + '\n')
    with open(os.path.join(out_dir, tag + '_A.hex'), 'w') as f:
        f.write('%02x%02x%02x\n' % A)
    Image.fromarray(img).save(os.path.join(out_dir, tag + '_in.png'))
    Image.fromarray(f2).save(os.path.join(out_dir, tag + '_exp2.png'))
    fl = m.dehaze_float(img, A)
    diff = np.abs(f2.astype(int) - fl.astype(int))
    print('%-22s A=%-15s fixed-vs-float: max err %3d, mean err %.3f, PSNR %.1f dB'
          % (tag, A, diff.max(), diff.mean(), m.psnr(f2, fl)))
    return f2


for name, img in images(64, 48).items():
    emit(name, img)
clean, hazy = scene(640, 480)
res = emit('hazy', hazy)
print('640x480 scene: PSNR to haze-free truth, hazy input %.1f dB -> dehazed output %.1f dB'
      % (m.psnr(hazy, clean), m.psnr(res, clean)))

# unit vectors for dehaze_pixel: {A[23:0], dark[7:0], rgb[23:0], expected[23:0]}
with open(os.path.join(out_dir, 'pixel_vectors.hex'), 'w') as f:
    cases = []
    for A in [(0, 0, 0), (255, 255, 255), (1, 1, 1), (200, 0, 100), (128, 128, 128)]:
        for d in [0, 1, 127, 128, 254, 255]:
            for v in [0, 1, 127, 128, 254, 255]:
                cases.append((A, d, (v, 255 - v, v)))
    for _ in range(4000):
        cases.append((tuple(int(v) for v in rng.integers(0, 256, 3)), int(rng.integers(0, 256)),
                      tuple(int(v) for v in rng.integers(0, 256, 3))))
    for A, d, rgb in cases:
        e = m.dehaze_pixel(d, rgb, A)
        f.write('%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x\n' % (A + (d,) + rgb + e))
    print('pixel vectors:', len(cases))

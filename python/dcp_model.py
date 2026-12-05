"""Bit-exact integer model of the RTL in rtl/, plus a floating-point version for comparison."""
import numpy as np

R = 7          # window radius (15 x 15)
OMEGA = 243    # 0.95 * 256
T0 = 26        # 0.10 * 256
RECIP = np.array([65536] + [(65536 + i // 2) // i for i in range(1, 257)], dtype=np.int64)


def dark_channel(img, r=R):
    """min over (2r+1)^2 window of min(R,G,B); out-of-image pixels ignored. Brute force."""
    m = img.min(axis=2).astype(np.uint8)
    h, w = m.shape
    pad = np.full((h + 2 * r, w + 2 * r), 255, dtype=np.uint8)
    pad[r:r + h, r:r + w] = m
    d = np.full((h, w), 255, dtype=np.uint8)
    for dy in range(2 * r + 1):
        for dx in range(2 * r + 1):
            d = np.minimum(d, pad[dy:dy + h, dx:dx + w])
    return d


def estimate_A(img, dark):
    """RGB of the first pixel (raster order) with the maximum dark-channel value."""
    idx = int(np.argmax(dark))          # first occurrence
    y, x = divmod(idx, dark.shape[1])
    return tuple(int(v) for v in img[y, x])


def transmission(dark, A):
    amax = max(max(A), 1)
    ratio = np.minimum((dark.astype(np.int64) * RECIP[amax]) >> 8, 256)
    t = 256 - ((OMEGA * ratio + 128) >> 8)
    return np.maximum(t, T0)            # U1.8, 256 = 1.0


def recover(img, t, A):
    rt = RECIP[t]
    out = np.zeros_like(img)
    for c in range(3):
        d = img[:, :, c].astype(np.int64) - A[c]
        j = A[c] + ((d * rt + 128) >> 8)        # arithmetic shift = floor
        out[:, :, c] = np.clip(j, 0, 255)
    return out.astype(np.uint8)


def dehaze(img, A):
    dark = dark_channel(img)
    return recover(img, transmission(dark, A), A)


def dehaze_pixel(d, rgb, A):
    """Single-pixel version used for the dehaze_pixel unit test."""
    amax = max(max(A), 1)
    ratio = min((d * int(RECIP[amax])) >> 8, 256)
    t = max(256 - ((OMEGA * ratio + 128) >> 8), T0)
    rt = int(RECIP[t])
    return tuple(min(max(A[c] + (((rgb[c] - A[c]) * rt + 128) >> 8), 0), 255) for c in range(3))


def dehaze_float(img, A):
    """Same algorithm in floating point (no quantisation), for error reporting only."""
    dark = dark_channel(img).astype(np.float64)
    amax = max(max(A), 1)
    t = np.maximum(1.0 - 0.95 * np.minimum(dark / amax, 1.0), 0.1)
    a = np.array(A, dtype=np.float64)
    j = (img.astype(np.float64) - a) / t[:, :, None] + a
    return np.clip(np.rint(j), 0, 255).astype(np.uint8)


def psnr(a, b):
    mse = np.mean((a.astype(np.float64) - b.astype(np.float64)) ** 2)
    return float('inf') if mse == 0 else 10 * np.log10(255.0 ** 2 / mse)

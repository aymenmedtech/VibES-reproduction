#!/usr/bin/env python3
"""Sharpness metrics on 10 ms event windows: raw (vibrating) vs VibES-compensated.
Usage: python3 vibes_metrics.py [events.csv] [output_dir]
"""
import os
import sys

import numpy as np
import pandas as pd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

W, H = 1280, 720
WIN_US = 10_000
MIN_EVENTS = 2_000

home = os.path.expanduser("~")
csv_path = sys.argv[1] if len(sys.argv) > 1 else \
    os.path.join(home, "vibes_results/logo_vib/compensated_events/compensated_events.csv")
out_dir = sys.argv[2] if len(sys.argv) > 2 else \
    os.path.join(home, "vibes_results/logo_vib/metrics")
os.makedirs(out_dir, exist_ok=True)


def count_image(x, y):
    ok = (x >= 0) & (x < W) & (y >= 0) & (y < H)
    idx = y[ok].astype(np.int64) * W + x[ok].astype(np.int64)
    return np.bincount(idx, minlength=W * H).reshape(H, W).astype(np.float64)


def sharpness(img):
    var = img.var()
    gx = img[:, 1:] - img[:, :-1]
    gy = img[1:, :] - img[:-1, :]
    grad = np.sqrt(gx[:-1, :] ** 2 + gy[:, :-1] ** 2).mean()
    return var, grad


rows = []
example = {}


def process(df):
    if df.empty:
        return
    t = df["t_us"].to_numpy()
    win = t // WIN_US
    cuts = np.flatnonzero(np.diff(win)) + 1
    for part in np.split(np.arange(len(df)), cuts):
        if len(part) < MIN_EVENTS:
            continue
        sub = df.iloc[part]
        w = int(win[part[0]])
        raw = count_image(sub["x_raw"].to_numpy(), sub["y_raw"].to_numpy())
        comp = count_image(sub["x_comp"].to_numpy(), sub["y_comp"].to_numpy())
        vr, gr = sharpness(raw)
        vc, gc = sharpness(comp)
        rows.append((w, len(part), vr, vc, gr, gc))
        if len(rows) == 10:
            example["raw"], example["comp"], example["w"] = raw, comp, w


dtypes = {"t_us": np.int64, "x_raw": np.int32, "y_raw": np.int32,
          "x_comp": np.int32, "y_comp": np.int32, "p": np.int8}
carry = None
for chunk in pd.read_csv(csv_path, dtype=dtypes, chunksize=4_000_000):
    if carry is not None:
        chunk = pd.concat([carry, chunk], ignore_index=True)
    last = chunk["t_us"].iloc[-1] // WIN_US
    is_last = (chunk["t_us"] // WIN_US).to_numpy() == last
    carry = chunk[is_last]
    process(chunk[~is_last])
process(carry)

if not rows:
    sys.exit("No complete windows found. Is the CSV the new 6-column format?")

res = pd.DataFrame(rows, columns=["window", "events", "var_raw", "var_comp", "grad_raw", "grad_comp"])
res.to_csv(os.path.join(out_dir, "metrics.csv"), index=False)

print("\nWindows analysed: %d (10 ms each)" % len(res))
print("%-26s %12s %12s %8s" % ("metric (mean +- std)", "raw", "compensated", "ratio"))
for name, a, b in (("variance", "var_raw", "var_comp"), ("gradient magnitude", "grad_raw", "grad_comp")):
    ra, rb = res[a], res[b]
    print("%-26s %6.3f+-%5.3f %6.3f+-%5.3f %7.2fx" %
          (name, ra.mean(), ra.std(), rb.mean(), rb.std(), rb.mean() / ra.mean()))
better = ((res.var_comp > res.var_raw) & (res.grad_comp > res.grad_raw)).mean() * 100
print("Windows where compensation is sharper on both metrics: %.0f%%" % better)

t_ms = (res["window"] - res["window"].iloc[0]) * WIN_US / 1000.0
fig, ax = plt.subplots(1, 2, figsize=(11, 3.6))
for a, (r, c, title) in zip(ax, (("var_raw", "var_comp", "Variance of event counts"),
                                 ("grad_raw", "grad_comp", "Mean gradient magnitude"))):
    a.plot(t_ms, res[r], label="raw (vibrating)")
    a.plot(t_ms, res[c], label="VibES compensated")
    a.set_xlabel("time (ms)"); a.set_title(title); a.legend(); a.grid(alpha=0.3)
fig.tight_layout()
fig.savefig(os.path.join(out_dir, "metrics.png"), dpi=150)

if example:
    fig, ax = plt.subplots(1, 2, figsize=(13, 4.2))
    vmax = max(np.percentile(example["raw"], 99.5), 1)
    for a, key, title in zip(ax, ("raw", "comp"), ("Raw (vibrating), 10 ms", "VibES compensated, 10 ms")):
        a.imshow(example[key], cmap="gray_r", vmin=0, vmax=vmax)
        a.set_title(title); a.axis("off")
    fig.tight_layout()
    fig.savefig(os.path.join(out_dir, "before_after.png"), dpi=150)

print("\nSaved to %s:\n  metrics.csv  metrics.png  before_after.png" % out_dir)

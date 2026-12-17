# VibES reproduction: vibration compensation on the public dataset

I built and ran the public [VibES](https://github.com/utiasSTARS/VibES) pipeline (Polizzi et al., 3DV 2025) on the authors' public recording `logo_vib`, saved its motion-compensated events, and measured how much sharper they are than the raw vibrating events.

This repo contains only my scripts, patches and results. The VibES code and the dataset belong to their authors and are not included here.

## Result

![Raw vs compensated, one 10 ms window](figures/before_after.png)

In a 10 ms window of the Logo scene, the raw events show doubled outlines from the induced vibration. After compensation each edge collapses to a single line.

Measured over 100 consecutive 10 ms windows (first 1 s of compensated events, `logo_vib`):

| Metric | Raw (vibrating) | Compensated | Ratio |
|---|---|---|---|
| Variance of per-pixel event counts | 2.42 ± 0.12 | 3.88 ± 0.14 | 1.61x |
| Mean gradient magnitude of the count image | 0.530 ± 0.002 | 0.557 ± 0.011 | 1.05x |

Compensation had higher variance in 100% of windows and was sharper on both metrics in 99%. Values are mean ± standard deviation over windows.

![Metrics over time](figures/metrics.png)

The estimator behaved as in the paper: NUFFT initialisation found one dominant harmonic at 48.87 Hz (307.1 rad/s), with amplitudes of about 4.4 px (x) and 2.4 px (y), and the per-axis IEKF took over from there.

### What this does and does not show

- It is one scene, one recording, and 1 s of events. It shows that the pipeline runs and that its output is sharper. It is not a benchmark.
- These are not the paper's numbers. I implemented the two sharpness metrics from the paper's description (`vibes_metrics.py`) and did not check them against the authors' `evaluation/variance_grad_metrics.cpp`. Do not compare my ratios with the paper's tables.
- The gradient-magnitude gain is small (5%) even though the image difference is obvious. I have not investigated why.
- Saved events start only after the NUFFT estimation finishes, so the first moments of the recording are not included.

## What I changed in the upstream code

All changes are applied by the scripts, so the upstream repo is not modified in this one.

1. **Build fix.** The `quickgui` submodule inside `haste`, and its own `imgui` and `implot` submodules, are not fetched by a plain recursive submodule update when the first attempt fails partway. The setup script clones them explicitly.
2. **Saving the output.** `demo/compensation.cpp` has a commented-out `#define STORE`, but nothing in the code reads it, so enabling it alone saves nothing. The patch adds a writer that saves compensated events as CSV.
3. **Raw and compensated positions.** The second patch stores each event's undistorted raw position next to its compensated position, so the two can be compared directly.
4. **Whole-image compensation.** The demo compensates only the right half of the image by default (a split-screen view). The patch sets the split line to 0.

## Reproduce it

Tested on Windows 11 with WSL2 (Ubuntu 22.04) and Docker.

1. Install Docker and git-lfs in WSL.
2. Download the dataset from Hugging Face (`viciopoli/VibES`) into `~/vibes_dataset`. `logo_vib.hdf5` is 5.1 GB.
3. Run the scripts:

```bash
bash vibes_setup.sh      # clone, fix submodules, patch, build the image, run, check output
bash vibes_patch2.sh     # add raw + compensated columns, rebuild, run (1 s of events)
python3 vibes_metrics.py # metrics.csv, metrics.png, before_after.png
```

The first Docker build takes several minutes. The 1 s clip is about 0.7 GB of CSV.

| File | Purpose |
|---|---|
| `vibes_setup.sh` | Clones VibES, fixes submodules, applies patch 1, builds the Docker image, runs it |
| `vibes_patch2.sh` | Applies patch 2 (raw and compensated columns), rebuilds, reruns |
| `vibes_metrics.py` | Variance and gradient magnitude per 10 ms window, raw vs compensated, plus figures |
| `figures/` | The two figures above |

## Next step

The paper lists adaptive vibration and real-time performance as future work. I plan to prototype a lightweight supervisor around the existing pipeline that:

- monitors the event rate and switches the vibration off in dynamic scenes, and back on (with hysteresis) when the rate drops,
- applies simple event filtering only when the rate approaches the processing limit, and
- falls back to always-on VibES if the EKF innovation or covariance becomes unreliable, so the current method stays the worst case.

The same metrics code will evaluate it against this baseline. The first version will be a simulation on spliced static and dynamic segments, with motor energy estimated from motor-on time.

## Credit

VibES: Vincenzo Polizzi, Stephen Yang, Quentin Clark, Jonathan Kelly, Igor Gilitschenski, David B. Lindell. *VibES: Induced Vibration for Persistent Event-Based Sensing.* International Conference on 3D Vision (3DV), 2025. [Paper](https://arxiv.org/abs/2508.19094) · [Code](https://github.com/utiasSTARS/VibES) · [Project page](https://papers.starslab.ca/vibes/)

```bibtex
@inproceedings{polizzi_2025_vibes,
  title     = {VibES: Induced Vibration for Persistent Event-Based Sensing},
  author    = {Polizzi, Vincenzo and Yang, Stephen and Clark, Quentin and
               Kelly, Jonathan and Gilitschenski, Igor and Lindell, David B.},
  booktitle = {International Conference on 3D Vision (3DV)},
  year      = {2025}
}
```

The upstream repository does not state a license, so I have not copied its code or data into this repo. My own scripts are shared for reproducibility.

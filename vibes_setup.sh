#!/usr/bin/env bash
# One-shot VibES setup. Safe to re-run.
# Optional: STORE_SECONDS=20 bash ~/vibes_setup.sh
set -euo pipefail

REPO_DIR="${REPO_DIR:-$HOME/VibES}"
DATASET_DIR="${DATASET_DIR:-$HOME/vibes_dataset}"
RESULTS_DIR="${RESULTS_DIR:-$HOME/vibes_results}"
RECORDING="${RECORDING:-logo_vib}"
TRACKER_X="${TRACKER_X:-557}"
TRACKER_Y="${TRACKER_Y:-242}"
STORE_SECONDS="${STORE_SECONDS:-10}"
IMAGE="vibes-store"

say() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
die() { printf '\n\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

say "0/6 Checking prerequisites"
docker info >/dev/null 2>&1 || {
  docker context use default >/dev/null 2>&1 || true
  docker info >/dev/null 2>&1 || die "Docker is not reachable."
}
command -v git >/dev/null || die "git is not installed."
[ -f "$DATASET_DIR/intrinsics.json" ] || die "Missing $DATASET_DIR/intrinsics.json"
REC_FILE="$DATASET_DIR/$RECORDING.hdf5"
[ -f "$REC_FILE" ] || die "Missing $REC_FILE"
if [ "$(stat -c %s "$REC_FILE")" -lt 1000000 ]; then
  say "$RECORDING.hdf5 is only an LFS pointer, downloading it"
  (cd "$DATASET_DIR" && git lfs pull --include="$RECORDING.hdf5")
fi

say "1/6 Getting the code"
git config --global url."https://github.com/".insteadOf git@github.com:
if [ ! -d "$REPO_DIR/.git" ]; then
  git clone --branch vibes https://github.com/utiasSTARS/VibES.git "$REPO_DIR"
fi
cd "$REPO_DIR"

say "2/6 Fixing submodules (haste + quickgui)"
git submodule sync --recursive >/dev/null 2>&1 || true
if [ ! -d thirdparty/haste/include ]; then
  rm -rf thirdparty/haste
  git submodule update --init thirdparty/haste
fi
QG=thirdparty/haste/thirdparty/quickgui
if [ ! -f "$QG/CMakeLists.txt" ]; then
  rm -rf "$QG"
  git clone --depth 1 https://github.com/ialzugaray/quickgui.git "$QG"
fi
[ -f "$QG/CMakeLists.txt" ] || die "quickgui is still missing."
git -C "$QG" submodule update --init --recursive --depth 1
echo "quickgui OK"

say "3/6 Adding real event saving to demo/compensation.cpp"
python3 - <<'PY'
import sys
p = "demo/compensation.cpp"
s = open(p).read()
if "VIBES_STORE_PATCH" in s:
    print("already patched"); sys.exit(0)
s = s.replace("//#define STORE", "#define STORE", 1)
if "#define STORE" not in s:
    sys.exit("could not enable STORE")
anchor = "#include <metavision/sdk/core/utils/cd_frame_generator.h>"
if anchor not in s:
    sys.exit("include anchor not found")
s = s.replace(anchor, "#include <fstream>\n#include <cstdlib>\n" + anchor, 1)
marker = "        // 3. Visualization Updates"
if marker not in s:
    sys.exit("visualization marker not found")
patch = r'''        // VIBES_STORE_PATCH: save compensated events (t[us], x, y, polarity) as CSV.
#ifdef STORE
        if (NUFFT_ESTIMATION_DONE && !compensated_events.empty()) {
            static std::ofstream store_file(output_images + "compensated_events.csv");
            static const double store_max_s =
                    std::getenv("STORE_SECONDS") ? std::atof(std::getenv("STORE_SECONDS")) : 10.0;
            static bool header_done = false;
            static Metavision::timestamp store_t0 = compensated_events.front().t;
            if (!header_done) {
                store_file << "t_us,x,y,p\n";
                header_done = true;
            }
            for (const auto &e : compensated_events) {
                store_file << (e.t - store_t0) << ',' << e.x << ',' << e.y << ',' << e.p << '\n';
            }
            if (static_cast<double>(compensated_events.back().t - store_t0) / 1e6 >= store_max_s) {
                store_file.flush();
                std::cout << "[STORE] saved " << store_max_s << " s of compensated events. Done." << std::endl;
                std::_Exit(0);
            }
        }
#endif

'''
s = s.replace(marker, patch + marker, 1)
open(p, "w").write(s)
print("patched")
PY

say "4/6 Building the Docker image (first time ~10 min)"
docker build -t "$IMAGE" . || die "docker build failed. Send me the last 30 lines."

say "5/6 Running on $RECORDING (saving $STORE_SECONDS s of compensated events)"
OUT="$RESULTS_DIR/$RECORDING"
mkdir -p "$OUT"
DISPLAY_ARGS=()
if [ -n "${DISPLAY:-}" ] && [ -d /tmp/.X11-unix ]; then
  DISPLAY_ARGS=(-e "DISPLAY=$DISPLAY" -v /tmp/.X11-unix:/tmp/.X11-unix)
fi
docker run --net=host --rm \
  -e STORE_SECONDS="$STORE_SECONDS" \
  "${DISPLAY_ARGS[@]}" \
  -v "$DATASET_DIR":/datasets \
  -v "$RESULTS_DIR":/results \
  "$IMAGE" \
  -c /datasets/intrinsics.json -i "/datasets/$RECORDING.hdf5" \
  -o "/results/$RECORDING/" --tracker-x "$TRACKER_X" --tracker-y "$TRACKER_Y" \
  || true

docker run --rm --entrypoint chown -v "$RESULTS_DIR":/results "$IMAGE" \
  -R "$(id -u):$(id -g)" /results >/dev/null 2>&1 || true

say "6/6 Checking the output"
CSV="$OUT/compensated_events/compensated_events.csv"
if [ -s "$CSV" ]; then
  echo "SUCCESS: $CSV"
  ls -lh "$CSV"
  echo "rows: $(($(wc -l < "$CSV") - 1))"
  head -4 "$CSV"
else
  die "No output file was written. Send me the full output of this script."
fi

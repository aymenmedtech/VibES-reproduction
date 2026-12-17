#!/usr/bin/env bash
set -euo pipefail
cd "$HOME/VibES"

python3 - <<'PY'
import sys
p = "demo/compensation.cpp"
s = open(p).read()
if "VIBES_STORE_PATCH_V2" in s:
    print("patch v2 already applied"); sys.exit(0)
if "VIBES_STORE_PATCH" not in s:
    sys.exit("patch v1 is missing: run bash ~/vibes_setup.sh first")

def rep(old, new, what):
    global s
    if s.count(old) != 1:
        sys.exit("cannot patch (%s): expected 1 match, found %d" % (what, s.count(old)))
    s = s.replace(old, new, 1)

rep("    std::vector<Metavision::EventCD> compensated_events;\n",
    "    std::vector<Metavision::EventCD> compensated_events;\n"
    "    std::vector<std::pair<unsigned short, unsigned short>> raw_xy;  // VIBES_STORE_PATCH_V2\n",
    "declare raw_xy")
rep("        compensated_events.clear();\n",
    "        compensated_events.clear();\n        raw_xy.clear();\n",
    "clear raw_xy")
rep("            event_to_build.p = ev->p;\n",
    "            event_to_build.p = ev->p;\n            raw_xy.emplace_back(x_undistorted, y_undistorted);\n",
    "record raw_xy")
rep('store_file << "t_us,x,y,p\\n";',
    'store_file << "t_us,x_raw,y_raw,x_comp,y_comp,p\\n";',
    "csv header")
rep("            for (const auto &e : compensated_events) {\n"
    "                store_file << (e.t - store_t0) << ',' << e.x << ',' << e.y << ',' << e.p << '\\n';\n"
    "            }\n",
    "            for (size_t i = 0; i < compensated_events.size(); ++i) {\n"
    "                const auto &e = compensated_events[i];\n"
    "                store_file << (e.t - store_t0) << ',' << raw_xy[i].first << ',' << raw_xy[i].second\n"
    "                           << ',' << e.x << ',' << e.y << ',' << e.p << '\\n';\n"
    "            }\n",
    "csv rows")
open(p, "w").write(s)
print("patch v2 applied")
PY

sed -i 's|int visualization_cut_off = width / 2;|int visualization_cut_off = 0;|' demo/compensation.cpp
grep -n "visualization_cut_off = " demo/compensation.cpp

rm -f "$HOME/vibes_results/logo_vib/compensated_events/compensated_events.csv"

STORE_SECONDS="${STORE_SECONDS:-1}" bash "$HOME/vibes_setup.sh"

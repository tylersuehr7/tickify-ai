#!/usr/bin/env python3
"""TAI-011: launch the release spike app N times (launch-to-ready), then autoscroll runs (frames, idle RSS)."""
import json, os, statistics, subprocess, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
BIN = os.path.join(HERE, "app/build/macos/Build/Products/Release/tks_spike_app.app/Contents/MacOS/tks_spike_app")
WS = os.path.join(HERE, "out/v1")

def run(extra, timeout=60):
    env = dict(os.environ, TKS_WORKSPACE=WS, TKS_LAUNCH_EPOCH_MS=str(int(time.time() * 1000)), **extra)
    p = subprocess.run([BIN], env=env, capture_output=True, text=True, timeout=timeout)
    return [json.loads(l[4:]) for l in p.stdout.splitlines() if l.startswith("TKS ")]

launch = int(sys.argv[1]) if len(sys.argv) > 1 else 7
scrolls = int(sys.argv[2]) if len(sys.argv) > 2 else 3
xs = []
for i in range(launch):
    r = run({"TKS_EXIT_ON_READY": "1"})[0]
    xs.append(r["launch_to_ready_ms"])
    print("launch", i + 1, r)
    time.sleep(0.5)
print(f"launch_to_ready: median {statistics.median(xs)} ms, min {min(xs)}, max {max(xs)} (n={len(xs)})")
for i in range(scrolls):
    rs = run({"TKS_AUTOSCROLL": "1"})
    print("scroll", i + 1, json.dumps(rs[-1]))

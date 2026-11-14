#!/usr/bin/env python3
"""TAI-038: cold-process timings of the release tickify on generated workspaces (build/bench/bench-*, made on first run).
usage: tool/bench-cli.py [runs]"""
import os, statistics, subprocess, sys, time
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EXE = os.path.join(ROOT, "build", "tickify")
RUNS = int(sys.argv[1]) if len(sys.argv) > 1 else 20
def generated(name, issues):
    """The generated workspace build/bench/<name> (tool/gen_vault.dart, seed 1), made on first use."""
    w = os.path.join(ROOT, "build", "bench", name)
    if not os.path.isdir(w):
        subprocess.run(["dart", "run", os.path.join(ROOT, "tool", "gen_vault.dart"), "--issues", str(issues), "--seed", "1",
                        "--out", w], check=True)
    return w

W1000 = generated("bench-1000", 1000); W2500 = generated("bench-2500", 2500)
def timed(args, ws):
    t = time.perf_counter(); r = subprocess.run([EXE, *args, "--workspace", ws, "--as", "Tyler"], capture_output=True, text=True)
    dt = (time.perf_counter() - t) * 1000
    assert r.returncode == 0, (args, r.stdout, r.stderr)
    return dt
def bench(name, args, ws, alt=None):
    for _ in range(3): timed(alt[0] if alt else args, ws)
    xs = sorted(timed(alt[k % 2] if alt else args, ws) for k in range(RUNS))
    print(f"{name}: median {statistics.median(xs):.1f} ms, p95 {xs[int(round(0.95*(len(xs)-1)))]:.1f} ms, min {xs[0]:.1f}, max {xs[-1]:.1f} (n={RUNS})")
bench("set (1,000-issue workspace)", None, W1000, alt=[["set", "ALP-350", "status", "Todo"], ["set", "ALP-350", "status", "Backlog"]])
bench("next (1,000-issue project)", ["next", "--project", "P-ALP-001"], W2500)
bench("show (1,000-issue workspace)", ["show", "ALP-350"], W1000)
bench("list --project (1,000-issue workspace)", ["list", "--project", "P-ALP-001"], W1000)

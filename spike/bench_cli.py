#!/usr/bin/env python3
"""TAI-009: time cold `tks` processes. Each run is a fresh process (fork+exec+AOT startup+work)."""
import statistics, subprocess, sys, time, os

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "out")
TKS = os.path.join(OUT, "bin", "tks")
RUNS = 20

def timed(args):
    t = time.perf_counter()
    r = subprocess.run([TKS, *args], capture_output=True, text=True)
    dt = (time.perf_counter() - t) * 1000
    assert r.returncode == 0, r.stderr
    return dt, r.stdout.strip()

def report(name, xs):
    xs = sorted(xs)
    p95 = xs[int(round(0.95 * (len(xs) - 1)))]
    print(f"{name}: median {statistics.median(xs):.1f} ms, p95 {p95:.1f} ms, min {xs[0]:.1f}, max {xs[-1]:.1f} (n={len(xs)})")

ws1000 = os.path.join(OUT, "bench-1000")
ws2500 = os.path.join(OUT, "bench-2500")
for _ in range(3):  # warm the page cache and the binary; we measure process cost, not disk
    timed(["set", "ALP-350", "status", "Todo", "--workspace", ws1000])
sets = [timed(["set", "ALP-350", "status", ["Todo", "In Progress"][k % 2], "--workspace", ws1000])[0] for k in range(RUNS)]
report("set (1,000-issue workspace)", sets)
for _ in range(3):
    timed(["next", "Alpha/Projects/P-ALP-001 Core", "--workspace", ws2500])
nexts = []
for _ in range(RUNS):
    dt, out = timed(["next", "Alpha/Projects/P-ALP-001 Core", "--workspace", ws2500])
    nexts.append(dt)
report(f"next (1,000-issue project, answer {out})", nexts)
t = time.perf_counter(); subprocess.run(["/usr/bin/true"]); base = (time.perf_counter() - t) * 1000
print(f"baseline: spawning /usr/bin/true from this harness = {base:.1f} ms")

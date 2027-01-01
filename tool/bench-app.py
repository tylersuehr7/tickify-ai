#!/usr/bin/env python3
"""The app's performance budgets, measured on the release app and the 1,000-issue workspace (build/bench/v1, made on first run).

usage: tool/bench-app.py [--no-build] [runs]

Works on a temporary copy of the workspace and a temporary support folder (cache, prefs), so neither the generated
workspace nor the app's real preferences change. Needs a logged-in GUI session (the app opens a window) and the
release `tickify` on PATH (tool/install-cli) for the live-reload runs.

  cold open    no cache: list, read, parse every note, build the workspace (TICKIFY_BENCH=1, cache deleted first)
  warm open    the same with the cache from the previous run
  live reload  `tickify set` in a child process -> the controller shows the new status (TICKIFY_BENCH=watch);
               app side = visible - cli (the CLI's own process time has its own budget, tool/bench-cli.py)
  scrolling    3 s down, 3 s up, a 0.9 s fling over P-ALP-001 (400 rows); frames over the display's budget
               (TICKIFY_BENCH=scroll); the refresh rate is whatever display the window opens on
  idle memory  physical footprint (Activity Monitor's Memory column, from `footprint`), sampled 10, 20, 30, 45, 60 and
               90 s after the app has settled (the shell showing P-ALP-001, the watcher running, search indexed and lint
               done; TICKIFY_BENCH=idle). The open's garbage is collected over the first minute, so each run reports
               its settled value (90 s) and its peak. "first launch": no cache, so the first full index and lint ran;
               "relaunch": the everyday case. RSS (last sample) is shown too, but on macOS it also counts shared
               framework pages.
"""
import json, os, re, shutil, statistics, subprocess, sys, tempfile, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP = os.path.join(ROOT, "tickify_app")
EXE = os.path.join(APP, "build/macos/Build/Products/Release/TickifyAI.app/Contents/MacOS/TickifyAI")
WS = os.path.join(ROOT, "build", "bench", "v1")
args = [a for a in sys.argv[1:] if not a.startswith("--")]
RUNS = int(args[0]) if args else 10
PROJECT, ISSUE = "P-ALP-001", "ALP-350"


def median(xs):
    return statistics.median(xs)


def p95(xs):
    xs = sorted(xs)
    return xs[int(round(0.95 * (len(xs) - 1)))]


def run(env, ws, support, timeout=120):
    e = dict(os.environ, TICKIFY_OPEN=ws, TICKIFY_SUPPORT_DIR=support, **env)
    r = subprocess.run([EXE], env=e, capture_output=True, text=True, timeout=timeout)
    out = [json.loads(l[4:]) for l in r.stdout.splitlines() if l.startswith("TKS ")]
    if r.returncode != 0 or not out or any("error" in o for o in out):
        sys.exit(f"app failed ({r.returncode}) in {env}: {r.stdout[-2000:]}{r.stderr[-2000:]}")
    return out


SAMPLES = (10, 20, 30, 45, 60, 90)


def footprint_mb(pid):
    fp = subprocess.run(["footprint", str(pid)], capture_output=True, text=True).stdout
    m = re.search(r"Footprint: ([\d.]+) (KB|MB|GB)", fp)
    return float(m[1]) * {"KB": 1 / 1024, "MB": 1, "GB": 1024}[m[2]]


def idle(ws, support):
    e = dict(os.environ, TICKIFY_OPEN=ws, TICKIFY_SUPPORT_DIR=support, TICKIFY_BENCH="idle", TICKIFY_BENCH_PROJECT=PROJECT)
    p = subprocess.Popen([EXE], env=e, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    try:
        for line in p.stdout:
            if line.startswith("TKS "):
                info = json.loads(line[4:])
                break
        else:
            sys.exit("idle: the app ended before settling")
        start, samples = time.monotonic(), []
        for t in SAMPLES:
            time.sleep(max(0, start + t - time.monotonic()))
            samples.append(footprint_mb(p.pid))
        rss = int(subprocess.run(["ps", "-o", "rss=", "-p", str(p.pid)], capture_output=True, text=True).stdout) / 1024
        return dict(info, samples=samples, rss_mb=rss)
    finally:
        p.kill()
        p.wait()


def main():
    if not os.path.isdir(WS):
        subprocess.run(["dart", "run", os.path.join(ROOT, "tool", "gen_vault.dart"), "--issues", "1000", "--seed", "1",
                        "--out", WS], check=True)
    if "--no-build" not in sys.argv:
        subprocess.run(["flutter", "build", "macos", "--release"], cwd=APP, check=True, capture_output=True)
    if not shutil.which("tickify"):
        sys.exit("tickify is not on PATH: run tool/install-cli")
    tmp = tempfile.mkdtemp(prefix="tks_bench_app_")
    try:
        ws = os.path.join(tmp, "ws")
        shutil.copytree(WS, ws)
        support = os.path.join(tmp, "support")
        results = {}

        cold = []
        for _ in range(RUNS):
            shutil.rmtree(support, ignore_errors=True)
            cold.append(run({"TICKIFY_BENCH": "1"}, ws, support)[0])
        results["cold"] = [c["open_ms"] for c in cold]
        assert all(c["cached"] == 0 for c in cold), "cold runs must parse everything"
        issues = cold[0]["issues"]

        run({"TICKIFY_BENCH": "1"}, ws, support)  # fill the cache
        warm = [run({"TICKIFY_BENCH": "1"}, ws, support)[0] for _ in range(RUNS)]
        assert all(w["parsed"] == 0 for w in warm), "warm runs must come from the cache"
        results["warm"] = [w["open_ms"] for w in warm]

        reload = []
        for _ in range(2):
            reload += run({"TICKIFY_BENCH": "watch", "TICKIFY_BENCH_ISSUE": ISSUE}, ws, support)
        results["reload_app"] = [r["visible_ms"] - r["cli_ms"] for r in reload]
        results["reload_total"] = [r["visible_ms"] for r in reload]

        scroll = [run({"TICKIFY_BENCH": "scroll", "TICKIFY_BENCH_PROJECT": PROJECT}, ws, support)[0] for _ in range(3)]
        first, relaunch = [], []
        for _ in range(2):
            shutil.rmtree(support, ignore_errors=True)
            first.append(idle(ws, support))
            relaunch.append(idle(ws, support))

        print(f"workspace: build/bench/v1, {issues} issues; release build; {RUNS} runs per open measurement")
        print(f"cold open:   median {median(results['cold']):.1f} ms, p95 {p95(results['cold']):.1f}, max {max(results['cold']):.1f} (budget < 300)")
        print(f"warm open:   median {median(results['warm']):.1f} ms, p95 {p95(results['warm']):.1f}, max {max(results['warm']):.1f} (budget < 100)")
        print(f"live reload: app side median {median(results['reload_app']):.1f} ms, max {max(results['reload_app']):.1f} (budget < 200); "
              f"with the tickify process median {median(results['reload_total']):.1f}, max {max(results['reload_total']):.1f} (n={len(reload)})")
        for k, s in enumerate(scroll):
            print(f"scroll run {k + 1}: {s['refresh_hz']:.0f} Hz display, {s['frames']} frames, {s['over_budget']} over the display budget, "
                  f"{s['over_8_33ms']} over 8.33 ms (120 Hz); build p99 {s['build_ms']['p99']:.2f} max {s['build_ms']['max']:.2f}, "
                  f"raster p99 {s['raster_ms']['p99']:.2f} max {s['raster_ms']['max']:.2f} ms")
        for name, runs in (("first launch", first), ("relaunch", relaunch)):
            for i in runs:
                s = i["samples"]
                print(f"idle, {name}: footprint settled {s[-1]:.0f} MB, peak {max(s):.0f} (budget < 150; samples "
                      f"{' '.join(f'{t}s:{v:.0f}' for t, v in zip(SAMPLES, s))}); RSS {i['rss_mb']:.0f} MB; "
                      f"settled {i['settled_ms']} ms after launch (open + search index + lint); {i['problems']} problems")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


main()

# M0 validation spike — report (TAI-016)

**Verdict: GO on Flutter + Dart (AOT).** Every PRD performance budget that could be measured passed; the two that need
a person (120 Hz on the ProMotion panel, Japanese IME) were verified by Tyler on 2026-11-07. Machine: Apple M1 Max,
macOS 26.6.2, Flutter 3.47.2 / Dart 3.13.2, release (AOT) builds. Workspace: `gen_vault.dart --issues 1000 --seed 1`
(1,030 files, 4.0 MB) unless noted.

| Exit criterion (M0) | Budget | Measured | How | Result |
| --- | --- | --- | --- | --- |
| Deterministic 1,000-issue workspace (TAI-008) | identical bytes per seed | `diff -r` empty; opens in Obsidian, boards list issues | two runs, seed 1; Tyler checked Obsidian | pass |
| CLI `set`, cold process (TAI-009) | < 50 ms | median 19.1 ms, p95 22.8 ms | 20 fresh processes after 3 warm-ups (`bench_cli.py`) | pass |
| CLI `next` on a 1,000-issue project (TAI-009) | < 100 ms | median 52.8 ms, p95 55.8 ms | same harness, 2,500-issue workspace (P-ALP-001 = 1,000) | pass |
| Index 1,000 issues, cold (TAI-010) | < 300 ms | median 99.1 ms (97.5–100.7) | `bench_load` AOT, in `Isolate.run`, 7 runs | pass |
| Index 1,000 issues, warm (TAI-010) | < 100 ms | median 23.4 ms (22.7–23.9) | SQLite parse cache keyed by path/mtime/size | pass |
| App launch to interactive (TAI-011) | < 500 ms | median 373–391 ms (first launch of a fresh build 703–954) | `bench_app.py`, spawn → first frame with the list | pass |
| 1,000-row list scrolling (TAI-011) | 120 Hz, no dropped frames | 0 frames over budget at 60 Hz (BenQ); verified smooth at 120 Hz by Tyler | `FrameTiming` autoscroll; build p99 10–13 ms at 60 Hz scroll speed | pass (120 Hz numbers not recorded) |
| Idle memory (TAI-011) | < 150 MB | 137.4–149.0 MB | `ProcessInfo.currentRss` 3 s after scrolling | pass, thin margin |
| Typing in a live-styled 500-line issue (TAI-012) | < 16 ms per keystroke | work ~9.4 ms p50 / ~10.2 ms p95; next frame every keystroke | 98 keystrokes, `FrameTiming`; round trip byte-identical | pass |
| Japanese IME (TAI-012) | works | composing underline, candidates, commit | Tyler, by hand | pass |
| Linux arm64/x64 CLI (TAI-013) | builds and runs | both build (6.5 / 6.6 MB, glibc); container run skipped (Docker not running) | `dart compile exe --target-os=linux` | pass (run unverified) |
| Second window (TAI-014) | verdict | opens in 39–49 ms, syncs in one frame, +26–35 MB per window | `desktop_multi_window` 0.3.1 | keep multi-window P2 |

## Budgets that need watching

- **Idle memory** (137–149 MB of 150 MB): the real app adds state; M4 measures it on every build.
- **Row build cost at 120 Hz** (build p99 10–13 ms at 60 Hz scroll speed, ~4 rows per frame at 120 Hz): fine as
  verified, but the M4 widget set should keep rows cheap (fewer `Text`s, cached strings).
- **Whole-body relayout per keystroke** (8.8 ms for 500 lines): the P1 editor must restyle per block.

## Findings that changed the design

- Templates are schema, not notes (FORMAT.md F-9).
- Multi-window stays P2 (separate engines, no shared state, memory).
- Linux CLI needs a glibc image for remote agents.

`spike/` stays in the repo as the benchmark source for M3/M4 comparisons; it is excluded from analysis and builds.

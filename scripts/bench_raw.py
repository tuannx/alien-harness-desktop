#!/usr/bin/env python3
"""bench_raw.py -- Traceable local raw-run benchmark harness (H4 discipline).

Executes real local CLI and native app smoke commands under `/usr/bin/time -l`,
records wall time (ms), peak RSS (MiB), and binary sizes across configurable
iterations, and writes traceable raw JSON files to:
  - benchmarks/raw/run_<sha>_<ts>.json
  - benchmarks/raw/latest.json

Every offline/stub/CLI smoke entry is explicitly tagged with:
  "evidence_kind": "measured_local"
  "not_a_real_model_run": true

Use `--verify-only` to validate existing raw JSON files without re-running.
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import platform
import statistics
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = ROOT / "benchmarks" / "raw"
DEFAULT_HARNESS = os.environ.get(
    "HARNESS_BIN",
    "/Users/tonynguyen/.gemini/antigravity/scratch/alienlang/alien-harness/build/alien-harness",
)


def git_short_sha() -> str:
    r = subprocess.run(
        ["git", "-C", str(ROOT), "rev-parse", "--short=10", "HEAD"],
        text=True,
        capture_output=True,
        check=False,
    )
    return r.stdout.strip() if r.returncode == 0 and r.stdout.strip() else "unknown"


def parse_peak_rss_bytes(stderr_text: str) -> int:
    for line in stderr_text.splitlines():
        if "maximum resident set size" in line:
            parts = line.strip().split()
            if parts and parts[0].isdigit():
                return int(parts[0])
    return 0


def run_timed(cmd: list[str]) -> dict:
    t0 = time.perf_counter()
    proc = subprocess.run(
        ["/usr/bin/time", "-l", *cmd],
        cwd=str(ROOT),
        text=True,
        capture_output=True,
        check=False,
    )
    wall_ms = round((time.perf_counter() - t0) * 1000.0, 2)
    rss_bytes = parse_peak_rss_bytes(proc.stderr)
    return {
        "rc": proc.returncode,
        "wall_ms": wall_ms,
        "peak_rss_bytes": rss_bytes,
        "peak_rss_mib": round(rss_bytes / (1024 * 1024), 3),
    }


def summarize_samples(samples: list[dict]) -> dict:
    walls = [s["wall_ms"] for s in samples]
    rsses = [s["peak_rss_mib"] for s in samples]
    all_ok = all(s["rc"] == 0 for s in samples)
    return {
        "runs": len(samples),
        "all_ok": all_ok,
        "wall_ms_median": round(statistics.median(walls), 2),
        "wall_ms_min": round(min(walls), 2),
        "wall_ms_max": round(max(walls), 2),
        "peak_rss_mib_median": round(statistics.median(rsses), 3),
        "peak_rss_mib_max": round(max(rsses), 3),
    }


def verify_raw_payload(path: Path) -> list[str]:
    errors: list[str] = []
    if not path.exists():
        return [f"missing raw benchmark file: {path}"]
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:
        return [f"invalid JSON in {path}: {exc}"]

    if data.get("evidence_kind") != "measured_local":
        errors.append("evidence_kind must be 'measured_local'")
    if data.get("not_a_real_model_run") is not True:
        errors.append("not_a_real_model_run must be true for local smoke harness")
    if not data.get("git_sha"):
        errors.append("missing git_sha")
    if not data.get("timestamp_utc"):
        errors.append("missing timestamp_utc")

    binaries = data.get("binaries", {})
    if not isinstance(binaries, dict) or not binaries:
        errors.append("missing binaries size map")
    else:
        for name, info in binaries.items():
            if not isinstance(info, dict) or info.get("bytes", 0) <= 0:
                errors.append(f"invalid binary size for {name}")

    benchmarks = data.get("benchmarks", {})
    if not isinstance(benchmarks, dict) or not benchmarks:
        errors.append("missing benchmarks map")
    else:
        for name, entry in benchmarks.items():
            if entry.get("evidence_kind") != "measured_local":
                errors.append(f"{name}: missing evidence_kind=measured_local")
            if entry.get("not_a_real_model_run") is not True:
                errors.append(f"{name}: missing not_a_real_model_run=true")
            samples = entry.get("samples", [])
            if not samples:
                errors.append(f"{name}: no samples recorded")
            summary = entry.get("summary", {})
            if not summary.get("all_ok"):
                errors.append(f"{name}: one or more runs exited non-zero")
            if summary.get("wall_ms_median", 0) <= 0:
                errors.append(f"{name}: wall_ms_median must be > 0")
            if summary.get("peak_rss_mib_max", 0) <= 0:
                errors.append(f"{name}: peak_rss_mib_max must be > 0")
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description="Local raw-run benchmark harness")
    parser.add_argument("--runs", type=int, default=3, help="Iterations per benchmark command (default: 3)")
    parser.add_argument("--harness", default=DEFAULT_HARNESS, help="Path to alien-harness binary")
    parser.add_argument("--verify-only", action="store_true", help="Validate benchmarks/raw/latest.json only")
    args = parser.parse_args()

    latest_path = RAW_DIR / "latest.json"
    if args.verify_only:
        errs = verify_raw_payload(latest_path)
        if errs:
            for e in errs:
                print(f"[FAIL] bench_raw verify: {e}", file=sys.stderr)
            return 1
        print(f"[PASS] bench_raw verify: {latest_path}")
        return 0

    if args.runs < 1:
        print("[FAIL] --runs must be >= 1", file=sys.stderr)
        return 1

    cli = ROOT / "build/alien-harness-desktop"
    ambc = ROOT / "build/ade_touch_ui.ambc"
    swift_bin = ROOT / "macos/AlienHarnessADE/.build/release/AlienHarnessADE"
    harness_bin = Path(args.harness)

    for p in (cli, ambc, swift_bin, harness_bin):
        if not p.exists():
            print(f"[FAIL] missing required artifact: {p}", file=sys.stderr)
            return 1

    commands: dict[str, list[str]] = {
        "cli_check_spec": [str(cli), "--check-spec"],
        "cli_kernel_smoke": [str(cli), "--kernel-smoke"],
        "cli_bench_kernel": [str(cli), "--bench"],
        "cli_rpc_smoke": [str(cli), "--rpc-smoke", "--harness", str(harness_bin), "--workspace", str(ROOT)],
        "cli_acp_smoke": [str(cli), "--acp-smoke", "--harness", str(harness_bin), "--workspace", str(ROOT)],
        "swift_smoke_rpc": [str(swift_bin), "--smoke-rpc", "--harness", str(harness_bin), "--workspace", str(ROOT)],
        "swift_smoke_protocols": [str(swift_bin), "--smoke-protocols", "--harness", str(harness_bin), "--workspace", str(ROOT)],
    }

    now = dt.datetime.now(dt.timezone.utc)
    ts_iso = now.strftime("%Y-%m-%dT%H:%M:%SZ")
    ts_file = now.strftime("%Y%m%dT%H%M%SZ")
    sha = git_short_sha()

    binaries = {
        "alien-harness-desktop": {"path": str(cli.relative_to(ROOT)), "bytes": cli.stat().st_size},
        "ade_touch_ui.ambc": {"path": str(ambc.relative_to(ROOT)), "bytes": ambc.stat().st_size},
        "AlienHarnessADE": {"path": str(swift_bin.relative_to(ROOT)), "bytes": swift_bin.stat().st_size},
    }

    results: dict[str, dict] = {}
    for name, cmd in commands.items():
        samples = [run_timed(cmd) for _ in range(args.runs)]
        summary = summarize_samples(samples)
        results[name] = {
            "command": cmd,
            "evidence_kind": "measured_local",
            "not_a_real_model_run": True,
            "samples": samples,
            "summary": summary,
        }
        status = "PASS" if summary["all_ok"] else "FAIL"
        print(
            f"[{status}] {name:24s} median={summary['wall_ms_median']:7.2f} ms "
            f"(min={summary['wall_ms_min']:.2f}, max={summary['wall_ms_max']:.2f}) "
            f"| peak_rss={summary['peak_rss_mib_median']:6.2f} MiB"
        )

    payload = {
        "schema_version": "1.0",
        "evidence_kind": "measured_local",
        "not_a_real_model_run": True,
        "git_sha": sha,
        "timestamp_utc": ts_iso,
        "runs_per_command": args.runs,
        "platform": {
            "system": platform.system(),
            "release": platform.release(),
            "machine": platform.machine(),
            "python": platform.python_version(),
        },
        "binaries": binaries,
        "benchmarks": results,
    }

    RAW_DIR.mkdir(parents=True, exist_ok=True)
    run_path = RAW_DIR / f"run_{sha}_{ts_file}.json"
    encoded = json.dumps(payload, indent=2, sort_keys=True) + "\n"
    run_path.write_text(encoded, encoding="utf-8")
    latest_path.write_text(encoded, encoding="utf-8")

    errs = verify_raw_payload(latest_path)
    if errs:
        for e in errs:
            print(f"[FAIL] bench_raw verify: {e}", file=sys.stderr)
        return 1

    print(f"[PASS] wrote raw benchmark run: {run_path.relative_to(ROOT)}")
    print(f"[PASS] updated latest pointer:  {latest_path.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

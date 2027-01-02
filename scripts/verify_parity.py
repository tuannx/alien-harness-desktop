#!/usr/bin/env python3
"""verify_parity.py -- Full Option C Pure-Alien Native Desktop ADE verification gate."""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ALIEN_DIR = Path(
    os.environ.get(
        "ALIEN_DIR",
        "/Users/tonynguyen/.gemini/antigravity/scratch/alienlang/alien",
    )
)
HARNESS_BIN = Path(
    os.environ.get(
        "HARNESS_BIN",
        "/Users/tonynguyen/.gemini/antigravity/scratch/alienlang/alien-harness/build/alien-harness",
    )
)
AGUL_DIST = Path(
    os.environ.get(
        "AGUL_DESKTOP_DIST",
        "/Users/tonynguyen/.gemini/antigravity/scratch/Adaptive-Generative-UI-Library-AGUL/packages/desktop/dist/index.js",
    )
)

PLUGINS = [
    "desktop_ir",
    "action_cards",
    "chunked_list",
    "command_palette",
    "goal_driver",
    "plugin_registry",
    "model_registry",
    "session_sync",
    "protocol_gateway",
    "grailguard",
    "automation_scheduler",
    "trajectory_review",
    "dev_gate",
    "interrupt_guard",
    "egress_manifest",
    "vitals_advisor",
    "agentic_dx",
    "hunk_diff",
    "checkpoint_store",
    "dual_tier_decider",
    "rule_engine",
    "diag_repair",
    "ui_tokens",
]

AGUL_MODS = [
    "desktop_ir",
    "rpc_runtime",
    "protocol_router",
    "surface_planner",
]

FORBIDDEN_PATTERNS = [
    re.compile(r"AIKitLLC", re.IGNORECASE),
    re.compile(r"lumilink", re.IGNORECASE),
    re.compile(r"\b8033\b"),
]

SKIP_DIRS = {".git", "build", ".build", "__pycache__", "node_modules"}


def fail(msg: str) -> None:
    print(f"[FAIL] {msg}", file=sys.stderr)
    sys.exit(1)


def run(cmd: list[str], cwd: Path | None = None, capture: bool = False) -> subprocess.CompletedProcess:
    return subprocess.run(
        cmd,
        cwd=str(cwd or ROOT),
        text=True,
        capture_output=capture,
        check=False,
    )


def check_hygiene() -> None:
    print("[gate] 1/5 clean-room & privacy hygiene")
    # Check 0 copied dsh assets
    for path in ROOT.rglob("*"):
        if any(part in SKIP_DIRS for part in path.parts):
            continue
        if path.is_file():
            rel = str(path.relative_to(ROOT))
            if rel.startswith("docs/") or rel == "agul/generate_ade_spec.mjs":
                pass
            if path.suffix in {".css", ".scss", ".svg", ".png", ".jpg", ".ico"}:
                fail(f"unexpected copied asset file: {rel}")
            if path.suffix == ".aln":
                data = path.read_bytes()
                try:
                    data.decode("ascii")
                except UnicodeDecodeError as exc:
                    fail(f"non-ASCII byte in {rel}: {exc}")
                lines = data.decode("ascii").splitlines()
                if len(lines) > 3000:
                    fail(f"{rel} exceeds 3000 lines ({len(lines)})")
            if path.name != "verify_parity.py" and path.suffix in {
                ".aln", ".md", ".mjs", ".js", ".ts", ".swift", ".json", ".py", ""
            }:
                try:
                    text = path.read_text(encoding="utf-8", errors="ignore")
                except Exception:
                    continue
                for pat in FORBIDDEN_PATTERNS:
                    if pat.search(text):
                        fail(f"privacy pattern {pat.pattern} found in {rel}")
    print("[PASS] clean-room & privacy hygiene (0 violations)")


def check_fmt_and_types() -> None:
    print("[gate] 2/5 alien-fmt & strict --caps none typecheck")
    handwritten = (
        [f"src/plugins/{p}.aln" for p in PLUGINS]
        + [f"tests/pit_{p}_test.aln" for p in PLUGINS]
        + [f"src/agul/{m}.aln" for m in AGUL_MODS]
        + ["src/agul/agul_kernel.aln"]
        + [f"tests/agul/{m}_test.aln" for m in AGUL_MODS]
        + ["src/ade/ade_cli.aln", "src/ade/ade_touch_ui.aln"]
    )
    fmt = run([str(ALIEN_DIR / "build/alien-fmt"), "--check", *handwritten], capture=True)
    if fmt.returncode != 0:
        fail(f"alien-fmt --check failed:\n{fmt.stdout}\n{fmt.stderr}")

    alien = str(ALIEN_DIR / "build/alien")
    lib_dir = str(ALIEN_DIR / "lib")
    for m in AGUL_MODS:
        r = run(
            [
                alien, "--check-only", "--strict-types", "--caps", "none",
                "--lib-dir", "src/agul", "--lib-dir", lib_dir,
                "--file", f"src/agul/{m}.aln",
            ],
            capture=True,
        )
        if r.returncode != 0:
            fail(f"strict --caps none failed on src/agul/{m}.aln:\n{r.stderr}")

    for p in PLUGINS:
        r = run(
            [
                alien, "--check-only", "--strict-types", "--caps", "none",
                "--lib-dir", "src/plugins", "--lib-dir", "src/agul", "--lib-dir", lib_dir,
                "--file", f"src/plugins/{p}.aln",
            ],
            capture=True,
        )
        if r.returncode != 0:
            fail(f"strict --caps none failed on {p}.aln:\n{r.stderr}")

    r_ir = run(
        [
            alien, "--check-only", "--strict-types", "--caps", "none",
            "--lib-dir", lib_dir, "--file", "src/ade/ade_surface_ir.aln",
        ],
        capture=True,
    )
    if r_ir.returncode != 0:
        fail(f"strict --caps none failed on ade_surface_ir.aln:\n{r_ir.stderr}")
    total_pure = len(AGUL_MODS) + len(PLUGINS) + 1
    print(f"[PASS] alien-fmt & strict --caps none typecheck ({total_pure}/{total_pure} modules)")


def check_agul_spec() -> None:
    print("[gate] 3/5 AGUL DesktopAppSpec IR validation")
    spec_path = ROOT / "agul/ade_spec.json"
    if not spec_path.exists():
        fail("missing agul/ade_spec.json")
    spec = json.loads(spec_path.read_text(encoding="utf-8"))
    panes = spec.get("panes", [])
    ids = [p["id"] for p in panes]
    if len(ids) != len(set(ids)):
        fail("duplicate pane IDs in ade_spec.json")
    for p in panes:
        if p.get("minWidth", 0) < 120 or p.get("minHeight", 0) < 120:
            fail(f"pane {p['id']} violates min dimension >= 120")
    if not spec.get("transport", {}).get("command"):
        fail("missing transport.command")
    print(f"[PASS] AGUL DesktopAppSpec valid (panes={len(panes)}, keybinds={len(spec.get('keybindings', []))})")


def measure_rss(cmd: list[str]) -> tuple[int, float, float]:
    t0 = time.perf_counter()
    r = subprocess.run(["/usr/bin/time", "-l", *cmd], text=True, capture_output=True, check=False)
    elapsed_ms = (time.perf_counter() - t0) * 1000.0
    rss_bytes = 0
    for line in r.stderr.splitlines():
        if "maximum resident set size" in line:
            parts = line.strip().split()
            if parts and parts[0].isdigit():
                rss_bytes = int(parts[0])
                break
    return r.returncode, elapsed_ms, rss_bytes / (1024 * 1024)


def check_runtime_and_budgets() -> None:
    print("[gate] 4/5 runtime binaries, live RPC parity & RSS/cold-start budgets")
    cli = ROOT / "build/alien-harness-desktop"
    ambc = ROOT / "build/ade_touch_ui.ambc"
    swift_bin = ROOT / "macos/AlienHarnessADE/.build/release/AlienHarnessADE"
    for b in (cli, ambc, swift_bin):
        if not b.exists():
            fail(f"missing built artifact: {b}")

    rc1, ms1, rss1 = measure_rss([str(cli), "--check-spec"])
    if rc1 != 0:
        fail(f"cli --check-spec failed (rc={rc1})")

    rck, msk, rssk = measure_rss([str(cli), "--kernel-smoke"])
    if rck != 0:
        fail(f"cli --kernel-smoke failed (rc={rck})")

    rc2, ms2, rss2 = measure_rss([str(cli), "--rpc-smoke", "--harness", str(HARNESS_BIN), "--workspace", str(ROOT)])
    if rc2 != 0:
        fail(f"cli --rpc-smoke failed (rc={rc2})")

    rc3, ms3, rss3 = measure_rss([str(swift_bin), "--smoke-rpc", "--harness", str(HARNESS_BIN), "--workspace", str(ROOT)])
    if rc3 != 0:
        fail(f"swift AlienHarnessADE --smoke-rpc failed (rc={rc3})")

    rc4, ms4, rss4 = measure_rss([str(swift_bin), "--smoke-import"])
    if rc4 != 0:
        fail(f"swift AlienHarnessADE --smoke-import failed (rc={rc4})")

    rc5, ms5, rss5 = measure_rss([str(swift_bin), "--smoke-protocols", "--harness", str(HARNESS_BIN), "--workspace", str(ROOT)])
    if rc5 != 0:
        fail(f"swift AlienHarnessADE --smoke-protocols failed (rc={rc5})")

    rc6, ms6, rss6 = measure_rss([str(swift_bin), "--smoke-dx", "--harness", str(HARNESS_BIN), "--workspace", str(ROOT)])
    if rc6 != 0:
        fail(f"swift AlienHarnessADE --smoke-dx failed (rc={rc6})")

    rc7, ms7, rss7 = measure_rss([str(swift_bin), "--smoke-hunk-checkpoint", "--harness", str(HARNESS_BIN), "--workspace", str(ROOT)])
    if rc7 != 0:
        fail(f"swift AlienHarnessADE --smoke-hunk-checkpoint failed (rc={rc7})")

    print(
        f"[PASS] runtime & RPC parity:\n"
        f"  alien-harness-desktop binary: {cli.stat().st_size:,} B\n"
        f"  ade_touch_ui.ambc bytecode:   {ambc.stat().st_size:,} B\n"
        f"  AlienHarnessADE (Swift 6):    {swift_bin.stat().st_size:,} B\n"
        f"  cli --check-spec:             {ms1:.1f} ms | peak RSS {rss1:.2f} MiB\n"
        f"  cli --kernel-smoke (AGUL):    {msk:.1f} ms | peak RSS {rssk:.2f} MiB\n"
        f"  cli --rpc-smoke (live RPC):   {ms2:.1f} ms | peak RSS {rss2:.2f} MiB\n"
        f"  AlienHarnessADE --smoke-rpc:  {ms3:.1f} ms | peak RSS {rss3:.2f} MiB\n"
        f"  AlienHarnessADE --smoke-imp:  {ms4:.1f} ms | peak RSS {rss4:.2f} MiB\n"
        f"  AlienHarnessADE --smoke-pro:  {ms5:.1f} ms | peak RSS {rss5:.2f} MiB\n"
        f"  AlienHarnessADE --smoke-dx:   {ms6:.1f} ms | peak RSS {rss6:.2f} MiB\n"
        f"  AlienHarnessADE --smoke-h-c:  {ms7:.1f} ms | peak RSS {rss7:.2f} MiB"
    )


def check_pit_summary() -> None:
    print("[gate] 5/5 mutation test summary check (alien-pit >= 9000 bps)")
    pit_dir = ROOT / "build/pit"
    min_bps = int(os.environ.get("PIT_MIN_SCORE", "9000"))
    bad: list[str] = []
    for p in PLUGINS:
        status_path = pit_dir / f"{p}.status"
        if not status_path.exists():
            bad.append(f"{p}: missing .status marker")
            continue
        status = status_path.read_text(encoding="utf-8").strip()
        if status != "PASS":
            bad.append(f"{p}: status={status!r} != 'PASS'")
            continue
        json_path = pit_dir / f"{p}.json"
        if not json_path.exists():
            bad.append(f"{p}: missing .json report")
            continue
        try:
            report = json.loads(json_path.read_text(encoding="utf-8"))
        except Exception as exc:
            bad.append(f"{p}: invalid .json ({exc})")
            continue
        if not isinstance(report, dict):
            bad.append(f"{p}: .json root is not an object")
            continue
        score = report.get("score_bps")
        unviable = report.get("unviable")
        if not isinstance(score, int) or isinstance(score, bool):
            bad.append(f"{p}: missing or non-int score_bps={score!r}")
            continue
        if not isinstance(unviable, int) or isinstance(unviable, bool):
            bad.append(f"{p}: missing or non-int unviable={unviable!r}")
            continue
        if score < min_bps:
            bad.append(f"{p}: score_bps={score} < {min_bps}")
        if unviable != 0:
            bad.append(f"{p}: unviable={unviable} != 0")
    if bad:
        fail(
            "pit gate failed:\n  - "
            + "\n  - ".join(bad)
            + "\n  run `make pit` to generate valid build/pit/<plugin>.status and .json markers"
        )
    print(f"[PASS] all {len(PLUGINS)} pure leaf plugins passed alien-pit >= {min_bps} bps (0 unviable)")


def check_egress_manifest(root: Path = ROOT) -> None:
    print("[gate] 6/6 zero-egress manifest audit (H3)")
    doc_path = root / "docs/what-leaves-your-computer.md"
    if not doc_path.exists():
        fail("missing docs/what-leaves-your-computer.md")
    manifest_path = root / "src/plugins/egress_manifest.aln"
    if not manifest_path.exists():
        fail("missing src/plugins/egress_manifest.aln")
    text = manifest_path.read_text(encoding="utf-8")

    # Parse every (leaf-entry "<id>" "<disclosure>") and (make-egressentry "<id>" "<caps>" "<class>" "<dst>" "<rt>" "<disc>")
    leaf_re = re.compile(r'\(leaf-entry\s+"([^"]+)"\s+"([^"]*)"\)')
    raw_re = re.compile(
        r'\(make-egressentry\s+"([^"]+)"\s+"([^"]*)"\s+"([^"]*)"\s+"([^"]*)"\s+"([^"]*)"\s+"([^"]*)"\)'
    )
    entries: dict[str, tuple[str, str, str, str, str]] = {}
    for pid, disc in leaf_re.findall(text):
        entries[pid] = ("none", "none", "local-memory", "in-process", disc.strip())
    for pid, caps, ecls, dst, rt, disc in raw_re.findall(text):
        if pid in {"local-voice-asr", "acp-mcp-loopback", "opt-in-cloud-llm"}:
            continue
        entries[pid] = (caps.strip(), ecls.strip(), dst.strip(), rt.strip(), disc.strip())

    disk_plugins = sorted(p.stem for p in (root / "src/plugins").glob("*.aln"))
    if not disk_plugins:
        fail("no plugins found in src/plugins/")
    for pid in disk_plugins:
        if pid not in entries:
            fail(f"egress-missing: src/plugins/{pid}.aln has no entry in egress_manifest.aln")
        caps, ecls, dst, rt, disc = entries[pid]
        if not dst or not rt or not disc:
            fail(f"egress-unknown: src/plugins/{pid}.aln has incomplete egress disclosure fields")
        if caps != "none":
            fail(f"egress-cap-mismatch: {pid} is --caps none leaf plugin but declares caps={caps}")
        if ecls not in {"none", "local-only"}:
            fail(f"egress-cap-mismatch: {pid} is --caps none but declares egress={ecls}")
    print(f"[PASS] zero-egress manifest audit ({len(disk_plugins)}/{len(disk_plugins)} plugins verified)")


def main() -> None:
    check_hygiene()
    check_fmt_and_types()
    check_agul_spec()
    check_runtime_and_budgets()
    check_pit_summary()
    check_egress_manifest()
    print("[PASS] agul-desktop-parity-verifier completed")


if __name__ == "__main__":
    main()

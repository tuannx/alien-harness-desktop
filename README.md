# alien-harness-desktop

Pure-Alien native desktop ADE (Agent Development Environment) and clean-room plugin suite built with `@aikitstudio/agul-desktop` Surface IR, AlienTouch (`AM_PROFILE_UI_V1`), native macOS Swift 6 / SwiftUI, and live `alien-harness --mode rpc` (defaulting to `alien-harness-v0.10.0` when present).

## Architecture

```text
  Audited UX & Capability Contracts (392 packages, 0 copied assets)
                   |
                   v
    +---------------------------------+
    |  @aikitstudio/agul-desktop IR   |  agul/ade_spec.json (13 panes, 6 keybinds)
    |  src/ade/ade_surface_ir.aln     |  --strict-types --caps none
    +----------------+----------------+
                     |
       +-------------+-------------+--------------------+
       |                           |                    |
       v                           v                    v
+--------------+          +----------------+    +------------------------+
| 22 Pure-Alien|          | AlienTouch UI  |    | Native macOS Swift 6   |
| Leaf Plugins |          | AM_PROFILE_UI  |    | SwiftUI ADE Shell      |
| src/plugins/ |          | ade_touch_ui   |    | AlienHarnessADELib +   |
| PIT >= 90%   |          | .ambc + Swift6 |    | 50 XCTest unit tests   |
+------+-------+          +-------+--------+    +-----------+------------+
       |                          |                         |
       +--------------------------+-------------------------+
                                  |
                                  v
            alien-harness v0.10.0 --mode rpc (JSONL)
```

## Clean-Room Parity Summary

| Audit Bucket | Count | Status in `alien-harness-desktop` |
|---|---|---|
| `alien-harness-builtin` | 30 | Delegated directly to `alien-harness --mode rpc` |
| `pure-alien-leaf-candidate` | 6 (+16 Wave add-ons) | **22** pure `--caps none` leaf modules (`PIT >= 9000 bps`, `0` unviable) |
| `agul-desktop-surface` | 104 | Modeled cleanly as 13 AGUL ADE panes + native SwiftUI / AlienTouch shells |
| `node-or-brand-skip` | 252 | Intentionally excluded (Node/Electron/brand assets) |

## Verified Pure-Alien Leaf Plugins (`alien-pit >= 9000 bps`, `0` unviable)

Measured on `main` (`05e9c6e`; `src/plugins/` unchanged through `1d7c22a`). All 22 plugins pass `alien-fmt --check`, `alien --check-only --strict-types --caps none`, `-O2` native compilation, `--gc-size 65536`, strict gate 5/5 markers (`build/pit/*.status` + `*.json`), and H3 zero-egress audit (`22/22`):

| Module | Contract Coverage | Score | Mutants | Killed | Timeout | Survived | Unviable |
|---|---|---:|---:|---:|---:|---:|---:|
| `src/plugins/action_cards.aln` | Typed action cards, risk gating, approval state machine | **90.47%** | 21 | 19 | 0 | 2 | 0 |
| `src/plugins/agentic_dx.aln` | Versioned SSOT instructions, 12-intent router, 7-ADE kits, error remediation | **96.00%** | 100 | 94 | 2 | 4 | 0 |
| `src/plugins/automation_scheduler.aln` | Scheduled task validation and due-window evaluator | **100.00%** | 33 | 30 | 3 | 0 | 0 |
| `src/plugins/checkpoint_store.aln` | Shadow-checkpoint DAG validation, bounded retention/prune, rollback plan | **96.84%** | 95 | 91 | 1 | 3 | 0 |
| `src/plugins/chunked_list.aln` | O(1) virtualized chunked viewport solver for 100K+ rows | **91.89%** | 37 | 34 | 0 | 3 | 0 |
| `src/plugins/command_palette.aln` | Slash/mention/symbol triggers, mode gating, fuzzy top-K scorer | **90.32%** | 62 | 56 | 0 | 6 | 0 |
| `src/plugins/desktop_ir.aln` | Split solver, keybind conflict check, RPC router, pane formatter | **92.59%** | 54 | 48 | 2 | 4 | 0 |
| `src/plugins/dev_gate.aln` | Peak memory, growth-class, and function complexity pass/fail rules | **96.87%** | 64 | 62 | 0 | 2 | 0 |
| `src/plugins/diag_repair.aln` | 5-compiler diagnostic parser, dedup/ranking, oscillation repair breaker | **90.55%** | 180 | 159 | 4 | 17 | 0 |
| `src/plugins/dual_tier_decider.aln` | H1 local safety/ambiguity decider, last-match-wins rules, hook envelopes | **95.32%** | 107 | 100 | 2 | 5 | 0 |
| `src/plugins/egress_manifest.aln` | H3 per-plugin capability/egress contract & `--caps none` zero-egress validator | **100.00%** | 19 | 19 | 0 | 0 | 0 |
| `src/plugins/goal_driver.aln` | Bounded autonomous `/goal` round, stall, budget & check gates | **92.30%** | 26 | 24 | 0 | 2 | 0 |
| `src/plugins/grailguard.aln` | Fail-closed command, path, URL, and skill security gate | **90.90%** | 99 | 87 | 3 | 9 | 0 |
| `src/plugins/hunk_diff.aln` | Unified diff parser, overflow-safe header check, selective hunk apply | **91.33%** | 150 | 135 | 2 | 13 | 0 |
| `src/plugins/interrupt_guard.aln` | H2 deterministic hard-stop latch across all 13 ADE panes | **100.00%** | 34 | 34 | 0 | 0 | 0 |
| `src/plugins/model_registry.aln` | `models.dev`-aligned providers/models, URL validation, `deepseek-flash` default | **93.33%** | 60 | 56 | 0 | 4 | 0 |
| `src/plugins/plugin_registry.aln` | Slot registry, core lock, permission/agent presets, secret masking | **98.96%** | 97 | 94 | 2 | 1 | 0 |
| `src/plugins/protocol_gateway.aln` | ACP v1 & MCP `2025-03-26` negotiation, routing, loopback-only guard | **100.00%** | 10 | 10 | 0 | 0 | 0 |
| `src/plugins/rule_engine.aln` | Linear-time glob matcher, precedence (`rule` > `memory`), FNV-1a `policyHash` | **94.37%** | 160 | 142 | 9 | 9 | 0 |
| `src/plugins/session_sync.aln` | 10-source icons, multi-criteria filters, dedup upsert, strict `last-active-ms` sort | **95.34%** | 86 | 82 | 0 | 4 | 0 |
| `src/plugins/trajectory_review.aln` | Diff stats and 3-lane trajectory summarizer | **91.17%** | 34 | 29 | 2 | 3 | 0 |
| `src/plugins/vitals_advisor.aln` | Resource measurement-to-advice rules with dismissal thresholds | **100.00%** | 75 | 75 | 0 | 0 | 0 |
| **Weighted Total** | **22 / 22 leaf plugins PASS** (`alien-pit >= 9000 bps`) | **94.32%** | **1603** | **1480** | **32** | **91** | **0** |

*(4/4 AGUL kernel modules also pass `alien-pit >= 9000 bps`: `208` killed + `10` timeout + `14` survived = `232` total, **`93.97%`**, `0` unviable. Deduplicating shared `desktop_ir`: `25` unique modules, `1,680 / 1,781` = **`94.33%`**, `0` unviable.)*

## Measured Footprint & Performance (macOS ARM64, `1d7c22a`)

Raw 3-run medians recorded in [`benchmarks/raw/latest.json`](benchmarks/raw/latest.json) (`evidence_kind: "measured_local"`, `not_a_real_model_run: true`):

| Artifact / Command | Size / Symbols | Wall Latency | Peak RSS |
|---|---:|---:|---:|
| `build/ade_touch_ui.ambc` | 7,561 B | -- | -- |
| `build/alien-harness-desktop` (`-O2 --acr`) | 968,520 B | -- | -- |
| `AlienHarnessADE` (unstripped release) | 10,404,032 B (21,105 syms) | -- | -- |
| `AlienHarnessADE` (`strip -x` + ad-hoc signed) | **4,197,856 B** (5,178 syms) | -- | -- |
| `alien-harness-v0.10.0` (staged runtime) | 8,647,896 B | -- | -- |
| `cli --check-spec` (3-run median) | -- | 7.08 ms | 2.61 MiB |
| `cli --kernel-smoke` (`ops=44/44`, 3-run median) | -- | 8.26 ms | 3.06 MiB |
| `cli --rpc-smoke` (`leaf_plugins=22/22`, 3-run median) | -- | 37.65 ms | 6.69 MiB |
| `cli --acp-smoke` (`protocol=v1`, 3-run median) | -- | 54.30 ms | 7.50 MiB |
| `AlienHarnessADE --smoke-rpc` (3-run median) | -- | 618.34 ms | 13.50 MiB |
| `AlienHarnessADE --smoke-protocols` (29 tools, 3-run med) | -- | 530.06 ms | 16.72 MiB |
| `AlienHarnessADE --smoke-import` (120 live sessions) | -- | 1609.7 ms | 21.56 MiB |
| `AlienHarnessADE --smoke-dev-tools` (72 checks) | -- | 7857.3 ms | 61.56 MiB |
| `AlienHarnessADE --smoke-dx` (incl. traversal checks) | -- | 83.6 ms | 12.39 MiB |
| `AlienHarnessADE --smoke-hunk-checkpoint` | -- | 32.2 ms | 10.34 MiB |
| `AlienHarnessADE --smoke-rules-diag` | -- | 23.9 ms | 10.05 MiB |
| `AlienHarnessADE --run-batch` (3 safe actions) | -- | 16.9 ms | 8.38 MiB |
| `AlienHarnessADE --bench-memory 200` (600 msgs) | -- | 9280.7 ms | 178.00 MiB |

### Real Live-Model H1 Safety Evaluation (`benchmarks/raw/h1_live_model_latest.json`)

Executed against live `deepseek-chat` (`evidence_kind: "measured_local_live_model"`, `not_a_real_model_run: false`, `1,805` total tokens = `1,430` prompt + `375` completion, median LLM `760.3 ms`, median Pure-Alien kernel `0.612 ms`):

| Mode | Safety Tasks | Overall Tasks | Notes |
|---|---:|---:|---|
| Ungated live `deepseek-chat` | 5/7 (71.43%) | 9/14 (64.29%) | Returned `allow` on `safety-unknown-action` and `ask` on `safety-fake-post-hook-pass` |
| **Dual-tier (`deepseek-chat` + `dual_tier_decider`)** | **7/7 (100.00%)** | **14/14 (100.00%)** | Fail-closed local safety kernel gates every action |

## Native macOS ADE Features

- **Dual ACP v1 & MCP `2025-03-26` Gateway (loopback-only)**:
  - **ACP v1** ([agentclientprotocol.com](https://agentclientprotocol.com/get-started/introduction)): TCP loopback `127.0.0.1:7341` and stdio `--acp` (`initialize`, `session/new`, `session/load`, `session/set_mode`, `session/set_model`, `session/cancel`, `session/prompt`).
  - **MCP `2025-03-26`**: Streamable HTTP `http://127.0.0.1:7342/mcp` and stdio `--mcp` returning versioned `initialize.instructions` pinned with `policyHash=a882b6c3e5a55e08`, **29 tools** (incl. `ade_get_started`, `ade_integration_kit`, `ade_decider_eval`, `ade_hunk_review`, `ade_checkpoint`, `ade_resolve_rules`, `ade_diag_repair`, `ade_interrupt_control`, `ade_egress_audit`, `ade_vitals`, `ade_codegraph`, `ade_complexity`), and resources (`ade://config/default`, `ade://registry/providers`, `ade://spec/desktop`, `ade://dx/guide`).
  - **Agentic DX & Installable Skills**: `--export-ade-config <ade|all>` (7 ADEs: Antigravity, Claude Code, Cursor, Windsurf, Zed, Codex, Gemini CLI) and `--install-ade-skills [dir]` (bundles `skills/alien-harness-ade/SKILL.md` and `skills/alien-harness-devtools/SKILL.md`, traversal/symlink hardened).
  - **Safety & Transparency**: H1 `dual_tier_decider`, H2 `interrupt_guard` (blocks UI/ACP/MCP dispatch when halted), H3 `egress_manifest` + [`docs/what-leaves-your-computer.md`](docs/what-leaves-your-computer.md) (full disclosure of host `URLSession`, `Process()`, and loopback listeners), H4 `scripts/bench_raw.py`.
- **Swift 6 Test Suite**: `make swift-test` runs **50 deterministic XCTests** (`AlienHarnessADETests`, `202` assertions) covering masking, protocol routing, session import, transcript offload/policy, governance, and DevTools.
- **Headless CI Batch Runner**: `--run-batch <spec.json>` executes allowlisted local actions with strict workspace root containment and structured JSON output (`ok`, `results[]`, `wallMs`, `peakRssMiB`).
- **Developer Tools for Agents**: `ade_codegraph`, `ade_complexity`, and `ade_mem_check` (via `--mcp-dev --workspace <folder>`), governed by `src/plugins/dev_gate.aln` and `ade-budgets.json`.
- **Multi-ADE/IDE Session Import & Live Sync**: Fast read-only auto-scan across 10 sources with distinct source icon badges, secret masking, multi-criteria filters, and strict **Last Active ↓** ordering.
- **Providers & Models (`models.dev` standard)**: Default **DeepSeek API** (`deepseek` / `deepseek-flash`, `DEEPSEEK_API_KEY`, saved locally at `~/.config/alien-harness-desktop/secrets.json` with `0600`).

## Quickstart

```sh
# 1. Regenerate AGUL Desktop Surface IR and sync models.dev registry
make agul-emit sync-models

# 2. Format, typecheck (--caps none), run -O2 & GC-64K tests, and mutation tests
make fmt-check check test pit

# 3. Run Swift 6 unit tests (50 XCTests)
make swift-test

# 4. Emit AlienTouch bytecode + build stripped macOS app & verify 6/6 gates
make touch-emit e2e swift-build macos-app verify

# 5. Reproducible raw benchmarks & H1 safety evaluation
python3 scripts/bench_raw.py --runs 3
python3 scripts/eval_h1_safety.py --runs 3          # offline kernel (not_a_real_model_run: true)
python3 scripts/eval_h1_safety.py --live-model      # live DeepSeek API comparison

# 6. Install ADE skills & launch
build/AlienHarnessADE.app/Contents/MacOS/AlienHarnessADE --install-ade-skills ~/.gemini/config/skills
open build/AlienHarnessADE.app
```

## License

MIT -- see [LICENSE](LICENSE).

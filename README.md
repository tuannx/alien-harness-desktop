# alien-harness-desktop

Pure-Alien native desktop ADE (Agent Development Environment) and clean-room plugin suite built with `@aikitstudio/agul-desktop` Surface IR, AlienTouch (`AM_PROFILE_UI_V1`), native macOS Swift 6 / SwiftUI, and live `alien-harness --mode rpc`.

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
| 6 Pure-Alien |          | AlienTouch UI  |    | Native macOS Swift 6   |
| Leaf Plugins |          | AM_PROFILE_UI  |    | SwiftUI ADE Shell      |
| src/plugins/ |          | ade_touch_ui   |    | macos/AlienHarnessADE  |
| PIT >= 90%   |          | .ambc + Swift6 |    | + AlienHarnessADECore  |
+------+-------+          +-------+--------+    +-----------+------------+
       |                          |                         |
       +--------------------------+-------------------------+
                                  |
                                  v
                  alien-harness --mode rpc (JSONL)
```

## Clean-Room Parity Summary

| Audit Bucket | Count | Status in `alien-harness-desktop` |
|---|---|---|
| `alien-harness-builtin` | 30 | Delegated directly to `alien-harness --mode rpc` |
| `pure-alien-leaf-candidate` | 6 | Re-implemented as 6 pure `--caps none` leaf modules (`PIT >= 90%`) |
| `agul-desktop-surface` | 104 | Modeled cleanly as 13 AGUL ADE panes + native SwiftUI / AlienTouch shells |
| `node-or-brand-skip` | 252 | Intentionally excluded (Node/Electron/brand assets) |

## Verified Pure-Alien Leaf Plugins (`alien-pit >= 9000 bps`)

All leaf plugins pass `alien-fmt --check`, `alien --check-only --strict-types --caps none`, `-O2` native compilation, `--gc-size 65536`, and `alien-pit` with **0 unviable mutants**:

| Module | Contract Coverage | Score | Mutants | Killed | Timeout | Survived | Unviable |
|---|---|---:|---:|---:|---:|---:|---:|
| `src/plugins/desktop_ir.aln` | Split solver, keybind conflict check, RPC router, pane formatter | **91.48%** | 47 | 43 | 0 | 4 | 0 |
| `src/plugins/action_cards.aln` | Typed action cards, risk gating, approval state machine | **90.47%** | 21 | 19 | 0 | 2 | 0 |
| `src/plugins/chunked_list.aln` | O(1) virtualized chunked viewport solver for 100K+ rows | **91.89%** | 37 | 34 | 0 | 3 | 0 |
| `src/plugins/command_palette.aln` | Slash/mention/symbol triggers, mode gating, fuzzy top-K scorer | **90.32%** | 62 | 56 | 0 | 6 | 0 |
| `src/plugins/goal_driver.aln` | Bounded autonomous `/goal` round, stall, budget & check gates | **92.30%** | 26 | 24 | 0 | 2 | 0 |
| `src/plugins/plugin_registry.aln` | Slot registry, core lock, permission/agent presets, secret masking | **98.73%** | 79 | 77 | 1 | 1 | 0 |
| `src/plugins/model_registry.aln` | `models.dev`-aligned providers/models, URL validation, `deepseek-flash` default | **93.33%** | 60 | 56 | 0 | 4 | 0 |
| `src/plugins/session_sync.aln` | 10-source icons, multi-criteria filters, dedup upsert, strict `last-active-ms` sort | **95.34%** | 86 | 82 | 0 | 4 | 0 |
| `src/plugins/protocol_gateway.aln` | ACP v1 & MCP `2025-03-26` negotiation, routing, loopback-only guard | **100.00%** | 10 | 10 | 0 | 0 | 0 |
| **Weighted Total** | **9 / 9 leaf modules PASS** | **93.93%** | **428** | **401** | **1** | **26** | **0** |

## Measured Footprint & Performance (macOS ARM64)

| Artifact / Command | Size | Wall Latency | Peak RSS |
|---|---:|---:|---:|
| `build/ade_touch_ui.ambc` | 7,561 B | -- | -- |
| `build/alien-harness-desktop` (`-O2 --acr`) | 503,288 B | -- | -- |
| `macos/AlienHarnessADE/.build/release/AlienHarnessADE` | 2,516,352 B | -- | -- |
| `alien-harness-desktop --check-spec` | -- | 5.6 ms | 2.53 MiB |
| `alien-harness-desktop --rpc-smoke` (live RPC) | -- | 20.5 ms | 6.69 MiB |
| `alien-harness-desktop --bench` (10,000 iters) | -- | 2.03 ms (0.20 us/iter) | -- |
| `AlienHarnessADE --smoke-rpc` (live RPC + Touch store) | -- | 94.2 ms (81 ms internal) | 8.48 MiB |

## Native macOS ADE Features

- **Dual ACP v1 & MCP `2025-03-26` Gateway (loopback-only)**:
  - **ACP v1** ([agentclientprotocol.com](https://agentclientprotocol.com/get-started/introduction)): TCP loopback `127.0.0.1:7341` (auto-started with app) and stdio `--acp` (`initialize`, `session/new`, `session/load`, `session/set_mode`, `session/set_model`, `session/cancel`, `session/prompt`).
  - **MCP `2025-03-26`**: Streamable HTTP `http://127.0.0.1:7342/mcp` (auto-started with app) and stdio `--mcp` exposing 22 tools (`alien_harness_state`, `alien_harness_prompt`, and 20 `ade_*` tools; see `tools/list`) and 3 resources (`ade://config/default`, `ade://registry/providers`, `ade://spec/desktop`).
  - **Control Panel**: Click the **`ACP · MCP`** pill on the toolbar to start/stop either server, copy Zed/MCP configs, and inspect redacted live activity.
- **Developer tools for agents**: `ade_codegraph` (find code, callers, hotspots; needs `rulite-mcp`), `ade_complexity` (fails when an edit makes a function over-complex; test code and small steps in old debt are warnings; says which changed files it could not measure) and `ade_mem_check` (runs a compiled program under a hard memory cap, without network or child processes, and checks growth). The agent in the app gets them on connect; the memory check only when the session may write and run commands, and never over the HTTP server. Other coding agents can use them with `AlienHarnessADE --mcp-dev --workspace <folder>`, plus `--read-only` to leave out the memory check. Memory budgets live in `ade-budgets.json` and are read from the last commit. Pass/fail rules: `src/plugins/dev_gate.aln`.
- **Multi-ADE/IDE Session Import & Live Sync**: Read-only auto-scan across 10 sources with live per-source progress bar, distinct colored SF Symbol source icon badges, secret masking, multi-criteria filters (search, source chips, time range `1h/24h/7d/30d`, status, workspace, pinned), and strict **Last Active ↓** ordering (`Alien Harness`, `Claude Code`, `Antigravity`, `DSH`, `Codex`, `Cursor`, `VS Code`, `OpenCode`, `Zed`, `Pi`).
- **Memory & Disk**: the two bars in the sidebar footer show RAM and disk use against their limits; click them to choose **Auto**, **Save RAM**, **Save disk** (writes no chat history to disk), or **Custom** limits. Saved in `~/.config/alien-harness-desktop/resources.json`. Try a mode for one run with `--resource-mode auto|saveMemory|saveDisk|custom`; measure with `--bench-memory 200`.
- **Suggestions**: once a minute the app measures its memory, swap, free disk, prompt cache and large idle local servers (1 GB or more, almost no CPU for 30 minutes since the app opened). The pure-Alien `src/plugins/vitals_advisor.aln` decides what is worth saying; suggestions appear in the same popover and nothing is stopped or changed until you click. The agent in the app can read them with `ade_vitals`, the only tool on its endpoint `/mcp/agent`. History (numbers only, one week) is in `~/.config/alien-harness-desktop/vitals_history.jsonl`; **Save disk** does not write it. Check with `--smoke-vitals`.
- **Providers & Models (`models.dev` standard)**: Syncs from `https://models.dev/api.json` (`330` upstream providers, curated snapshot of `10` providers / `232` active models in `config/models_registry.json`), with live **"Sync models.dev"** button, dialect & API base overrides, env key status badge, session-only key override, and persistent config at `~/.config/alien-harness-desktop/config.json` (`0600`).
  - **Default Provider / Model**: **DeepSeek API** (`deepseek` / `deepseek-flash`, `https://api.deepseek.com`, `openai` dialect, `DEEPSEEK_API_KEY`, `1,048,576` ctx, `$0.15/$0.60/M`, cache read `$0.003/M`).
  - **DSH-Style 3-Column Chat-First AppFrame**: Deterministic `GeometryReader` 3-column layout with draggable split handles — Left **Sessions Sidebar** (source icons, live sync, multi-criteria filters, `Last Active ↓`), spacious Center **Main Chat Stage** (centered thread, collapsible Reasoning, inline Action Cards, `/` & `@` trigger menu, floating Composer Card with Mode/Model/Thinking/Send, plus toggle to **AlienTouch View**), and collapsible Right **Dock Sidebar** (`Files`, `Terminal`, `CodeGraph /graph`, `Goal`, `Team`, `Plugins`).
  - **Keyboard Shortcuts**: `Cmd+K` Command Palette, `Cmd+B` Toggle Sidebar, `Cmd+J` Toggle Bottom Drawer, `Cmd+Shift+G` Focus CodeGraph.
  - **Safety**: Fail-closed JSONL RPC parser, single-pass secret masking (`sk-`, `ghp_`, `AIza`, `AKIA`, `Bearer `), and high/critical risk approval modal sheet.

## Quickstart

```sh
# 1. Regenerate AGUL Desktop Surface IR and sync models.dev registry
make agul-emit sync-models

# 2. Format, typecheck (--caps none), run -O2 & GC-64K tests, and mutation tests
make fmt-check check test pit

# 3. Emit AlienTouch bytecode + Swift 6 codegen
make touch-emit

# 4. Build Pure-Alien CLI controller and run live RPC smoke & microbenchmark
make e2e bench

# 5. Build native macOS Swift 6 / SwiftUI app, verify live RPC & window visibility
make swift-build macos-app

# 6. Run full clean-room, hygiene, IR, typecheck, PIT, and RSS verification gate
make verify

# 7. Launch the packaged macOS ADE app (or run the executable directly)
open build/AlienHarnessADE.app
# Or with explicit flags:
macos/AlienHarnessADE/.build/release/AlienHarnessADE \
  --harness /path/to/alien-harness \
  --workspace /path/to/your/repo
```

## License

MIT -- see [LICENSE](LICENSE).

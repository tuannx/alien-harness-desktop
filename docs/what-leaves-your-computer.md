# What Leaves Your Computer

This document discloses every local and outbound data path in `alien-harness-desktop`.
Its claims are backed by the Pure-Alien capability validator in
[`src/plugins/egress_manifest.aln`](../src/plugins/egress_manifest.aln), enforced on
every `make verify` run and exposed live via the `ade_egress_audit` MCP tool.

## Summary

- **No telemetry, crash reporting, or analytics phone-home.**
- **All 23 Pure-Alien leaf plugins compile with `--strict-types --caps none`** and
  perform zero network, filesystem, or subprocess egress.
- **Voice and local compute stay on-device.** Local VAD/ASR (`alien-speech`) processes
  audio on your machine and does not stream audio to cloud providers.
- **Cloud LLM calls are strictly opt-in.** Prompts leave the computer only when you
  explicitly configure a provider API key (or point to an external API base URL).

## Pure-Alien Leaf Plugins (Zero Egress)

Every module in `src/plugins/` compiles with `--caps none`, so the compiler rejects
network, filesystem, and process capabilities statically:

| Plugin | Caps | Egress Class | Destination | Route | What It Does |
|---|---|---|---|---|---|
| `desktop_ir` | `none` | `none` | `local-memory` | `in-process` | Layout math, keybinds, and RPC event classification. |
| `action_cards` | `none` | `none` | `local-memory` | `in-process` | Approval card state machine. |
| `chunked_list` | `none` | `none` | `local-memory` | `in-process` | Virtualized viewport math. |
| `command_palette` | `none` | `none` | `local-memory` | `in-process` | Command filtering and ranking. |
| `goal_driver` | `none` | `none` | `local-memory` | `in-process` | Goal round budget state machine. |
| `plugin_registry` | `none` | `none` | `local-memory` | `in-process` | Plugin toggle rules and secret masking. |
| `model_registry` | `none` | `none` | `local-memory` | `in-process` | Provider/model schema validation. |
| `session_sync` | `none` | `none` | `local-memory` | `in-process` | Session filtering and ordering. |
| `protocol_gateway` | `none` | `none` | `local-memory` | `in-process` | ACP/MCP version and loopback checks. |
| `grailguard` | `none` | `none` | `local-memory` | `in-process` | Fail-closed command, skill, and secret policy. |
| `automation_scheduler` | `none` | `none` | `local-memory` | `in-process` | Cron schedule validation and due checks. |
| `trajectory_review` | `none` | `none` | `local-memory` | `in-process` | Diff stats and trace lane summarization. |
| `dev_gate` | `none` | `none` | `local-memory` | `in-process` | Memory, growth, and complexity gate rules. |
| `interrupt_guard` | `none` | `none` | `local-memory` | `in-process` | Double-Esc and hard-stop halt latch across all 13 ADE panes. |
| `egress_manifest` | `none` | `none` | `local-memory` | `in-process` | Capability and egress contract validator. |
| `vitals_advisor` | `none` | `none` | `local-memory` | `in-process` | Memory, swap, disk, cache, and idle-server advice rules. |
| `agentic_dx` | `none` | `none` | `local-memory` | `in-process` | SSOT DX instructions, intent routing, ADE templates, and remediation. |
| `hunk_diff` | `none` | `none` | `local-memory` | `in-process` | Unified diff parser, strict path validator, and selective hunk applier. |
| `checkpoint_store` | `none` | `none` | `local-memory` | `in-process` | Shadow checkpoint DAG, pruning, rollback, and compare planner. |
| `rule_engine` | `none` | `none` | `local-memory` | `in-process` | Scoped glob rule matcher, precedence resolver, and FNV-1a 64-bit policy hash. |
| `diag_repair` | `none` | `none` | `local-memory` | `in-process` | Compiler diagnostic parser, ranker, and bounded self-repair state machine. |
| `dual_tier_decider` | `none` | `none` | `local-memory` | `in-process` | Local safety/ambiguity decider, last-match-wins policy rules, and PreToolUse/PostToolUse hook envelope. |
| `ui_tokens` | `none` | `none` | `local-memory` | `in-process` | WCAG 2.2 AA contrast ratio, semantic palette, typography, and interaction token auditor. |

## Host Outbound Network & Subprocess Disclosure (Swift 6 App)

While all 23 Pure-Alien leaf plugins are compiler-verified `--caps none`, the native
Swift 6 macOS host application (`macos/AlienHarnessADE/`) holds standard OS networking
and subprocess privileges. Every `URLSession` and `Process` call in the host is listed
below:

| Source Site | Mechanism | Destination / Binary | Trigger |
|---|---|---|---|
| `ModelCatalog.swift:98,270` | `URLSession.shared.data` | `https://models.dev/api.json` | User-initiated model catalog sync only. |
| `RuntimeGovernance.swift:395,399` | `URLSession.shared.data` | `https://api.github.com/search/repositories` | User-initiated skill search when `autoSearchSkills` is enabled. |
| `AlienHarnessADEApp.swift:2059` | `URLSession.shared.data` | `http://127.0.0.1:<mcpPort>/mcp` | Local loopback self-check during `--smoke-protocols`. |
| `ProtocolServers.swift:1611,1612,1650,1700,1743,1794`, `AlienHarnessADEApp.swift:556,580,626,2040` | `NWListener` / `NWConnection` | `127.0.0.1` loopback TCP/HTTP | Local ACP (`7341`) and MCP (`7342`) servers + `--smoke-protocols` mock SSE/TCP checks. |
| `HarnessRpcClient.swift:574,981`, `ProtocolServers.swift:1195`, `AlienHarnessADEApp.swift:2074,2282` | `Process()` | `alien-harness` (`--mode rpc` / `--mode acp`) | Local agent runtime subprocess; cloud LLM egress happens only when user configures a provider key. |
| `AgulDesktopBridge.swift:418` | `Process()` | `alien-harness-desktop --serve-kernel` | Local stdio JSONL kernel for Pure-Alien leaf modules. |
| `RuntimeGovernance.swift:621` | `Process()` | Sandboxed terminal (`alien-k8s` or OS Seatbelt) | User- or GrailGuard-approved terminal command execution. |
| `DevTools.swift:727,819` | `Process()` | Read-only local dev tools | Code graph / complexity / memory inspection commands. |
| `VitalsSmoke.swift:38,48` | `Process()` | Local test child processes | Executed only during `--smoke-vitals`. |

## Host & Runtime Data Paths

| Path | Caps | Egress Class | Destination | Route | Disclosure |
|---|---|---|---|---|---|
| `local-voice-asr` | `io` | `local-only` | `on-device` | `local-process` | On-device VAD/ASR stays local; audio is never streamed to cloud. |
| `acp-mcp-loopback` | `net` | `loopback` | `127.0.0.1` | `loopback-tcp-http` | ACP (`7341`) and MCP (`7342`) bind strictly to loopback with `Origin`/`Host` validation. |
| `opt-in-cloud-llm` | `net` | `opt-in-cloud` | `user-configured-provider` | `https-explicit-key` | Prompts leave only when you configure a provider API key. |

## Local Storage & Secret Handling

- **Provider API keys** entered in the app are stored locally at
  `~/.config/alien-harness-desktop/secrets.json` with `chmod 0600`.
- **Secret masking** redacts `sk-`, `ghp_`, `AIza`, `AKIA`, and `Bearer ` tokens from
  UI logs, trace lanes, ACP/MCP responses, and imported session previews.
- **Session import** reads local session transcripts on disk only; nothing is uploaded.
- **Offline mode** supports local commands (`/graph`, `/map`, `/fleet`, `/cost`,
  `/recall`) and local Ollama endpoints with zero external cloud calls.

## Verifying Locally

1. Run `make verify` to enforce that every `src/plugins/*.aln` file has a manifest
   entry and that every `--caps none` module declares `none` or `local-only`.
2. Call MCP tool `ade_egress_audit` to inspect the live manifest, runtime paths, and
   `caps-none-zero-egress-verified` proof string.
3. Run `make check` to confirm the Alien compiler accepts every leaf plugin under
   `--strict-types --caps none`.

# What Leaves Your Computer

This document discloses every local and outbound data path in `alien-harness-desktop`.
Its claims are backed by the Pure-Alien capability validator in
[`src/plugins/egress_manifest.aln`](../src/plugins/egress_manifest.aln), enforced on
every `make verify` run and exposed live via the `ade_egress_audit` MCP tool.

## Summary

- **No telemetry, crash reporting, or analytics phone-home.**
- **All 19 Pure-Alien leaf plugins compile with `--strict-types --caps none`** and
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

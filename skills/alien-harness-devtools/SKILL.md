---
name: alien-harness-devtools
description: Use Alien Harness ADE developer tools (--mcp-dev, ade_codegraph, ade_complexity, ade_mem_check, ade-budgets.json, and dev_gate rules) to navigate code structurally and enforce complexity and memory budgets.
---

# Alien Harness DevTools Skill

Use this skill when exploring code structure, reviewing edits for complexity regressions, or checking compiled binary memory usage with Alien Harness ADE developer tools.

## Server Modes

- Full ADE MCP (`--mcp` or HTTP loopback): exposes read-only tools `ade_codegraph` and `ade_complexity` (never executes project code).
- Standalone DevTools MCP (`--mcp-dev --workspace <repo>`): exposes `ade_codegraph`, `ade_complexity`, and `ade_mem_check`.
- Read-only DevTools MCP (`--mcp-dev --read-only --workspace <repo>`): exposes only `ade_codegraph` and `ade_complexity`.

Note: `ade_mem_check` executes compiled binaries and is disabled in read-only sessions and on the HTTP loopback server.

## 1. Structural Code Navigation (`ade_codegraph`)

Requires `rulite-mcp` in `~/.local/bin` or `ADE_RULITE_BIN`. Always re-ingests current files on disk.

- `action: "hotspots"`: find the most complex, heavily used functions (`limit`: 1..50, default 10).
- `action: "explore"`: inspect a symbol's callers and callees (`query` required).
- `action: "callers"`: exact-name caller lookup before modifying a function (`query` required). Check `truncated`: if `true`, verify remaining references with text search.

Pass `path` as a repository directory or a file inside it (defaults to the active workspace). Swift and Objective-C are not supported by `ade_codegraph`; use text search for those languages.

## 2. Complexity Gate (`ade_complexity`)

Run after editing to compare changed files against `base` (default `HEAD`). Before finishing a branch, compare against the branch base commit so small steps do not accumulate silently.

Rules enforced by pure-Alien `src/plugins/dev_gate.aln` (`--strict-types --caps none`):

- **Branch limit**: `15` branches (`cx-branches`)
- **Loop depth limit**: `2` (`cx-loops`)
- **Function length limit**: `150` lines (`cx-lines`)
- Old debt passes only while it does not get worse.
- `warnings` (non-failing): test files, or small steps in already-over-limit functions (up to `2` branches or `10` lines, `0` deeper loop).
- New functions and functions crossing a limit always fail.
- Check `complete`, `files_not_judged`, and `note`: unmeasured files (such as Swift or Objective-C) must be reviewed manually.

## 3. Memory Budget Check (`ade_mem_check`)

Run a single compiled executable under a hard memory cap, with no network and no child process spawning (`dev_gate.aln` blocks shells, scripts, build tools, and launchers such as `sh`, `bash`, `env`, `make`, `swift`, `cargo`, `go`, `npm`).

Arguments:

- `command`: array of `[executable, ...args]` (use `{n}` placeholder when testing growth across `sizes`).
- `limit_mb`: memory cap in MiB (cannot loosen a committed budget).
- `budget`: key in the committed `ade-budgets.json` (read from the last commit).
- `runs`: repeat count `1..5` (default `3`).
- `sizes`: three strictly rising integers (`n0 < n1 < n2`) for `{n}`.
- `growth`: `"flat"` (default) or `"linear"`.
- `timeout_s`: total timeout (default `60`, max `90`).

## Committed Budgets (`ade-budgets.json`)

The committed budget file sits at the repository root:

```json
{
  "desktop-cli": { "limit_mb": 8 }
}
```

Requested `limit_mb` may only tighten a committed budget, never raise it. Missing measurements or non-zero exit codes always fail (`mem-no-limit`, `mem-no-measure`, `mem-over-limit`, `mem-command-failed`).

## Growth Classification (`dev_gate.aln`)

Given three rising input sizes and measured peaks:

- `flat`: total increase within noise floor (`max(1 MiB, 5% of first peak)`).
- `linear`: grows proportionally (passes only when `growth: "linear"`).
- `superlinear`: second slope exceeds `1.5x` first slope (always fails).
- `invalid`: non-rising sizes or missing peaks (always fails).

---
name: alien-harness-ade
description: Integrate any coding agent with Alien Harness ADE via MCP/ACP, start with ade_get_started, respect GrailGuard/sandbox/skills governance, inspect sessions/diff/trace, and self-recover from structured errors.
---

# Alien Harness ADE Integration Skill

Use this skill whenever an agent connects to Alien Harness ADE over MCP (`--mcp` or Streamable HTTP `http://127.0.0.1:7342/mcp`) or ACP v1 (`--acp` or TCP `127.0.0.1:7341`).

## Operating Principles

1. **Start with `ade_get_started`**: Pass an optional `intent` and `format` (`compact` or `json`) on connect to receive the compact SSOT guide, minimal tool chain, readiness status, and recommended next call.
2. **State the why first**: Explain why an action or edit is needed before changing files or calling write tools.
3. **Truthfulness and evidence**: Cite concrete outputs from MCP tools. Verify before claiming pass. Never fabricate test, diff, or benchmark results.
4. **Zero raw secrets**: Never embed provider API keys, access tokens, or bearer authorization headers in prompts, configs, or tool arguments. Pass environment variable names only.
5. **Respect GrailGuard and sandbox verdicts**: Do not bypass denied commands, untrusted skills, or blocked mounts.

## First Call and Resources

- Read MCP `initialize.instructions` returned at session startup.
- Resource `ade://dx/guide` serves the compact markdown onboarding guide.
- Resource `ade://config/default` reports default provider/model and local loopback endpoints.
- Resource `ade://registry/providers` lists configured providers and env key names.
- Resource `ade://spec/desktop` reports the AGUL desktop layout spec.

## Intent-to-Tool Map

- `explore` -> `ade_codegraph`, `alien_harness_state`, `ade_list_providers`
- `codegraph` -> `ade_codegraph`
- `complexity` -> `ade_complexity`, `ade_review_diff`
- `edit-review` -> `ade_review_diff`, `ade_complexity`, `ade_get_trajectory`
- `security` -> `ade_grailguard_check`, `ade_mask_secrets`, `ade_sandbox_status`
- `skills` -> `ade_skills_manage`, `ade_grailguard_check`
- `sandbox` -> `ade_sandbox_status`, `ade_grailguard_check`, `ade_run_terminal`
- `schedule` -> `ade_schedule_manage`
- `sessions` -> `ade_query_sessions`, `ade_read_session`
- `providers` -> `ade_list_providers`, `alien_harness_state`
- `trace` -> `ade_get_trajectory`, `ade_review_diff`
- `chat` -> `ade_get_chat`, `ade_send_chat`, `ade_switch_workspace`

## Multi-ADE Setup

Call `ade_integration_kit(ade="<target>")` or `ade_integration_kit(ade="all")` to generate zero-secret config snippets for:

- `antigravity` (`~/.gemini/antigravity/mcp_config.json`, JSON)
- `claude-code` (`.mcp.json`, JSON)
- `cursor` (`.cursor/mcp.json`, JSON)
- `windsurf` (`~/.codeium/windsurf/mcp_config.json`, JSON)
- `zed` (`~/.config/zed/settings.json`, JSON ACP v1)
- `codex` (`~/.codex/config.toml`, TOML)
- `gemini-cli` (`~/.gemini/settings.json`, JSON)

CLI equivalents:

```bash
AlienHarnessADE --export-ade-config cursor --workspace /path/to/repo
AlienHarnessADE --export-ade-config all --workspace /path/to/repo
AlienHarnessADE --install-ade-skills ~/.config/alien-harness-desktop/skills
```

## Governance, Sessions, Diff, and Trace

- Check shell commands, skills, or text with `ade_grailguard_check(kind=command|skill|text, content=...)`.
- Check sandbox availability and mount plan with `ade_sandbox_status(writable=false)`.
- Manage curated skills with `ade_skills_manage(action=list|search|vet|install)`.
- Inspect imported sessions with `ade_query_sessions` and `ade_read_session` (outputs are secret-masked).
- Inspect workspace diff stats with `ade_review_diff` and 3-lane execution events with `ade_get_trajectory`.

## Structured Error Recovery

On unknown tools or invalid arguments (`isError: true`), Alien Harness ADE returns a JSON envelope:

```json
{"ok":false,"code":"unknown_tool","cause":"...","next_action":"...","retryable":false}
```

Follow `next_action` directly: retry only when `retryable` is `true`, otherwise call `ade_get_started(format="compact")` or `tools/list` to adjust the request in one call.

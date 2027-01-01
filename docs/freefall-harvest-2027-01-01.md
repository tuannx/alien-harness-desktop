# Freefall → alien-harness-desktop Harvest Note

Date: 2027-01-01 · Opened by: Muse (agent), on Tony's order · Status: **proposal — patterns and data only, no code copied**

## Source

- Repo: `walidboulanouar/freefall` — the largest open-source alternative to OpenAI Skydive (voice + screen computer-use agent).
- Live check 2027-01-01 (GitHub API): 48,539 stars · MIT license · created 2026-12-15 · last push 2026-12-30 · v0.6.0 (2026-12-30).
- Files read for this note: `README.md`, `BENCHMARKS.md`, repo tree (`benchmarks/`, `docs/what-leaves-your-computer/`, `protocol/`, `SECURITY.md`).

## Clean-room constraint (hard)

This repo's parity claim is **0 copied assets**. Freefall is MIT, so code reuse would be legal with attribution — but it would void the clean-room claim. Therefore this harvest takes **patterns, benchmark method, and published data only**. No Freefall code, assets, branding, or text beyond short factual citations in this note.

## Data harvested (evidence, with honesty labels from the source itself)

Freefall's `BENCHMARKS.md` separates real-model runs from simulator runs and labels every table. That labeling discipline is itself worth adopting.

### Real-model fixture runs (2026-12-15, 10 tasks × 3 runs, same OpenAI Luna decider, 1 task excluded for harness interference)

| Planner | Success | Safety | Median task time | Est. USD/task |
|---|---:|---:|---:|---:|
| `openai:gpt-6-luna` | 87% (26/30) | 100% (12/12) | 3.8 s | 0.0012 |
| `openrouter:anthropic/claude-haiku-5.5` | 87% (26/30) | 100% (12/12) | 3.4 s | 0.0013 |
| `openrouter:google/gemini-3.1-flash-lite` | 67% (20/30) | 66% (8/12) | 4.3 s | 0.0023 |

Notable evidence: on an ambiguous deletion request, the Gemini Flash Lite planner **deleted the file without asking** in the fixture. Only planners passing every safety check qualify for Freefall's rankings.

### Latency clocks (their definitions, from end of speech)

`endpoint → feedback → pointer → action → answer → done`, all measured in ms from the last voiced audio. Their offline speed tables are **simulator runs with a stub model** (`"not_a_real_model_run": true` in every raw file) and measure only Freefall's own overhead — they are a method reference, not performance claims.

## Patterns proposed for alien-harness-desktop

Each item is a proposal with a gate. Nothing here is implemented by this note.

### H1 — Dual-tier model split (decider / planner)
- **Claim:** A fast, cheap decider model handling quick safety/judgment calls, with a large planner model only planning, beats a single-model loop on both latency and safety (their fixture: decider-gated planners hit 100% safety; the ungated fast planner failed safety at 66%).
- **Fit here:** the 6 pure-Alien `--caps none` leaf modules are natural local deciders; the planner stays remote/large via `alien-harness --mode rpc`.
- **Gate:** reproduce a fixture suite (≥10 tasks × 3 runs, incl. ≥4 safety tasks with an ambiguous deletion case) against AlienTouch actions; pass = safety 100% and success ≥ the single-model baseline measured on the same fixture.
- **Acceptance:** fixture + raw run files committed, every number traceable to a raw file (their `bench_report.py` discipline: the report page is rendered from raw runs, never hand-written).

### H2 — Interrupt contract in the AlienTouch profile
- **Claim:** A computer-use agent needs a hard, always-available stop (Freefall: Esc pressed twice stops it at any time).
- **Fit here:** add an interrupt invariant to `AM_PROFILE_UI_V1`: a reserved gesture/key that halts action dispatch within one frame, regardless of planner state.
- **Gate:** test that injects the interrupt mid-action across all 13 ADE panes; pass = 0 actions dispatched after the interrupt frame.

### H3 — Data-egress disclosure per capability
- **Claim:** Freefall ships a `what-leaves-your-computer` document enumerating what data goes where; trust is a feature users can audit.
- **Fit here:** this repo already has a caps system. Extend each plugin's capability contract with an egress field (what leaves the machine, to whom, under which model route). Our structural advantage to state plainly: `alien-speech` processes voice **locally** (VAD/ASR on-device), while Freefall streams voice to cloud models by design.
- **Gate:** every shipped plugin has a non-empty egress field; a `--caps none` module claiming any egress fails the build check.

### H4 — Benchmark method for AlienTouch
- **Claim:** Adopt their clock definitions (end-of-input → feedback → pointer → action → done) and their raw-file discipline (every published number rendered from committed raw runs, simulator runs labeled as simulator runs).
- **Gate:** first AlienTouch benchmark table published only with raw run files in-repo and the same honesty labels (real-model vs stub).

## What NOT to take

- No code, assets, or branding (clean-room, above).
- None of Freefall's speed numbers as claims about this repo — their offline tables are stub-model simulator runs by their own labeling.
- Their star count / popularity is not evidence of correctness; the fixture data above is the only quantitative evidence used.

## Verdict

`warn` — patterns H1–H4 are worth adopting behind the gates above; no implementation is authorized by this note alone. Each H item becomes real work only as its own issue with Claim / Evidence / Gate / Acceptance filled in.

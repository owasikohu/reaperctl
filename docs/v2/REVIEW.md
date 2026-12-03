# v1 implementation review → v2 migration

Inspected at main commit `4ed861c9255c6de25e9b174ec85cfa5b1398100f` (2026-12-03 planning snapshot).

| Existing file | Observed role | v2 action |
|---|---|---|
| bridge.lua | Lua defer bridge reads executable request-*.lua, enforces request expiry, writes JSON responses | Keep for v1. Implement JSON-only v2 runtime under v2/, never share the v1 queue. |
| reaperctl.py | stdlib Python CLI, UUID request IDs, timeout/cleanup, inspect/query/edit/exec | Preserve; optionally adapt a separate v2 client/test producer, no Python inside REAPER. |
| semantic.py | validates request, compiles fixed semantic.lua plus Lua-escaped request data | Port input contract into Lua registry; do not generate runnable Lua from v2 input. |
| semantic.lua | track/item/take GUID lookup, query, MIDI source restrictions, write prevalidation, one Undo group and cleanup | Reuse behavior and tests selectively; split into semantic methods + small REAPER adapter and execution guard. |
| docs/PROTOCOL.md, docs/SEMANTIC_API.md | current v1 source of truth | Keep; v2's contract is docs/v2/. |
| tests/test_bridge.py, tests/test_semantic.py | real Python ↔ mock Lua host regression | Preserve and run; add tests/v2/ for new runtime. |

## Risks found
- Executable Lua request files mean anyone writing into v1 IPC dir has full REAPER script authority. Keep for explicit legacy use only; v2 must accept JSON method allowlist.
- v1 bridge serializes Lua errors to client; v2 should return stable error codes without raw traceback/absolute paths.
- v1 files are picked in REAPER directory enumeration order, not guaranteed FIFO; v2 orders available IDs but does not promise global FIFO.
- v1 notes use seconds and channel 0–15; v2 intended tagged seconds/QN and channel 1–16. Conversion tests needed.
- v1 project snapshot detects many external edits but is not full concurrency or plugin state lock. Same caveat v2.
- v1 relies on conservative MIDI active take, loop-source and pool checks; removing these without tests risks unintended source edits.
- README references SECURITY.md but the inspected branch tree had no SECURITY.md; document trust boundary in v2 docs and consider separate fix for main.
- Windows REAPER+WSL was smoke-tested in v1; macOS/native Linux not established by repository evidence. Treat them as unverified.

## Migration approach
Do not edit root v1 files during M0/M1. Make v2 usable side-by-side, then introduce explicit examples and comparison tables. Review whether one root CLI can add --protocol v2 **after** core is stable. A dedicated migration/release PR decides whether to move v2 to repo root; no implicit replacement.

## v2 maintenance audit

- Removed duplicate Item/Take method definitions accidentally nested inside
  track insertion. The public return shapes are preserved.
- Verified against the [official REAPER Lua API](https://www.reaper.fm/sdk/reascript/reascripthelp.html)
  that project name is a single string, time signature returns numerator,
  denominator and tempo in that order, and the second MIDI_CountEvts return
  is the note count. Zero events is valid. Checked MIDI hash and FX parameter
  lookup/setter signatures and re-exercised the corresponding methods on host.
- Guarded IPC startup against ordinary duplicate launches, reject pending
  requests present at startup and enforce deadlines sent by the client.
  Ownership remains advisory against simultaneous launches. Queue data is
  trusted to be normal local files supplied by cooperating processes.
- Guarded malformed execution results and preserve known responses if local
  file cleanup fails. Platforms and failure effects are covered in IPC.md.
- The standard-library CLI replaces the optional external adapter. Discovery
  describes parameters and results without adding a schema validator.

# reaperctl v2 — engineering specification

Status: **design approved for implementation planning, not yet implemented**. This branch preserves the existing v1 PoC. Do not present these documents as production guarantees.

## Product goal
A reliable cross-platform REAPER automation surface for human clients and agents. Expose *semantic operations* (project/track/item/MIDI/FX), not arbitrary ReaScript evaluation. Internal REAPER control is Lua; external clients communicate through local files. Keep install simple and avoid Python **inside REAPER**.

## Baseline / lessons from v1
- Existing v1 already has file IPC, inspection/query/edit, explicit GUIDs, revision checks, batched edits with one Undo block, incomplete-result warnings, regression tests and Windows REAPER+WSL smoke coverage.
- v1's Python-side `semantic.py` compiles a Lua request and `bridge.lua` executes Lua source; this is **not** the v2 default trust boundary.
- Reuse v1's safe GUID resolution, conservative MIDI source guards, prevalidation, cleanup and tests where applicable; port request validation/dispatch into Lua with explicit whitelist.
- v1 external CLI may remain for compatibility, but v2 has a distinct JSON protocol; adapters must opt in deliberately.

## Specifications (read in order)
1. [Architecture](ARCHITECTURE.md) — ownership and lifecycle.
2. [File IPC](IPC.md) — path, on-disk protocol, crash/timeout contract.
3. [Semantic API](API.md) — wire methods, data model, validation.
4. [Implementation roadmap](ROADMAP.md) — vertical slices and issue dependencies.
5. [Testing](TESTING.md) — proof and DoD.
6. [Design decisions / open questions](DECISIONS.md) — scope and non-goals.
7. [Existing-code audit](REVIEW.md) — what to reuse/change.

## Top-level dependency chain
REAPER Action Loader → Runtime (defer loop) → File IPC → Dispatcher (registry and validation) → Execution guard (Undo, cleanup) → Semantic API → REAPER adapter. Only the adapter calls raw REAPER editing APIs; read-only runtime hooks may use REAPER scheduling and directory enumeration.

## First deliverable
From a separate local client, send JSON `system.ping`, then `project.inspect`, then `track.create` with a fresh expected snapshot, inspect again and undo in REAPER. Must pass with bundled Lua and no Python ReaScript. No MIDI until that slice works.

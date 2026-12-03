# Milestones, ordering and scope discipline

The user wants Codex to implement, not to perpetually redesign. This is the execution plan; GitHub issues define the small changes. Prioritize the *vertical slice*.

## M0 — specifications & test harness
- Commit spec, instructions and issue list on branch v2 (this change).
- Introduce tests/v2/ with Lua 5.4 mock harness; choose one pure-Lua JSON codec, commit its license; verify strict duplicate-key, empty array/object and UTF-8 behavior.
- Write migration/risk notes; identify OS-specific filesystem constraints by tests. Do not spend a sprint building generalized schema generation.

## M1 — working protocol + edit slice (release gate)
1. Minimal action loader and runtime lifecycle; no business logic in loader.
2. File IPC JSON wire, distinct v2 queue, bounded reads, claim/publish, timeout/unknown.
3. Dispatcher registry and narrow validation + safe structured errors; system.ping.
4. Project/track REAPER adapter, snapshot and GUID resolution; project.inspect + track.list.
5. Execution guard/Undo and track.create/rename/set_volume.
6. End-to-end mock tests, manual real REAPER GUI on available OS, run v1 regression tests.
**Exit criterion:** send ping; inspect active project; create a track with expected snapshot; observe GUID; inspect updated state; undo one step; observe previous state; invalid/stale/replayed inputs cause no duplicate edit.

## M2 — useful musical semantics
- Item and take inspection/creation, MIDI note list/insert/transpose/delete; QN/seconds conversion; looped/pooled source guards; non-destructive tests.
- FX list/add/set_parameter with normalized values; disabled/missing/plugin edge cases.
- Method introspection, CLI examples, basic batching if justified by end-to-end use cases. Each domain gets a separate PR.
**Exit criterion:** create a small MIDI clip and edit notes using v2 JSON without raw Lua; inspect and undo; safe error on unavailable plugin/unsupported media.

## M3 — usable release
- Cross-platform smoke testing Windows/macOS/Linux including Unicode paths (record what is actually available); WSL path mapping only when tested.
- Document installation, manual start/stop, v1 coexistence/migration, error recovery, examples and troubleshooting.
- Optional MCP stdio adapter can use the same method registry's schemas, but must not delay v2 working core. No remote listener or compulsory Python runtime.
- Review security and versioning; release notes and minimum REAPER version validated by tests.

## Non-goals before M1 completion
- Arbitrary Lua execution through v2 IPC, network RPC, custom authentication server.
- Perfect exactly-once semantics, transactional rollback, nested Batch, job scheduler, async REAPER edits.
- Broad ReaScript wrapping, plugin parameter semantic guessing, automated DAW content generation as an M1 test.
- Fully generic JSON Schema compiler, plugin host emulation, persistent note IDs.

## Issue / PR conventions
- Issue title: `v2: ...`; body has scope, dependencies, acceptance checks, tests and docs.
- Small PR per issue, linking issue with `Closes #N`. Changes to wire contracts update IPC/API docs and tests in same PR.
- Codex must not mark an issue done solely based on generated code. Tests and at least one human-reviewed REAPER smoke check for behavior touching REAPER are required.
- When parallelizing agents, avoid concurrent edits of runtime.lua or IPC.md; use branches per issue.

## Definition of done for any PR
1. Meets issue's acceptance criteria, no undocumented behavioral changes.
2. Contains automated regression/error tests, and clearly states tests not run.
3. Keeps root v1 operational or has an explicit approved migration PR.
4. No new required native/Python REAPER runtime dependencies.
5. No false claims on undo rollback, IPC atomicity, security or host compatibility.

## GitHub execution board
- [Epic #1](https://github.com/owasikohu/reaperctl/issues/1) tracks overall release gates.
- **First Codex issue:** [#2 — Lua test harness + JSON codec](https://github.com/owasikohu/reaperctl/issues/2). Branch a PR from v2, not main.
- **M1 critical path:** [#3 Loader](https://github.com/owasikohu/reaperctl/issues/3) → [#4 Runtime](https://github.com/owasikohu/reaperctl/issues/4) → [#5 File IPC](https://github.com/owasikohu/reaperctl/issues/5) → [#6 Dispatcher](https://github.com/owasikohu/reaperctl/issues/6) → [#7 Adapter](https://github.com/owasikohu/reaperctl/issues/7) → [#8 Execution](https://github.com/owasikohu/reaperctl/issues/8) → [#9 Track API](https://github.com/owasikohu/reaperctl/issues/9) → [#10 E2E](https://github.com/owasikohu/reaperctl/issues/10). Some independent tasks may overlap; follow each issue's explicit dependencies.
- **M2:** [#11 Time](https://github.com/owasikohu/reaperctl/issues/11), [#12 Item/Take](https://github.com/owasikohu/reaperctl/issues/12), [#13 MIDI](https://github.com/owasikohu/reaperctl/issues/13), [#14 FX](https://github.com/owasikohu/reaperctl/issues/14), [#15 Batch](https://github.com/owasikohu/reaperctl/issues/15).
- **M3:** [#16 Release](https://github.com/owasikohu/reaperctl/issues/16), [#17 optional MCP](https://github.com/owasikohu/reaperctl/issues/17).

The optional MCP stdio adapter is available under `clients/mcp/` as a
separate installation. Its initial four tools are validated through the
official SDK client with a mock Lua host.

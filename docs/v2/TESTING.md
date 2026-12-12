# Verification plan (Codex and human)

## Existing baseline (do not break)
Run `python3 -m unittest discover -s tests -v` from repo root; this exercises the original v1 Python and REAPER bridge mock where Lua 5.4 is present. Existing test suite does not prove v2 correctness. Do not delete it.

## New v2 automated tests
Run `lua5.4 tests/v2/run.lua` from the repository root. The runner fails on a test error and uses a fresh mock host for scheduler tests. It runs outside REAPER. Issue #2 covers the codec and scheduling test seam. Real REAPER and OS-specific IPC behavior are verified at later milestones.
Required levels:
- JSON codec: object vs array, explicit empty [], null sentinel, UTF-8, control chars, duplicate keys, invalid tokens, NaN/Infinity, finite limits, depth/size limits.
- IPC mock FS: two simultaneous client requests and unique IDs, half-written tmp ignored, claimed cannot replay, response publish failure preserves running, stale running never retried, correct response ID, invalid file names ignored.
- Dispatcher: registration conflicts, unknown method, unknown/missing fields, bad number/string/array, handler exception mapping, no executable source.
- Execution: one Undo begin/end for write, zero for read, cleanup attempts even after handler error, failed cleanup enters FAULTED, nested write rejected, stale snapshot rejected without editing.
- Adapter/domain: missing/duplicate GUID, renamed track still resolved, undo and project-revision edge, volume conversions, time conversions when implemented.
- Security: oversized payloads rejected pre-parse; no traceback leaks; request path traversal impossible via ID; arbitrary source cannot be dispatched.
- Regression: original v1 tests keep passing.

## Manual REAPER host smoke checklist
Run in a **new disposable project**; never run destructive tests on an actual composition.
1. Load v2/reaperctl.lua once as a REAPER Action; observe startup log and created v2 IPC dir.
2. Send system.ping and project.inspect through a client writing the documented JSON files.
3. Send track.create with fresh expected snapshot; confirm track exists and GUID/snapshot returned.
4. Confirm track.list, track.rename and track.set_volume reflect UI values; undo a write once.
5. Change project in GUI between inspect and write; confirm CONFLICT with effects=none.
6. Send malformed JSON, partial tmp file, oversized request, duplicate ID: no Lua executed or crash; safe errors.
7. Kill/stop REAPER while a request may be running; after restart confirm stale running is not automatically replayed and data is not duplicated.
8. Restart loader and test stop/re-run behavior; verify two REAPER processes sharing one IPC dir is documented as unsupported.
9. Test paths with spaces/Unicode and host-local Windows/macOS/Linux where machines are available.
10. Check CLI and REAPER see same directory (particularly WSL/Windows). Timeout is marked unknown; clients do not retry mutation automatically.

## Evidence template for PR
- Commands run and pass/fail/skip counts
- Environment: OS, REAPER version, Lua version
- Screenshots or exact observed UI state for manual host checks (when available)
- Unsupported/unverified OS scenarios
- Security or compatibility limitations introduced
Never state Windows/macOS/Linux all tested unless each was exercised.

## M1 end-to-end verification

Run `python3 tests/v2/test_e2e.py` with Lua 5.4 available as `lua5.4` or
specified via `LUA`. This runs the external client and the real Lua transport
against a simulated REAPER host and a temporary Unicode directory. It verifies
the track edit sequence, stale snapshot rejection, and timeout without retry.

On 2026-12-03, Windows REAPER 7.85/x64 with the WSL client answered
`system.ping` and `project.inspect`. In a disposable project tab, a Unicode
track name and GUID came back from create/list, the stale create was rejected
with `CONFLICT` and `effects:none`, and one Undo returned the list to empty.
In a second sequence, create, rename and −6 dB gain each reverted in one Undo.
The original project tab was restored. Native macOS/Linux REAPER and native
Windows client installations were not tested.

## M2 verification

Windows REAPER 7.85/x64 and WSL, 2026-12-03. A disposable tab was used for
each write sequence. QN 3 plus a two-QN duration converted to 1.5–3 seconds
over a 120→60 BPM and 4/4→3/4 boundary. A take PPQ round trip succeeded.
JSON IPC created an eight-QN MIDI item. The item and take lists included
the returned IDs. MIDI list/insert/transpose/delete worked with overlapping
notes of different pitches and channel 16. A mismatched hash was rejected.
Stock ReaSynth insertion and normalized parameter round trip worked.
A missing FX was rejected without editing. One Undo reverted a two-operation
rename/gain batch.

The mock filesystem validates no-replace rename behavior and Unicode names.
Native Windows client operation, macOS/Linux REAPER, restart recovery after
forced process termination, and host behavior with shared MIDI sources
remain to be verified in their respective environments.

## Maintenance audit

GitHub Actions runs the Lua syntax and unit checks, CLI file IPC tests, and v1
regressions on Linux. It uses Lua 5.4 and Python 3.12. Local commands are
`lua5.4 tests/v2/run.lua`, `lua5.4 tests/v2/loader_test.lua`,
`python3 tests/v2/test_e2e.py`, and
`python3 -m unittest discover -s tests -v`. Set `LUA` for Python test runs
if Lua 5.4 is installed under a different executable name.

On 2026-12-04 the audit build answered `describe track.create` and all 18
registered methods through Windows REAPER 7.85/x64 and WSL using an Action
path with spaces and Unicode. A disposable tab passed the track batch, MIDI
delete and FX parameter Undo checks. The original composition's snapshot
was unchanged. Crash recovery, two Windows processes racing to claim a
queue, native Windows CLI, native macOS/Linux REAPER, and shared MIDI sources
were not exercised on the real host. Ownership, invalid files, response
publication failure and restart recovery have mock coverage.

## Diagnostic and media smoke check

1. With the v2 Action stopped and a clean existing queue, run
   `v2/reaperctl doctor`. Expect NO_OWNER without a pending request.
2. Start the Action once over the WSL UNC path. Confirm `doctor` returns
   ready and `describe project.media` includes the page schema.
3. Open a disposable project with two WAV items and one MIDI item. Check
   `project.media` against source properties, then use limit 1 and follow
   next_offset to verify the same GUIDs. Confirm the revision is unchanged.
4. Stop the Action and check that its marker is removed. Simulate stale
   markers only in an isolated test queue.

Windows REAPER 7.86/x64 and WSL were used for the existing UNC directory,
doctor, discovery and WAV metadata checks. Mixed take kinds, hidden owner
markers and denied marker writes have mock coverage.

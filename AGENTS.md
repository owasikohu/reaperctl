# Codex instructions — reaperctl v2 branch

Read docs/v2/README.md, ARCHITECTURE.md, IPC.md, API.md, ROADMAP.md, and TESTING.md before making changes. These documents are the **v2 contract**; if an issue conflicts, discuss it in the PR and update the docs with the chosen resolution.

## Scope and priorities
- Implement one GitHub issue per focused PR; reference the issue and list acceptance criteria in the PR.
- Keep v1 (bridge.lua, semantic.lua, semantic.py, reaperctl.py, existing tests/examples/docs) functional. Do not delete or refactor it without a dedicated migration issue.
- Put new REAPER-side code in v2/reaperctl.lua and v2/lua/reaperctl/. Put v2 tests in tests/v2/. The versioned documents are docs/v2/.
- REAPER-side execution uses **bundled Lua 5.4 only**, no Python ReaScript, LuaSocket, SWS, ReaPack, shelling out, network server, or compiled extension.
- Client language is not part of the REAPER runtime contract. Existing Python 3 stdlib client/test infrastructure may be adapted for v2 but must remain optional to a REAPER installation.
- Reuse tested algorithms from v1 while changing the public transport from executable Lua to structured JSON.
- Never execute a request as Lua source, expose raw reaper.* dispatch, or treat a restricted environment table as a security sandbox.
- Focus on one vertical slice (system.ping → project.inspect → track.list → track.create) before expanding to MIDI, FX, or broad batch support.
- Preserve REAPER's responsiveness: synchronous short requests, bounded work per defer tick, no sleep or blocking read within REAPER.

## Working rules
1. Read the relevant docs and the current v1 code/tests.
2. Add or update tests for normal, invalid-input, and mid-operation failure paths. Test against Lua 5.4 mocks; add a **manual REAPER checklist** when host behavior matters.
3. Keep module responsibilities small; do not add an abstraction without a use in the vertical slice.
4. Mutating commands require an expected snapshot; no name-based implicit target resolution; never auto-retry after unknown execution status.
5. Ensure all Undo/UI-refresh scopes attempt cleanup on error; never claim automatic rollback.
6. Errors returned over IPC must be structured and must not expose traceback, absolute paths, or arbitrary local data.
7. Update docs/v2/API.md or IPC.md whenever changing wire contracts. Add migration notes for behavioral changes.
8. Report tests actually run, tests unavailable, and cross-platform caveats. Do not claim to have tested REAPER GUI in CI.

## Checks
- Legacy regression: `python3 -m unittest discover -s tests -v` (requires Lua 5.4 for full coverage).
- New tests: issue must introduce a documented command in docs/v2/TESTING.md using Lua 5.4 and mocks.
- Manual host smoke tests are required before marking cross-platform operation as verified.

Definition of done: implemented contract, focused tests, graceful error path, documentation/examples, no v1 regression, and PR evidence. Never merge solely because a code-writing agent reports success.

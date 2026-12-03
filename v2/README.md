# reaperctl v2 (planned implementation)

This directory is reserved for the v2 implementation. No v2 runtime is implemented merely by this documentation commit.

- Entry point: v2/reaperctl.lua (single REAPER Action; loader-only)
- Namespaced Lua modules: v2/lua/reaperctl/
- Transport: local file JSON request/response, not executable Lua
- Specifications and acceptance criteria: ../docs/v2/README.md
- v1 PoC remains available in repository root until explicit migration.

Codex: implement the milestone issues in docs/v2/ROADMAP.md in order. Do not treat old bridge.lua as v2 wire-compatible.

## M1 smoke test

Start the Action in REAPER and open a disposable tab for write testing. Run
`python3 v2/client.py system.ping`, then `python3 v2/client.py project.inspect`.
Pass the returned snapshot as `expected` in the JSON argument to
`python3 v2/client.py track.create`, alongside a `name`. Use
`python3 v2/client.py track.list` to verify the track, then Undo once in REAPER
and list again. See [the verification plan](../docs/v2/TESTING.md) for host evidence.

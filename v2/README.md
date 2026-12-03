# reaperctl v2 (planned implementation)

This directory is reserved for the v2 implementation. No v2 runtime is implemented merely by this documentation commit.

- Entry point: v2/reaperctl.lua (single REAPER Action; loader-only)
- Namespaced Lua modules: v2/lua/reaperctl/
- Transport: local file JSON request/response, not executable Lua
- Specifications and acceptance criteria: ../docs/v2/README.md
- v1 PoC remains available in repository root until explicit migration.

Codex: implement the milestone issues in docs/v2/ROADMAP.md in order. Do not treat old bridge.lua as v2 wire-compatible.

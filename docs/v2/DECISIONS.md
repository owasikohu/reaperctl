# Architecture decisions and open questions

## Accepted for v2 implementation
- D-001: REAPER-side Lua 5.4, no Python ReaScript; one bootstrap Action with module-based runtime.
- D-002: Local file IPC with JSON request/response (reaperctl/2), not Lua source code. Preserve v1 separately.
- D-003: Whitelisted Semantic API methods, strict validation; no generic reaper API / Lua eval.
- D-004: In-host sequential synchronous operation, best-effort defer polling. Never block host awaiting client I/O.
- D-005: One Undo block per supported write, optional UI-refresh guard, exception-safe cleanup. **No automatic rollback.**
- D-006: Project edits require expected session snapshot, explicit GUID targets; ambiguous/stale state rejected. Duplicate IDs not proof of exactly-once.
- D-007: No required SWS/ReaPack/LuaSocket/native binary. Vendored pure Lua JSON library allowed with preserved license.
- D-008: Cross-platform portability tested rather than assumed. v1 must continue to work until an intentional migration.
- D-009: Separate IPC directory for v2. One REAPER runtime per directory, not multi-host distributed locking.
- D-010: Early versioned contract is narrow. Schema generators, advanced batch, MCP transport and cross-plugin semantics wait until core is tested.

- D-011: Bundle a repository-maintained pure Lua 5.4 codec under the existing BSD-3-Clause license (included beside the module). The encoder builds on v1 and the decoder implements the strict v2 grammar. This keeps the required validation in one module without maintaining a third-party fork. Plain Lua tables are objects, explicitly tagged tables are arrays, and a sentinel represents JSON null.

## Important corrections to earlier exploratory design
- An IPC session/heartbeat file is **not an atomic lock** and not authentication.
- Using os.rename of complete, unique temp files mitigates partial reads, **not durable exactly-once commits**.
- A time budget measured between requests does not forcibly interrupt an overlong REAPER edit.
- Undo is not a database transaction; partial edits may remain on error.
- One generic REAPER Adapter wrapping every host API is unnecessary; introduce only operations needed by real Semantic methods.
- Do not require a huge collection of JSON Schema documents before there is a stable working slice.
- v1 already contains batch/snapshot logic; review and reuse its tested behavior, not blindly reimplement abstractions.
- Requirement “no Python installation” means no Python dependency **inside REAPER**. Optional external clients may be implemented in Python, JS, Rust, etc.; a packaged client can be considered later.

## Open questions (each requires an explicit issue or ADR if changing protocol)
1. Actual minimum supported REAPER version for Windows/macOS/Linux? Determine from tested host versions, not assumptions.
2. File permissions and unicode paths with REAPER Lua runtime on Windows? Test and document; avoid unsafe fallbacks.
3. Which external client distribution removes installation friction? Implement core independently, then decide.
4. Future MIDI note identity beyond index+revision and hash, and how MIDI source pooling interacts? Investigate with real project fixtures.

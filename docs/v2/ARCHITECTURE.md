# Runtime architecture and component contracts

## Dependency rule
`v2/reaperctl.lua` is the **only REAPER Action**. It resolves its own path, prepends v2/lua/ to package.path, loads reaperctl.runtime, calls start(), and reports synchronous boot failures. No IPC, JSON or editing code in loader. Don't assume working directory.

Suggested **initial** files; split further only when useful:

~~~text
v2/
  reaperctl.lua
  lua/reaperctl/
    runtime.lua          -- owns defer + lifecycle + scheduler
    ipc.lua              -- file transport + request ownership
    json.lua             -- vendored pure Lua 5.4 codec (license included)
    dispatcher.lua       -- explicit method registry, structural validation
    execution.lua        -- edit scope, Undo and error boundary
    adapter.lua          -- minimal REAPER API adapters used by first slice
    semantic/
      project.lua
      track.lua
~~~

Add modules for MIDI, items, takes, FX after the vertical slice; avoid placeholder architecture.

## Responsibilities
| Layer | Does | Never does |
|---|---|---|
| Loader | resolve directory, load runtime, start | poll, JSON, edit |
| Runtime | STARTING/RUNNING/STOPPING/STOPPED/FAULTED, one poll/tick, stop and cleanup | interpret method names, manipulate projects |
| IPC | enumerate, claim, read bounded UTF-8 JSON, publish atomic response, recover orphan files | dispatch methods, execute Lua source |
| Dispatcher | whitelist registry, validate params, format {ok,result/error} | call io.* or dynamically index global reaper |
| Execution | synchronize writes, acquire/close Undo/UI scopes, trap errors, annotate effects | imply ACID or automatic rollback |
| Adapter | resolve GUIDs/project refs, low-level reaper APIs and conversions | multi-step user intent |
| Semantic | higher-level music/edit operations, domain guards | I/O or IPC implementation |

## Lifecycle
- Lua REAPER callback only: initialize once, register atexit, schedule next tick using reaper.defer.
- Poll target: 20 ms when busy and 50 ms when idle **best effort**, not a timer guarantee. Start with **1 request max per tick** and no long blocking wait; measure before optimizing. One edit handler runs synchronously to completion.
- Fatal loop failures: report to REAPER console, transition to FAULTED, best-effort cleanup; avoid silently abandoning Undo/UI refresh. Per-request errors must not kill the loop.
- If user launches same Action twice, rely on documented REAPER Action behavior where possible; v2 MUST not claim a reliable cross-process lock. One Runtime per IPC directory is an explicit v2 requirement; fail closed if a live owner is detected, and document residual race.
- Runtime.stop() handles normal shutdown. REAPER atexit best effort; crash/power loss does not invoke cleanup. The owner marker is checked before dispatch and may require manual recovery after a crash. Simultaneous starts remain unsupported.
- Long, asynchronous, streamed, or deferred semantic operations are out of scope for first release.

## Execution contract
- Reads are not Undoable; editor writes are Undoable when supported; transport.play is a command, not a write transaction.
- Write scope fixes project target; all prevalidation before mutation where feasible; recheck expected snapshot just before write.
- Begin Undo once; close once on success **or failure**. Attempt each cleanup independently if another cleanup throws; if scope cleanup fails, mark FAULTED and refuse subsequent writes.
- Reentrant execution is rejected. No automatic rollback. On errors after execution begins, effect status is `partial` when provable; otherwise `unknown`. Invalid prevalidation yields `none`.
- Do not use time budget as a forced interrupt inside a REAPER API edit.

## Dependency injection / testability
- reaper API passed to adapter; Lua clock/file primitives injectable for tests as needed.
- Dispatcher accepts registered handlers and context; no global module self-start during require.
- Preserve stable test seams; avoid a framework/DI container.

The loader passes its directory, including the trailing path separator, to
`runtime.start(directory)`. Lua 5.4 uses `;` as the
package path separator and `?` as the module name placeholder. The loader
rejects directories containing either character and reports bootstrap failures
in the REAPER console. The standalone loader tests use mock Windows, UNC and
Unix paths. Run `lua5.4 tests/v2/loader_test.lua` from the repository root.

The lifecycle module accepts an injected transport and dispatcher for #4.
Transport exposes `poll(dispatch)` (at most one request) and `close()`.
Production wiring follows in the IPC and dispatcher issues. Delayed callbacks
from an old runtime instance become inert after stop or restart.

Write handlers prepare against the captured active project, then the guard
rechecks its snapshot before opening Undo. The apply callback may mark a
confirmed mutation and register independent cleanup callbacks. The guard
captures the success snapshot after closing Undo and refreshing the view.

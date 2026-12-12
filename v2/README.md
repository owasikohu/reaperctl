# reaperctl v2

Use REAPER's bundled Lua 5.4 Action and an external client to inspect and edit
the active project through local JSON files. The Python client needs Python
only on the client side. Keep this directory intact so the Action can find
its sibling `lua/` directory.

## Start and stop

1. In REAPER, open Actions → Show action list. Use ReaScript → Load and select
   `v2/reaperctl.lua`, then select and run the Action once.
2. Wait for the first response to `python3 v2/client.py system.ping` from the
   repository root. A timeout means the response was unavailable. Check the
   REAPER console for bootstrap failures and verify that both sides see the
   same queue.
3. Stop the Action using REAPER's running-script controls or close REAPER.
   Stop the old instance before reloading the Action after an update.

The default queue is `v2/.reaperctl-ipc/` beside the Action. Set
`REAPERCTL_IPC_DIR` in REAPER's launch environment to change it. On the client,
use the same variable or `--ipc-dir` with the local spelling of the shared
directory. On Windows with WSL, REAPER can load the Action via the UNC path
printed by `wslpath -w v2/reaperctl.lua`. The WSL client uses the Linux path
to the same files. Keep the queue user-private and assign one runtime per
queue. Paths containing a semicolon or question mark cannot be used as
the Action's module directory.

## Diagnose the connection and check imported media

From the repository root run the following commands.

~~~sh
v2/reaperctl doctor --timeout 2
v2/reaperctl project.inspect
v2/reaperctl project.media
v2/reaperctl project.media '{"offset":100,"limit":100}'
~~~

`doctor` checks the local queue and production owner marker before sending
one ping. A ready result confirms the runtime answered. For `NO_QUEUE` or
`NO_OWNER`, check the shared directory and whether the v2 Action is running.
A marker alone can survive a crash. On timeout check the REAPER console
and path mapping before restarting. The command never starts REAPER or
removes an owner marker. See [IPC recovery](../docs/v2/IPC.md).

`project.media` reports active take metadata for up to 100 items by default.
Follow `next_offset` while `has_more` is true. Match the track GUIDs with
`track.list`. For WAV stems check the channel count, sample rate and source
length. These fields cannot confirm audible playback.

## Verify the connection

Use a disposable project tab for edits. Run each example after the previous
one completes.

~~~sh
python3 v2/client.py system.ping
python3 v2/client.py system.list_methods
python3 v2/client.py project.inspect
python3 v2/client.py track.list
~~~

Copy the project snapshot into `expected` and send a create request, replacing
both placeholder values first.

~~~sh
python3 v2/client.py track.create '{"name":"IPC test","expected":{"project_id":"<copied ID>","revision":0}}'
python3 v2/client.py track.list
~~~

Check the returned GUID in the list. In REAPER, Undo once and run the list
again to confirm the track disappeared. For MIDI, create an item on a track
using `item.create_midi` with a project position and a duration, then send
`midi.notes.insert` using the returned take and item GUIDs. Read the method
schemas in the [Semantic API](../docs/v2/API.md).

## Running alongside v1

| Task | v1 | v2 |
|---|---|---|
| Transport | Root CLI and `.reaper-agent/` | `v2/client.py` and `v2/.reaperctl-ipc/` |
| Read project or tracks | `inspect`, `query` | `project.inspect`, `track.list` |
| Write | `edit` action bundles | Named methods with `params.expected` |
| Volume | Linear gain | Tagged dB or silence |
| MIDI time/channel | Project seconds, channel 0–15 | Tagged position/duration, channel 1–16 |
| Arbitrary ReaScript | v1 `exec` | Use the REAPER Action UI or explicit v1 workflow |

After a timeout, inspect before deciding whether to issue another edit.
The client cancels its own pending request when possible. Running files can
mean the edit already happened. The runtime does not replay them. Stop the
runtime before manually examining or removing abandoned artifacts. See the
[IPC protocol](../docs/v2/IPC.md) for details.

The tested host is Windows REAPER 7.85/x64 with a WSL client, including a
Unicode queue path. Linux Lua 5.4.6 with mocks covers automated tests.
Native Windows clients and native macOS/Linux REAPER remain unverified.
See the [verification plan](../docs/v2/TESTING.md) for commands and evidence.

## CLI for Codex and OpenCode

Use `v2/reaperctl` from the repository root on POSIX. On Windows run
`python v2/client.py` with the same arguments.

~~~sh
v2/reaperctl ping
v2/reaperctl methods
v2/reaperctl describe track.create
v2/reaperctl call project.inspect
v2/reaperctl call track.create request.json
v2/reaperctl call track.list - < page.json
~~~

The JSON file or stdin contains the method's **params object**. Inline JSON
and the legacy `python3 v2/client.py METHOD [JSON|-]` form remain supported.
The CLI writes one JSON reply to stdout. Exit codes are 0 for success, 1 for
method or transport failure, 2 for command-line input errors on stderr, 124
for timeout and 130 for Ctrl-C.

Read `describe` and inspect the active project before writing. For an edit,
copy the current snapshot into `expected` and use the returned GUIDs. On
`CONFLICT`, inspect again and check that the requested edit still applies.
After a timeout or an error with `effects: "unknown"` or `"partial"`, inspect
the project before deciding how to recover. Undo is available in REAPER.

If the runtime fails to start after a crash, stop all instances using the
queue, examine pending/running/response files, and remove the stale
`runtime.owner` marker before restarting. See the [IPC protocol](../docs/v2/IPC.md)
for startup behaviour and the filesystem trust boundary.

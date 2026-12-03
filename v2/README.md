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

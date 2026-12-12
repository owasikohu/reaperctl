# v2 Semantic API contract (version 0.1)

Wire envelope defined in IPC.md; this file governs method names, params/result semantics and errors. See TESTING.md for implementation verification. A focused initial API is better than mimicking every REAPER function.

## Invariants
- Method names are statically registered `domain.verb`; no arbitrary Lua, raw `reaper.*` or auto-generated methods.
- Semantic API uses GUIDs, not track names, as mutation selectors. Track names may duplicate. No implicit name-based resolution.
- All state-changing project edits require a current `params.expected` snapshot. Read inspect/query first; check before mutation. Project state change count is a best-effort optimistic guard, **not** a lock for plugin state/Undo history.
- REAPER object pointers never cross IPC. No stable IDs for individual MIDI notes; use indices only with freshness checks.
- JSON numbers finite, strings valid UTF-8, booleans strict, unknown fields rejected. Results contain stable explicit field names; no raw REAPER userdata or functions.
- Return errors as `{code,message,effects,details?}`; never send stack traces. `effects` = `none|partial|unknown` on failure, and `unknown` conservatively if mutation might have started.

## Stage M1 methods (implement these first)
| Method | Params | Result | Mode |
|---|---|---|---|
| `system.ping` | {} | {status, protocol, session_id} | read |
| `system.list_methods` | {} | {methods:[{name,description,mode}]} | read |
| `project.inspect` | {} | {snapshot, name, track_count, bpm, time_signature} | read |
| `track.list` | {limit?,offset?} | {snapshot,rows,offset,limit,has_more,next_offset?} | read |
| `track.create` | {expected,name} | {track_id,snapshot} | write |
| `track.rename` | {expected,track_id,name} | {track_id,snapshot} | write |
| `track.set_volume` | {expected,track_id,volume} | {track_id,snapshot} | write |

Snapshot: `{"project_id":"<opaque current-session identifier>","revision":0}`. ID is not persisted across REAPER sessions; revision comes from REAPER state change counter. Scope first release to **active project**, reject unsupported cross-project requests. Include snapshot in read results and successful edits.

Volume: `{"unit":"db","value":-6.0}` or `{"unit":"silence"}`; silence is linear gain 0, not track mute. Conversion to REAPER linear D_VOL occurs inside adapter. Limit finite dB range via documented validation and tests, not guessed default.
Pagination: offset integer >= 0, limit default 100, bounded <= 1000. Empty `rows` serializes as [] not {}.
IDs: externally `track_id` is a GUID; internally resolve each request and validate pointers; don't cache across Undo. `track.create` appends by default and allows duplicate names.

## Stage M2 methods — specify schema in each corresponding PR before implementing
- `item.list`, `item.create_midi`, `take.list`
- `midi.notes.list`, `midi.notes.insert`, `midi.notes.transpose`, `midi.notes.delete`
- `fx.list`, `fx.add`, `fx.set_parameter`
- `transport.get_state`, `transport.play`, `transport.stop` (commands, no edit Undo)
- Additional high-level composite methods only after a real music-making use case tests them.

MIDI insert draft:
~~~json
{
  "method":"midi.notes.insert",
  "params":{
    "expected":{"project_id":"proj-1","revision":3},
    "item_id":"{ITEM-GUID}",
    "take_id":"{TAKE-GUID}",
    "notes":[{"pitch":60,"velocity":100,"channel":1,"start":{"unit":"qn","origin":"project","value":0},"duration":{"unit":"qn","value":1}}]
  }
}
~~~
Positions and durations are different types. Units in v2: seconds and project QN; internal MIDI PPQ only inside adapter. Explicitly distinguish project and item origin. Time conversion depends on tempo map and start position; do not convert durations independently of position. MIDI external channel 1–16, adapter 0–15, pitch 0–127, velocity 1–127. Preserve v1's conservative restrictions for pooled/looped/file-backed MIDI until independently tested.

FX: start with track main FX chain. Never promise a plugin exists; fail with unsupported/not-found. normalized parameter 0..1; no assumption of linear Hz mapping. FX identity includes owning track and FX GUID. Keep Take FX, input FX, FX containers out of initial scope.

## Error taxonomy
`INVALID_REQUEST`, `INVALID_PARAMS`, `METHOD_NOT_FOUND`, `RESOURCE_NOT_FOUND`, `CONFLICT`, `UNSUPPORTED`, `EXECUTION_FAILED`, `INTERNAL_ERROR`, `BUSY`. Validation errors before writing have effects=none. If write started and fails, effects=partial only if known, else unknown. Transport failures are distinct from handler errors.

## Batch & transactions
Do **not** ship generic batch in M1. Implement small single-method write calls first; one Undo block per write. Later `system.batch` must validate before write, group Undo once, stop on first execution error, return per-operation progress; it is never automatic rollback. No arbitrary script-based batch. No nested execution by default.

## v1 migration notes
v1 sends runnable Lua and uses project seconds and linear volume, MIDI channels 0–15; v2 sends JSON methods, supports tagged time, dB/silence volume, and channels 1–16. The wire/API are NOT interchangeable. Keep v1 tests intact and add explicit conversion examples when v2 features land.

System methods accept an empty object. Discovery lists currently registered
methods sorted by name. The runtime generates a fresh session ID when started.

`project.inspect` reports BPM and `time_signature:{numerator,denominator}`
at project time zero. `track.list` returns ordinary project tracks in arrange
order as `{track_id,name,volume}`. Project IDs are opaque values assigned by
the running adapter and retained for the runtime session.

Track writes accept names of 1–4096 UTF-8 bytes without NUL. The initial edit
range for dB is −120 through +12 inclusive. Silence sets linear gain to zero
and preserves the mute setting. A failed rename after insertion reports
`partial` and leaves the new track available to ordinary REAPER Undo.

Positions use `{unit:"seconds"|"qn",origin:"project"|"item",value:number}`
with finite nonnegative values. Item-relative positions offset from the start
of the resolved item, including in QN. Durations use `{unit,value}` with a
finite strictly positive value. Duration units can differ from position units.
QN durations add to the starting QN before conversion back to seconds, so
crossing a tempo change uses both tempos. Time signature changes do not reset
QN. Negative positions and bar/beat coordinates are outside this API.

`item.list` takes `track_id`, and `take.list` takes `item_id`. Both accept
the track-list pagination fields and return a snapshot. Item rows include
`item_id` and tagged `start`/`duration` in seconds. Take rows include
`take_id,name,midi,active`. Items with no takes return an empty take list.

`item.create_midi` takes `expected,track_id,start,duration` with project
origin and endpoints within the first 24 hours. It creates a fresh empty
in-project take with loop source disabled and returns `item_id,take_id,snapshot`.

MIDI methods require `item_id,take_id`. `midi.notes.list` accepts standard
pagination and returns `rows,hash,snapshot` plus page metadata. Each row has
zero-based `index`, pitch, velocity, channel, selected, muted, and tagged
project seconds start/duration. `insert` accepts `expected,notes` with 1–1000
notes shaped as in the example. `transpose` takes
`expected,hash,indices,semitones` and `delete` takes `expected,hash,indices`.
Indices must be distinct, and hashes come from a fresh list call for the same
take. Successful mutations return `count,snapshot`. Query again after edits.
MIDI sorting is attempted even after a partial failure.

`fx.list` takes `track_id` and standard pagination. Its rows include
`fx_id,name,enabled,parameter_count,container`. With an additional `fx_id`,
it pages that plugin's parameters as `{index,name,value}` with normalized
values. `fx.add` takes `expected,track_id,name` where name must match a single
installed plugin's full format-prefixed name. Browser selection and chain
shortcuts are outside this method. `fx.set_parameter` takes
`expected,track_id,fx_id,parameter,value`. Parameter indices start at zero.
Containers may appear in summaries and are excluded from parameter operations.
Successful writes return the FX GUID and a fresh snapshot.

After M1, `system.batch` accepts `{expected,operations}` with 1–32 entries
`{method,params}`. The initial allowlist is `track.rename` and
`track.set_volume`. Operation params match the individual methods with
`expected` supplied once at the batch level. Use existing GUIDs throughout.
Operations run in order under one Undo block. Success returns
`{applied_count,results,snapshot}`. A target preflight failure or an apply
failure supplies `error.details.applied_count` and zero-based
`operation_index`. If cleanup fails, the execution error takes precedence.
The first failure stops the batch. Previous successful edits can remain.

### Discovery

`system.list_methods` returns a `schema` for each built-in method. Its
`required` and `optional` maps associate field names with types and limits.
`result` describes the response shape. The schemas are compact descriptions,
with nested types documented here. Validation remains in each Lua handler.

- `snapshot` is `{project_id,revision}` copied from a current read.
- A page contains `rows,offset,limit,has_more,snapshot` and optional `next_offset`.
- `position` and `duration` use the tagged time types documented above.

Use `reaperctl describe METHOD` to retrieve one method from the live registry.

### project.media

Read-only active project item page in REAPER project item order. Accepts
the same optional offset and limit as `track.list`. Each row includes
`track_id,item_id,kind`. The kind is `empty` for no active take, `midi` for
a MIDI take, `no_source` for a non-MIDI take without a source pointer, or
`source` for other sources. All rows with an active take include `take_id`.
Source rows include `channels`, `sample_rate` in Hz and the full source
`length:{value,unit}` in seconds or qn, independent of item trims. Values
come directly from REAPER and can be zero for unavailable metadata. No
file paths are returned. Metadata alone cannot establish playback or disk
availability. Compare snapshots across pages if the project may change.

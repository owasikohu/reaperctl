# v2 File IPC protocol (reaperctl/2)

This is a **new**, intentionally incompatible wire protocol. v1's request-*.lua never enters v2 and v2 never loads executable source from requests. Keep v1 and v2 queues separate.

## Directory & request ownership
- A single local shared directory used by one REAPER runtime and one or more clients. Default: `v2/.reaperctl-ipc/` relative to loader, override `REAPERCTL_IPC_DIR` where visible to REAPER; clients may pass an explicit path. The two paths MUST identify the same actual directory (including Windows/WSL mapping).
- `REAPERCTL_IPC_DIR` and REAPER_AGENT_DIR are distinct. Do not fall back to the v1 dir. Directory must be user-private; no shared untrusted network filesystem is supported.
- Top-level files: `request-<id>.json` (pending), `running-<id>.json` (claimed), `response-<id>.json` (done), `request-<id>.tmp` and `response-<id>.tmp` (unpublished), `session.json` (diagnostic). Keep v1-like **flat** layout for minimal portability and compatibility with reaper.EnumerateFiles.
- `id` is 32 lowercase hex characters generated with cryptographically secure client randomness (e.g. UUIDv4 hex). Treat IDs as identifiers, **not** authorization tokens. Validate file names strictly; never trust payload IDs for path construction.
- Runtime accepts only JSON requests and ignores unknown/temporary filenames. Request JSON id must exactly equal filename id. Never overwrite an existing final filename.
- Writer writes a unique tmp file in the same directory, flushes/closes/checks errors, then renames to its unique final name. Readers only read final names. Same-filesystem rename is a publication boundary; this is **not a crash-durable transaction**. Verify Windows rename behavior on host.

## Envelope
~~~json
{"protocol":"reaperctl/2","id":"0123456789abcdef0123456789abcdef","method":"system.ping","params":{}}
~~~
Success:
~~~json
{"protocol":"reaperctl/2","id":"0123456789abcdef0123456789abcdef","ok":true,"result":{"status":"ready"}}
~~~
Failure:
~~~json
{"protocol":"reaperctl/2","id":"0123456789abcdef0123456789abcdef","ok":false,"error":{"code":"METHOD_NOT_FOUND","message":"Unknown method","effects":"none"}}
~~~
- Exactly one of result/error. Reject unknown top-level request fields, missing/wrong types, duplicate JSON keys, UTF-8 failures, BOM if unsupported, NaN/Infinity, deeply nested inputs, huge values. Malformed but correctly named request gets a safe structured failure response if possible.
- v2 limits: requests 1 MiB, responses 8 MiB, nested JSON depth 64, at most one request executed per REAPER defer callback. Limits are implementation/benchmark targets; use bounded reads before JSON decode. Reject oversized requests before processing.
- The Lua codec rejects a UTF-8 BOM, malformed UTF-8, isolated surrogate escapes, and duplicate decoded keys. Container depth starts at 1 for a root object or array. Numbers use Lua 5.4 integer/float precision, so applications requiring exact larger integers should use strings.
- IPC owns protocol/id and serialized response. Dispatcher returns only `{ok=true,result=...}` or `{ok=false,error=...}`, with no knowledge of filenames.

## State transitions / cancellation
1. Client publishes pending request.
2. Runtime enumerates (invalidate directory cache with reaper.EnumerateFiles(path,-1) where needed); deterministic lexical order **among requests it sees**, not strict FIFO between clients.
3. Runtime renames pending → running before decoding/execution.
4. Runtime calls Dispatcher once, publishes response via temp → final, then removes running. If publish fails, **preserve running**, report fault, do not re-execute.
5. Client reads/validates response ID/protocol/status, deletes its own response after reading.
6. Client timeout: may remove **only its still-pending own request**, never a running request. **Timeout is not proof of failure.** No automatic retry of potentially mutating calls.
7. Startup recovery: orphan running files are quarantined/left for manual inspection and **NEVER automatically replayed**; response files may remain for retrieval; tmp files may be old. TTL cleanup must not violate known pending or execution uncertainty.
8. Duplicate IDs: fail closed if existing pending/running/response is found; there is **no global exactly-once guarantee** after cleanup or crashes. Implement explicit conflict checks and collision tests.

## Sessions / liveness / security
- session.json may carry protocol, session_id, started_at, status, and last tick timestamp. Treat it as a hint; heartbeat can lag if REAPER is busy. A ping response proves some runtime answered, not exclusive ownership.
- Single instance per directory is an operational prerequisite. Do not advertise session.json or ExtState as an atomic lock. Multi-process and cross-filesystem atomicity are out of scope.
- Any process able to write here can request permitted REAPER edits. Local filesystem permissions are the trust boundary; never expose arbitrary Lua execution by default. Do not disclose full traceback/paths to clients.
- Error stages: request not accepted → none; after claimed or edited but response missing → UNKNOWN; if Dispatcher reports effects, preserve it. Never silently treat UNKNOWN as failed.

When a pending ID already has an associated running file, final response or
unpublished response, the transport leaves the pending file untouched. Inspect
the artifacts after stopping the runtime. This preserves the original response
and avoids assigning two outcomes to one ID. The collision check assumes the
documented single consumer and cooperating clients. A missing response after
claim remains unknown.

# Optional reaperctl MCP adapter

Start the REAPER v2 Action as described in the [installation guide](../../v2/README.md).
On the client machine, install the official MCP Python SDK into a separate
environment from the repository root.

~~~sh
python3 -m venv /tmp/reaperctl-mcp
/tmp/reaperctl-mcp/bin/python -m pip install -r clients/mcp/requirements.txt
~~~

Configure your MCP client's stdio server command as the absolute path to that
environment's Python executable. Give it the absolute path to
`clients/mcp/server.py` as the first argument and optional `--ipc-dir PATH`
and `--timeout SECONDS` arguments. Paths are interpreted on the client machine.

The four tools are `system_ping`, `project_inspect`, `track_list`, and
`track_create`. For a write, take the expected snapshot from a fresh inspect.
Tool failures return the v2 request ID and structured error, including effect
status when known. Timeout does not cause an automatic retry.

Run `LUA=/path/to/lua5.4 /tmp/reaperctl-mcp/bin/python clients/mcp/test_stdio.py` to
test discovery and edit/error handling through the SDK and a mock host.
The adapter uses the SDK for [stdio and lifecycle](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports)
and [tool messages](https://modelcontextprotocol.io/specification/2025-11-25/server/tools).
REAPER continues using its original Lua Action and JSON file queue.

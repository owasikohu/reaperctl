#!/usr/bin/env python3
"""Optional stdio MCP adapter for a private local reaperctl v2 queue."""
from pathlib import Path
import argparse
import asyncio
import json
import math
import os
import sys

from mcp.server.fastmcp import FastMCP
from mcp.server.fastmcp.exceptions import ToolError
from pydantic import BaseModel, Field
from typing import Annotated, Any

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'v2'))
from client import call


class Snapshot(BaseModel, extra='forbid'):
    project_id: Annotated[str, Field(min_length=1, max_length=4096)]
    revision: Annotated[int, Field(strict=True, ge=0, le=2**53-1)]


def build_server(directory, timeout):
    server = FastMCP('reaperctl-v2')

    async def request(method, params):
        reply, status = await asyncio.to_thread(call, directory, method, params, timeout)
        if status:
            raise ToolError(json.dumps({'request_id': reply['id'], 'error': reply['error']},
                                       ensure_ascii=True))
        return reply['result']

    @server.tool(structured_output=True)
    async def system_ping() -> dict[str, Any]:
        """Check whether the REAPER v2 runtime is ready."""
        return await request('system.ping', {})

    @server.tool(structured_output=True)
    async def project_inspect() -> dict[str, Any]:
        """Read the active project and its current edit snapshot."""
        return await request('project.inspect', {})

    @server.tool(structured_output=True)
    async def track_list(
        limit: Annotated[int, Field(strict=True, ge=1, le=1000)] = 100,
        offset: Annotated[int, Field(strict=True, ge=0, le=2**53-1)] = 0,
    ) -> dict[str, Any]:
        """Read a page of ordinary tracks in arrange order."""
        return await request('track.list', {'limit': limit, 'offset': offset})

    @server.tool(structured_output=True)
    async def track_create(
        expected: Snapshot,
        name: Annotated[str, Field(min_length=1, max_length=4096)],
    ) -> dict[str, Any]:
        """Append a track using the snapshot from a fresh project inspection."""
        if '\0' in name or len(name.encode('utf-8')) > 4096:
            raise ToolError('Track name must fit within 4096 UTF-8 bytes without NUL.')
        return await request('track.create', {'expected': expected.model_dump(), 'name': name})

    return server


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--ipc-dir', type=Path, default=Path(
        os.environ.get('REAPERCTL_IPC_DIR') or ROOT / 'v2' / '.reaperctl-ipc'))
    parser.add_argument('--timeout', type=float, default=5)
    args = parser.parse_args()
    if not math.isfinite(args.timeout) or args.timeout <= 0:
        parser.error('timeout must be finite and positive')
    build_server(args.ipc_dir, args.timeout).run(transport='stdio')


if __name__ == '__main__':
    main()

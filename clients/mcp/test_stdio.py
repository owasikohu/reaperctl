"""Integration test using the official MCP stdio client and a mock Lua host."""
import asyncio
import os
from pathlib import Path
import sys
import tempfile
import unittest

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

ROOT = Path(__file__).resolve().parents[2]


class AdapterTests(unittest.IsolatedAsyncioTestCase):
    async def test_discovery_edit_errors_and_timeout(self):
        with tempfile.TemporaryDirectory() as directory:
            lua = os.environ.get('LUA', 'lua5.4')
            host = await asyncio.create_subprocess_exec(
                lua, str(ROOT/'tests/v2/mock_ipc_host.lua'), str(ROOT), directory,
                stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE)

            async def drive():
                while True:
                    host.stdin.write(('|'.join(p.name for p in Path(directory).iterdir())+'\n').encode())
                    await host.stdin.drain()
                    if await host.stdout.readline() != b'tick\n':
                        raise RuntimeError('Mock host stopped')
                    await asyncio.sleep(.01)

            driver = asyncio.create_task(drive())
            server = StdioServerParameters(
                command=sys.executable, args=[str(ROOT/'clients/mcp/server.py'),
                                               '--ipc-dir', directory, '--timeout', '.4'])
            try:
                async with stdio_client(server) as (read, write):
                    async with ClientSession(read, write) as client:
                        await client.initialize()
                        tools = await client.list_tools()
                        self.assertEqual({t.name for t in tools.tools},
                                         {'system_ping','track_list','project_inspect','track_create'})
                        self.assertIn('maximum', next(t for t in tools.tools if t.name == 'track_list').inputSchema['properties']['limit'])
                        self.assertTrue((await client.call_tool('exec', {})).isError)
                        self.assertTrue((await client.call_tool('track_list', {'limit': 1001})).isError)
                        inspected = await client.call_tool('project_inspect', {})
                        self.assertFalse(inspected.isError, inspected)
                        snapshot = inspected.structuredContent['snapshot']
                        edit = {'name': '音楽', 'expected': snapshot}
                        self.assertFalse((await client.call_tool('track_create', edit)).isError)
                        stale = await client.call_tool('track_create', edit)
                        self.assertTrue(stale.isError)
                        self.assertIn('CONFLICT', stale.content[0].text)
                        listing = await client.call_tool('track_list', {})
                        self.assertEqual(listing.structuredContent['rows'][0]['name'], '音楽')
                        driver.cancel()
                        timed_out = await client.call_tool('system_ping', {})
                        self.assertTrue(timed_out.isError)
                        self.assertIn('TIMEOUT', timed_out.content[0].text)
            finally:
                driver.cancel()
                await asyncio.gather(driver, return_exceptions=True)
                host.stdin.close()
                await asyncio.wait_for(host.wait(), timeout=3)


if __name__ == '__main__':
    unittest.main()

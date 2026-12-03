import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'v2'))
from client import call


class FileProtocolTests(unittest.TestCase):
    def test_timeout_only_cancels_pending_and_never_retries(self):
        with tempfile.TemporaryDirectory() as path:
            directory = Path(path)
            reply, status = call(directory, 'track.create', {}, timeout=.02)
            self.assertEqual(status, 124)
            self.assertEqual(reply['error']['effects'], 'unknown')
            self.assertEqual(list(directory.iterdir()), [])

    def test_client_runtime_and_track_edit(self):
        with tempfile.TemporaryDirectory(prefix='音楽 queue ') as path:
            directory = Path(path)
            lua = os.environ.get('LUA', 'lua5.4')
            with subprocess.Popen([lua, str(ROOT/'tests/v2/mock_ipc_host.lua'), str(ROOT), path],
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as host:
                def tick():
                    host.stdin.write('|'.join(p.name for p in directory.iterdir()) + '\n')
                    host.stdin.flush()
                    self.assertEqual(host.stdout.readline(), 'tick\n')

                def request(method, params=None, success=True):
                    cmd = [sys.executable, str(ROOT/'v2/client.py'), method,
                           json.dumps(params or {}), '--ipc-dir', path, '--timeout', '2']
                    with subprocess.Popen(cmd, stdout=subprocess.PIPE, text=True) as client:
                        while client.poll() is None:
                            tick()
                            time.sleep(.01)
                        response = json.load(client.stdout)
                    self.assertEqual(response['ok'], success, response)
                    return response.get('result', response.get('error'))

                try:
                    self.assertEqual(request('system.ping')['status'], 'ready')
                    before = request('project.inspect')
                    self.assertEqual(before['track_count'], 0)
                    self.assertEqual(request('track.list')['rows'], [])
                    edit = {'name': '検証', 'expected': before['snapshot']}
                    track = request('track.create', edit)
                    self.assertEqual(request('track.list')['rows'][0]['track_id'], track['track_id'])
                    self.assertEqual(request('track.create', edit, False)['code'], 'CONFLICT')
                    self.assertEqual(request('project.inspect')['track_count'], 1)
                finally:
                    host.stdin.close()


if __name__ == '__main__':
    unittest.main()

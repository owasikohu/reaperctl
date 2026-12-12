import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'v2'))
from client import call, diagnose, parse_json


class FileProtocolTests(unittest.TestCase):
    def test_doctor_checks_queue_and_does_not_remove_stale_marker(self):
        with tempfile.TemporaryDirectory() as path:
            directory = Path(path)
            self.assertEqual(diagnose(directory/'missing', .02)[0]['error']['code'], 'NO_QUEUE')
            self.assertEqual(diagnose(directory, .02)[0]['error']['code'], 'NO_OWNER')
            marker = directory / 'runtime.owner'
            marker.write_bytes(b'original')
            reply, status = diagnose(directory, .02)
            self.assertEqual(status, 124)
            self.assertIn('Owner marker', reply['error']['message'])
            self.assertEqual(marker.read_bytes(), b'original')
            self.assertEqual(list(directory.iterdir()), [marker])

    def test_strict_cli_json(self):
        for raw in (b'{"x":1,"x":2}', b'{"x":NaN}', b'{"x":1e999}', b'"\xff"'):
            with self.subTest(raw=raw), self.assertRaises(ValueError):
                parse_json(raw)

    def test_timeout_only_cancels_pending_and_never_retries(self):
        with tempfile.TemporaryDirectory() as path:
            directory = Path(path)
            reply, status = call(directory, 'track.create', {}, timeout=.02)
            self.assertEqual(status, 124)
            self.assertEqual(reply['error']['effects'], 'unknown')
            self.assertEqual(list(directory.iterdir()), [])

    def test_response_symlink_is_not_followed(self):
        with tempfile.TemporaryDirectory() as path:
            directory = Path(path)
            target = directory / 'target'
            target.write_text('private data', encoding='utf-8')
            response = directory / ('response-' + 'a'*32 + '.json')
            import client
            original = Path.rename

            def publish(src, dst):
                result = original(src, dst)
                response.symlink_to(target)
                return result

            with patch.object(client.uuid, 'uuid4', return_value=type('ID', (), {'hex':'a'*32})()), \
                 patch.object(Path, 'rename', publish):
                reply, code = call(directory, 'system.ping', {})
            self.assertEqual(code, 1)
            self.assertEqual(reply['error']['effects'], 'unknown')
            self.assertTrue(response.is_symlink())
            self.assertEqual(target.read_text(encoding='utf-8'), 'private data')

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

                def request(method, params=None, success=True, arguments=None):
                    cmd = [sys.executable, str(ROOT/'v2/client.py'),
                           *(arguments or [method, json.dumps(params or {})]),
                           '--ipc-dir', path, '--timeout', '2']
                    with subprocess.Popen(cmd, stdout=subprocess.PIPE, text=True) as client:
                        while client.poll() is None:
                            tick()
                            time.sleep(.01)
                        response = json.load(client.stdout)
                    self.assertEqual(response['ok'], success, response)
                    return response.get('result', response.get('error'))

                try:
                    self.assertEqual(request(None, arguments=['ping'])['status'], 'ready')
                    (directory / 'runtime.owner').write_bytes(b'mock')
                    self.assertEqual(request(None, arguments=['doctor'])['status'], 'ready')
                    methods = request(None, arguments=['methods'])['methods']
                    self.assertTrue(all('schema' in method for method in methods))
                    schema = request(None, arguments=['describe', 'track.create'])['schema']
                    self.assertIn('expected',schema['required'])
                    before = request('project.inspect')
                    self.assertEqual(before['track_count'], 0)
                    self.assertEqual(request('track.list')['rows'], [])
                    edit = {'name': '検証', 'expected': before['snapshot']}
                    params_path = directory / 'parameters.json'
                    params_path.write_text(json.dumps(edit),encoding='utf-8')
                    track = request(None, arguments=['call','track.create',str(params_path)])
                    self.assertEqual(request('track.list')['rows'][0]['track_id'], track['track_id'])
                    self.assertEqual(request('track.create', edit, False)['code'], 'CONFLICT')
                    self.assertEqual(request('project.inspect')['track_count'], 1)
                finally:
                    host.stdin.close()


if __name__ == '__main__':
    unittest.main()

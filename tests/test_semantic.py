import json
from pathlib import Path
import subprocess
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import semantic
from test_bridge import BridgeHarness, LUA, ROOT


class ValidationTests(unittest.TestCase):
    def test_invalid_requests_never_reach_transport(self):
        requests = [
            ('inspect', {'fx': 1}), ('inspect', {'surprise': True}),
            ('query', {'kind': 'notes'}), ('query', {'kind': 'fx'}),
            ('query', {'kind': 'notes', 'selection': True, 'item_guid': '{I}'}),
            ('query', {'kind': 'tracks', 'limit': 1001}),
            ('query', {'kind': 'tracks', 'offset': True}),
            ('query', {'kind': 'tracks', 'limit': float('nan')}),
            ('query', {'kind': 'tracks', 'track_guid': '\ud800'}),
            ('query', {'kind': []}), ('edit', {}),
            ('query', {'kind': 'tracks', 'limit': 10**1000}),
        ]
        def transport(_):
            self.fail('invalid request reached IPC')
        for command, request in requests:
            with self.subTest(request=request):
                payload, status = semantic.call(command, request, transport)
                self.assertEqual(status, 1)
                self.assertEqual(payload['error']['code'], 'invalid_request')
                self.assertIn('path', payload['error'])

    def test_edit_validation(self):
        base = {'expected': {'project_id': 'p', 'revision': 0}, 'operations': []}
        bad_ops = [
            {'op': 'track.volume', 'track_guid': 't', 'volume': -1},
            {'op': 'track.rename', 'name': 'n', 'track_name': 'ambiguous'},
            {'op': 'fx.parameter', 'track_guid': 't', 'fx_guid': 'f', 'parameter': 0, 'value': 1.01},
            {'op': 'notes.delete', 'item_guid': 'i', 'take_guid': 't', 'indices': [0, 0]},
            {'op': 'notes.add', 'item_guid': 'i', 'take_guid': 't',
             'notes': [{'start': 1, 'end': 1, 'pitch': 60, 'velocity': 100}]},
        ]
        for op in bad_ops:
            with self.subTest(op=op), self.assertRaises(semantic.ValidationError):
                semantic.validate('edit', dict(base, operations=[op]))
        op = {'op': 'notes.delete', 'item_guid': 'i', 'take_guid': 't', 'indices': [0]}
        with self.assertRaises(semantic.ValidationError):
            semantic.validate('edit', dict(base, operations=[op, op]))

    def test_compile_data_is_escaped(self):
        text = '\"\\\n日本語; error("injection") --'
        source = semantic.compile_request('edit', {'expected': {'project_id': 'p', 'revision': 0},
                                                   'operations': [{'op': 'track.add', 'name': text}]})
        self.assertNotIn(text, source)
        self.assertIn('\\230\\151\\165', source)

    def test_transport_failure_keeps_uncertainty(self):
        payload, code = semantic.call('inspect', {}, lambda _: ({'ok': False, 'error': 'timeout'}, 124))
        self.assertEqual(code, 124)
        self.assertTrue(payload['error']['execution_unknown'])


class SemanticTests(BridgeHarness):
    # Reuse harness, not bridge test cases.
    def start_host(self):
        if not LUA:
            self.skipTest('Lua 5.4 required; set LUA=/path/to/lua')
        import os
        self.host = subprocess.Popen(
            [LUA, str(ROOT / 'tests/mock_semantic.lua'), str(ROOT / 'bridge.lua')],
            env={**os.environ, 'REAPER_AGENT_DIR': str(self.directory)},
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)

    def sem(self, command, data=None):
        args = [sys.executable, str(ROOT / 'reaperctl.py'), command,
                '--ipc-dir', str(self.directory)]
        if command == 'inspect' and data and data.get('fx'):
            args.append('--fx')
        if command != 'inspect':
            path = self.directory / 'data.json'
            path.write_text(json.dumps(data), encoding='utf-8')
            args.append(str(path))
        return self.finish(subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True))

    def inspect(self):
        status, payload = self.sem('inspect')
        self.assertEqual(status, 0, payload)
        return payload['result']

    def edit(self, ops, expected=None):
        return self.sem('edit', {'expected': expected or self.inspect()['snapshot'], 'operations': ops})

    def query(self, **request):
        status, payload = self.sem('query', request)
        self.assertEqual(status, 0, payload)
        return payload['result']

    def control(self, source):
        status, payload = self.finish(self.run_cli(self.script(source)))
        self.assertEqual(status, 0, payload)
        return payload['result']

    def test_inspect_and_pagination(self):
        self.start_host()
        view = self.inspect()
        self.assertEqual(view['bpm'], 120)
        self.assertEqual(view['time_signature'], [4, 4])
        self.assertEqual(view['selected_tracks'], ['{T1}'])
        self.assertEqual(view['tracks'][0]['kind'], 'midi')
        self.assertNotIn('notes', json.dumps(view))
        self.assertNotIn('fx', view['tracks'][0])
        status, fx_view = self.sem('inspect', {'fx': True})
        self.assertEqual(status, 0)
        self.assertEqual(fx_view['result']['tracks'][0]['fx'][0]['guid'], '{FX1}')
        page = self.query(kind='tracks', limit=1)
        self.assertTrue(page['has_more'])
        self.assertEqual(page['next_offset'], 1)
        page2 = self.query(kind='tracks', offset=1, limit=1)
        self.assertFalse(page2['has_more'])
        self.assertNotEqual(page['rows'][0]['guid'], page2['rows'][0]['guid'])
        self.assertEqual(self.query(kind='items')['rows'][0]['take_guid'], '{TAKE1}')
        self.assertEqual(self.query(kind='fx', track_guid='{T1}')['rows'][0]['guid'], '{FX1}')
        self.assertEqual(self.query(kind='parameters', track_guid='{T1}', fx_guid='{FX1}')['rows'][0]['value'], .25)
        self.assertEqual(self.query(kind='fx', track_guid='{T2}')['rows'], [])

    def test_notes_range_and_edits(self):
        self.start_host()
        notes = self.query(kind='notes', selection=True)['rows']
        self.assertEqual([n['index'] for n in notes], [0, 1])
        self.assertEqual(self.query(kind='notes', item_guid='{ITEM1}', start=2, end=3)['rows'][0]['pitch'], 64)
        target = {'item_guid': '{ITEM1}', 'take_guid': '{TAKE1}'}
        status, payload = self.edit([dict(target, op='notes.transpose', indices=[0, 1], semitones=12)])
        self.assertEqual(status, 0, payload)
        self.assertEqual([n['pitch'] for n in self.query(kind='notes', item_guid='{ITEM1}')['rows']], [72, 76, 67])
        status, payload = self.edit([dict(target, op='notes.delete', indices=[0, 1])])
        self.assertEqual(status, 0, payload)
        self.assertEqual([n['pitch'] for n in self.query(kind='notes', item_guid='{ITEM1}')['rows']], [67])
        status, payload = self.edit([dict(target, op='notes.add', notes=[
            {'start': 1, 'end': 1.5, 'pitch': 50, 'velocity': 80}])])
        self.assertEqual(status, 0, payload)
        self.assertEqual([n['pitch'] for n in self.query(kind='notes', item_guid='{ITEM1}')['rows']], [50, 67])

    def test_batch_and_safe_names(self):
        self.start_host()
        name = '\"\\\n日本語; error("injected") --'
        status, payload = self.edit([
            {'op': 'track.add', 'name': name},
            {'op': 'track.rename', 'track_guid': '{T1}', 'name': 'Bass'},
            {'op': 'track.volume', 'track_guid': '{T2}', 'volume': .5},
            {'op': 'fx.parameter', 'track_guid': '{T1}', 'fx_guid': '{FX1}', 'parameter': 0, 'value': .8}])
        self.assertEqual(status, 0, payload)
        self.assertEqual(payload['result']['applied_count'], 4)
        self.assertEqual(self.inspect()['tracks'][2]['name'], name)
        self.assertEqual(self.query(kind='parameters', track_guid='{T1}', fx_guid='{FX1}')['rows'][0]['value'], .8)
        self.assertEqual(self.control('return reaper.test_state()')['undo_count'], 1)

    def test_stale_and_all_operations_preflight(self):
        self.start_host()
        initial = self.inspect()['snapshot']
        self.edit([{'op': 'track.add', 'name': 'New'}])
        status, payload = self.edit([{'op': 'track.add', 'name': 'Stale'}], initial)
        self.assertEqual(status, 1)
        self.assertEqual(payload['error']['code'], 'stale_state')
        for bad in [
            {'op': 'track.rename', 'track_guid': '{MISSING}', 'name': 'x'},
            {'op': 'fx.parameter', 'track_guid': '{T1}', 'fx_guid': '{FX1}', 'parameter': 9, 'value': 0},
            {'op': 'notes.delete', 'item_guid': '{ITEM1}', 'take_guid': '{TAKE1}', 'indices': [999]},
            {'op': 'notes.transpose', 'item_guid': '{ITEM1}', 'take_guid': '{TAKE1}', 'indices': [0], 'semitones': 100},
        ]:
            before = self.inspect()
            status, payload = self.edit([{'op': 'track.add', 'name': 'Must not appear'}, bad])
            self.assertEqual(status, 1, payload)
            self.assertEqual(payload['error']['operation_index'], 1)
            self.assertEqual(payload['error']['applied_count'], 0)
            self.assertEqual(self.inspect(), before)

    def test_partial_failure_closes_undo(self):
        self.start_host()
        status, payload = self.edit([
            {'op': 'track.rename', 'track_guid': '{T1}', 'name': 'Applied'},
            {'op': 'track.volume', 'track_guid': '{T1}', 'volume': 3},
            {'op': 'track.rename', 'track_guid': '{T2}', 'name': 'Not run'}])
        self.assertEqual(status, 1)
        error = payload['error']
        self.assertTrue(error['partial'])
        self.assertEqual(error['applied_count'], 1)
        self.assertEqual(error['operation_index'], 1)
        self.assertEqual([t['name'] for t in self.inspect()['tracks']], ['Applied', 'Same'])
        state = self.control('return reaper.test_state()')
        self.assertFalse(state['undo_open'])
        self.assertEqual(state['undo_count'], 1)

    def test_project_switch_and_empty_notes(self):
        self.start_host()
        initial = self.inspect()['snapshot']
        self.control('reaper.test_project()')
        status, payload = self.edit([{'op': 'track.add', 'name': 'Wrong project'}], initial)
        self.assertEqual(status, 1)
        self.assertEqual(payload['error']['code'], 'stale_state')
        self.control('reaper.test_empty()')
        self.assertEqual(self.query(kind='notes', item_guid='{ITEM1}')['rows'], [])

    def test_stdin_and_malformed_json(self):
        self.start_host()
        for source, expected in [('{"kind":"tracks","limit":1}', 0),
                                 ('{"kind":"tracks","kind":"items"}', 1),
                                 ('{"kind":', 1), ('null', 1),
                                 ('{"kind":"tracks","limit":NaN}', 1)]:
            process = subprocess.Popen(
                [sys.executable, str(ROOT / 'reaperctl.py'), 'query', '-',
                 '--ipc-dir', str(self.directory)], stdin=subprocess.PIPE,
                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            process.stdin.write(source)
            process.stdin.close()
            # finish() uses communicate(); detach the already closed input pipe.
            process.stdin = None
            status, payload = self.finish(process)
            self.assertEqual(status, expected, payload)
            if expected:
                self.assertEqual(payload['error']['code'], 'invalid_request')
        self.assertFalse(list(self.directory.glob('request-*')))

    def test_shared_loop_and_ambiguous_targets(self):
        for setup in ['reaper.test_loop()', 'reaper.test_pool()', 'reaper.test_file()', 'reaper.test_duplicate()']:
            # Each subcase needs a fresh host; other tests cover recovery within a host.
            with self.subTest(setup=setup):
                self.start_host()
                self.control(setup)
                op = ({'op': 'track.rename', 'track_guid': '{T1}', 'name': 'x'} if 'duplicate' in setup else
                      {'op': 'notes.delete', 'item_guid': '{ITEM1}', 'take_guid': '{TAKE1}', 'indices': [0]})
                status, payload = self.edit([op])
                self.assertEqual(status, 1, payload)
                self.assertIn(payload['error']['code'], ('unsupported_target', 'ambiguous_target'))
                self.host.stdin.close()
                self.host.wait(timeout=5)
                self.host.stdout.close()
                self.host.stderr.close()
                self.host = None


if __name__ == '__main__':
    unittest.main()

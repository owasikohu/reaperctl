"""Semantic request validation and fixed Lua compilation, independent of IPC."""
import json
import math
from pathlib import Path


class ValidationError(ValueError):
    def __init__(self, path, message):
        self.path = path
        super().__init__(message)


def fail(path, message):
    raise ValidationError(path, message)


def obj(value, required, optional=(), path='$'):
    if type(value) is not dict:
        fail(path, 'expected object')
    missing = set(required) - value.keys()
    unknown = value.keys() - set(required) - set(optional)
    if missing or unknown:
        fail(path, 'missing fields: %s; unknown fields: %s' % (sorted(missing), sorted(unknown)))


def number(value, path, low=None, high=None, integer=False):
    # Bound integers before float conversion (JSON can contain arbitrarily large ints).
    if (type(value) not in (int, float) or abs(value) > 9007199254740991
            or not math.isfinite(value)
            or (integer and type(value) is not int)
            or (low is not None and value < low) or (high is not None and value > high)):
        fail(path, 'expected %s in [%s, %s]' % ('integer' if integer else 'finite number', low, high))


def string(value, path):
    if type(value) is not str or not value or '\x00' in value or len(value) > 4096:
        fail(path, 'expected nonempty string, at most 4096 characters, without NUL')
    try:
        value.encode('utf-8')
    except UnicodeError:
        fail(path, 'expected valid UTF-8')


def validate(command, data):
    if command == 'inspect':
        obj(data, (), ('fx',))
        if 'fx' in data and type(data['fx']) is not bool:
            fail('$.fx', 'expected boolean')
    elif command == 'query':
        obj(data, ('kind',), ('track_guid', 'item_guid', 'take_guid', 'fx_guid',
                              'selection', 'start', 'end', 'offset', 'limit'))
        kind = data['kind']
        allowed = {
            'tracks': {'track_guid'},
            'items': {'track_guid'},
            'notes': {'item_guid', 'take_guid', 'selection', 'start', 'end'},
            'fx': {'track_guid'},
            'parameters': {'track_guid', 'fx_guid'},
        }
        if type(kind) is not str or kind not in allowed:
            fail('$.kind', 'expected tracks, items, notes, fx or parameters')
        if data.keys() - allowed[kind] - {'kind', 'offset', 'limit'}:
            fail('$', 'fields do not apply to this query kind')
        for key in ('track_guid', 'item_guid', 'take_guid', 'fx_guid'):
            if key in data:
                string(data[key], '$.' + key)
        if kind in ('fx', 'parameters') and 'track_guid' not in data:
            fail('$.track_guid', 'required')
        if kind == 'parameters' and 'fx_guid' not in data:
            fail('$.fx_guid', 'required')
        if kind == 'notes':
            selection = data.get('selection', False)
            if type(selection) is not bool:
                fail('$.selection', 'expected boolean')
            if selection:
                if any(k in data for k in ('item_guid', 'take_guid', 'start', 'end')):
                    fail('$', 'selection cannot be combined with item or explicit range')
            elif 'item_guid' not in data:
                fail('$.item_guid', 'required unless selection=true')
            if ('start' in data) != ('end' in data):
                fail('$', 'start and end must be supplied together')
            if 'start' in data:
                number(data['start'], '$.start', 0)
                number(data['end'], '$.end', data['start'])
                if data['end'] == data['start']:
                    fail('$.end', 'must exceed start')
        number(data.get('offset', 0), '$.offset', 0, 1000000, True)
        number(data.get('limit', 100), '$.limit', 1, 1000, True)
    elif command == 'edit':
        obj(data, ('expected', 'operations'))
        obj(data['expected'], ('project_id', 'revision'), path='$.expected')
        string(data['expected']['project_id'], '$.expected.project_id')
        number(data['expected']['revision'], '$.expected.revision', 0, integer=True)
        ops = data['operations']
        if type(ops) is not list or not 1 <= len(ops) <= 100:
            fail('$.operations', 'expected 1..100 operations')
        schemas = {
            'track.add': (('name',), ()),
            'track.rename': (('track_guid', 'name'), ()),
            'track.volume': (('track_guid', 'volume'), ()),
            'notes.add': (('item_guid', 'take_guid', 'notes'), ()),
            'notes.delete': (('item_guid', 'take_guid', 'indices'), ()),
            'notes.transpose': (('item_guid', 'take_guid', 'indices', 'semitones'), ()),
            'fx.parameter': (('track_guid', 'fx_guid', 'parameter', 'value'), ()),
        }
        # One note operation per take keeps indices tied to the observed snapshot.
        takes = set()
        total_notes = 0
        for i, op in enumerate(ops):
            path = '$.operations[%d]' % i
            if type(op) is not dict or type(op.get('op')) is not str or op['op'] not in schemas:
                fail(path, 'unknown operation')
            required, optional = schemas[op['op']]
            obj(op, ('op',) + required, optional, path)
            for key in ('track_guid', 'item_guid', 'take_guid', 'fx_guid', 'name'):
                if key in op:
                    string(op[key], path + '.' + key)
            if 'volume' in op:
                number(op['volume'], path + '.volume', 0, 4)
            if op['op'].startswith('notes.'):
                if op['take_guid'] in takes:
                    fail(path, 'only one note operation per take in a batch')
                takes.add(op['take_guid'])
                values = op.get('notes', op.get('indices'))
                if type(values) is not list or not 1 <= len(values) <= 1000:
                    fail(path, 'expected 1..1000 notes or indices')
                total_notes += len(values)
                if total_notes > 1000:
                    fail(path, 'batch note limit is 1000')
                if 'indices' in op:
                    for v in values:
                        number(v, path + '.indices', 0, integer=True)
                    if len(set(values)) != len(values):
                        fail(path, 'duplicate note indices')
                else:
                    for n in values:
                        obj(n, ('start', 'end', 'pitch', 'velocity'), ('channel',), path)
                        number(n['start'], path + '.start', 0)
                        number(n['end'], path + '.end', n['start'])
                        if n['start'] == n['end']:
                            fail(path, 'note end must exceed start')
                        number(n['pitch'], path + '.pitch', 0, 127, True)
                        number(n['velocity'], path + '.velocity', 1, 127, True)
                        number(n.get('channel', 0), path + '.channel', 0, 15, True)
                if 'semitones' in op:
                    number(op['semitones'], path + '.semitones', -127, 127, True)
            if op['op'] == 'fx.parameter':
                number(op['parameter'], path + '.parameter', 0, integer=True)
                number(op['value'], path + '.value', 0, 1)
    else:
        fail('$', 'unknown semantic command')
    return data


def parse_request(source):
    def object_pairs(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                fail('$', 'duplicate JSON key: ' + key)
            result[key] = value
        return result

    def constant(value):
        fail('$', 'nonfinite JSON constant: ' + value)

    return json.loads(source, object_pairs_hook=object_pairs, parse_constant=constant)


def lua_literal(value):
    """Encode UTF-8 bytes with fixed-width escapes; data can never become Lua code."""
    if isinstance(value, str):
        return '"' + ''.join('\\%03d' % b for b in value.encode('utf-8')) + '"'
    if value is True:
        return 'true'
    if value is False:
        return 'false'
    if type(value) in (int, float):
        if not math.isfinite(value):
            raise ValueError('nonfinite number')
        return repr(value)
    if type(value) is list:
        return '{' + ','.join(lua_literal(v) for v in value) + '}'
    if type(value) is dict:
        return '{' + ','.join('[%s]=%s' % (lua_literal(k), lua_literal(v))
                              for k, v in value.items()) + '}'
    raise ValueError('unsupported request value')


def compile_request(command, data):
    validate(command, data)
    runtime = Path(__file__).with_name('semantic.lua').read_text(encoding='utf-8')
    return 'local command, request = %s, %s\n%s' % (lua_literal(command), lua_literal(data), runtime)


def call(command, data, transport):
    """transport(source) returns the existing bridge (payload, exit_status) pair."""
    try:
        source = compile_request(command, data)
    except ValidationError as exc:
        return {'ok': False, 'error': {'code': 'invalid_request', 'path': exc.path,
                                     'message': str(exc)}}, 1
    payload, status = transport(source)
    if payload.get('ok'):
        result = payload.get('result')
        if isinstance(result, dict) and result.get('semantic_ok') is False:
            payload = {'id': payload.get('id'), 'ok': False, 'error': result['error']}
            status = 1
        elif isinstance(result, dict):
            result.pop('semantic_ok', None)
    elif not isinstance(payload.get('error'), dict):
        payload = dict(payload)
        payload['error'] = {'code': ('timeout' if status == 124 else 'transport_error'),
                            'message': str(payload.get('error')),
                            'execution_unknown': True}
    return payload, status

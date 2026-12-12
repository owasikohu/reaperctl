#!/usr/bin/env python3
"""Minimal external reaperctl/2 client using only the Python standard library."""
import argparse
import json
import math
import os
from pathlib import Path
import sys
import stat
import time
import uuid

PROTOCOL = 'reaperctl/2'


def call(directory, method, params, timeout=5):
    request_id = uuid.uuid4().hex
    request = directory / ('request-' + request_id + '.json')
    temporary = request.with_suffix('.tmp')
    response = directory / ('response-' + request_id + '.json')
    running = directory / ('running-' + request_id + '.json')
    published = False
    owns_temp = False
    owns_request = False
    try:
        if not stat.S_ISDIR(directory.lstat().st_mode):
            raise ValueError('Expected a real IPC directory')
        if not math.isfinite(timeout) or timeout <= 0:
            raise ValueError('Invalid timeout')
        data = json.dumps(dict(protocol=PROTOCOL,id=request_id,method=method,params=params,
                               expires_at=math.ceil(time.time() + timeout)),
                          allow_nan=False, ensure_ascii=False).encode('utf-8')
        if len(data) > 1024**2:
            raise ValueError('Request exceeds 1 MiB')
        if any(os.path.lexists(p) for p in (request, response, running, response.with_suffix('.tmp'))):
            raise ValueError('Request ID collision')
        with temporary.open('xb') as stream:
            owns_temp = True
            stream.write(data)
        # Cooperating clients reserve a unique ID by exclusive creation of its temp file.
        if any(os.path.lexists(p) for p in (request, response, running, response.with_suffix('.tmp'))):
            raise ValueError('Request ID collision')
        published = True  # A signal after rename must report unknown effects.
        temporary.rename(request)
        owns_request = True
        owns_temp = False
        deadline = time.monotonic() + timeout
        while True:
            try:
                if not stat.S_ISREG(response.lstat().st_mode):
                    raise ValueError('Expected a regular response file')
                with response.open('rb') as stream:
                    data = stream.read(8 * 1024**2 + 1)
            except FileNotFoundError:
                pass
            else:
                if len(data) > 8 * 1024**2:
                    raise ValueError('Response exceeds 8 MiB')
                payload = parse_json(data)
                if (not isinstance(payload,dict) or payload.get('protocol') != PROTOCOL
                        or payload.get('id') != request_id or type(payload.get('ok')) is not bool
                        or ('result' in payload) != payload['ok'] or ('error' in payload) == payload['ok']):
                    raise ValueError('Invalid response envelope')
                if not payload['ok']:
                    error = payload['error']
                    if (not isinstance(error, dict) or not isinstance(error.get('code'), str)
                            or not isinstance(error.get('message'), str)
                            or error.get('effects') not in ('none', 'partial', 'unknown')):
                        raise ValueError('Invalid response error')
                try:
                    response.unlink()
                except OSError:
                    pass  # A validated result remains known if cleanup fails.
                return payload, 0 if payload['ok'] else 1
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                return failure(request_id, 'TIMEOUT', 'No response. Inspect before retrying.', 'unknown'), 124
            time.sleep(min(.02, remaining))
    except (OSError, ValueError, RecursionError, KeyboardInterrupt) as exc:
        return failure(request_id, 'TRANSPORT_ERROR', 'Request interrupted or transport failed.',
                       'unknown' if published else 'none'), 130 if isinstance(exc, KeyboardInterrupt) else 1
    finally:
        for path, owned in ((temporary, owns_temp), (request, owns_request)):
            if owned:
                try:
                    path.unlink(missing_ok=True)
                except OSError:
                    pass


def failure(request_id, code, message, effects):
    return dict(protocol=PROTOCOL,id=request_id,ok=False,
                error=dict(code=code,message=message,effects=effects))


def parse_json(data):
    def unique_fields(pairs):
        result = dict(pairs)
        if len(result) != len(pairs):
            raise ValueError('Duplicate JSON key')
        return result

    def finite(value):
        number = float(value)
        if not math.isfinite(number):
            raise ValueError('Nonfinite JSON number')
        return number

    return json.loads(data.decode('utf-8'), object_pairs_hook=unique_fields,
                      parse_constant=finite, parse_float=finite)


def read_params(value, file_mode):
    if value is None:
        return {}
    if value == '-':
        data = sys.stdin.buffer.read(1024**2 + 1)
    elif file_mode and not value.lstrip().startswith('{'):
        with Path(value).open('rb') as stream:
            data = stream.read(1024**2 + 1)
    else:
        data = value.encode('utf-8')
    if len(data) > 1024**2:
        raise ValueError('Parameters exceed 1 MiB')
    params = parse_json(data)
    if type(params) is not dict:
        raise ValueError('params must be a JSON object')
    return params


def diagnose(directory, timeout):
    """Check production queue prerequisites before publishing one read-only ping."""
    def unavailable(code, message):
        return failure(uuid.uuid4().hex, code, message, 'none'), 1

    try:
        if not stat.S_ISDIR(directory.lstat().st_mode):
            return unavailable('INVALID_QUEUE', 'Use a real IPC directory, not a link or file.')
        marker = directory / 'runtime.owner'
        if not stat.S_ISREG(marker.lstat().st_mode):
            return unavailable('INVALID_OWNER', 'Expected a regular runtime.owner marker.')
    except FileNotFoundError as exc:
        code = 'NO_QUEUE' if Path(exc.filename) == directory else 'NO_OWNER'
        return unavailable(code, 'Check --ipc-dir and REAPERCTL_IPC_DIR. '
                           'Run v2/reaperctl.lua once in REAPER if stopped. '
                           'The v1 bridge uses a separate queue.')
    except OSError:
        return unavailable('QUEUE_ACCESS', 'Check IPC directory and marker permissions.')
    reply, status = call(directory, 'system.ping', {}, timeout)
    if status == 124:
        reply['error']['message'] = ('Owner marker found but no ping reply. Check the REAPER '
                                     'console and queue mapping. Stop all runtimes using this '
                                     'queue before considering stale marker removal.')
    return reply, status


def main():
    parser = argparse.ArgumentParser(description=__doc__,
        epilog='Commands: doctor, ping, methods, describe METHOD, call METHOD [FILE|-|JSON].')
    parser.add_argument('command')
    parser.add_argument('arguments', nargs='*')
    parser.add_argument('--ipc-dir', type=Path, default=Path(
        os.environ.get('REAPERCTL_IPC_DIR') or Path(__file__).resolve().parent / '.reaperctl-ipc'))
    parser.add_argument('--timeout', type=float, default=5)
    args = parser.parse_intermixed_args()
    if not math.isfinite(args.timeout) or args.timeout <= 0:
        parser.error('timeout must be finite and positive')
    command, arguments = args.command, args.arguments
    if command == 'doctor':
        if arguments:
            parser.error('unexpected argument')
        reply, status = diagnose(args.ipc_dir, args.timeout)
        print(json.dumps(reply, ensure_ascii=True))
        return status
    if command in ('ping', 'methods'):
        if arguments:
            parser.error('unexpected argument')
        method, value = {'ping':'system.ping','methods':'system.list_methods'}[command], None
    elif command in ('describe', 'call'):
        if not arguments or len(arguments) > (1 if command == 'describe' else 2):
            parser.error('expected METHOD and optional params for call')
        method = 'system.list_methods' if command == 'describe' else arguments[0]
        value = arguments[1] if len(arguments) == 2 else None
    else:
        if len(arguments) > 1:
            parser.error('expected at most one JSON argument')
        method, value = command, arguments[0] if arguments else None
    try:
        params = read_params(value, command == 'call')
    except (OSError, ValueError, RecursionError) as exc:
        parser.error(f'invalid params: {exc}')
    except KeyboardInterrupt:
        return 130
    reply, status = call(args.ipc_dir, method, params, args.timeout)
    if command == 'describe' and status == 0:
        methods = reply['result']['methods']
        match = next((row for row in methods if row['name'] == arguments[0]), None)
        if match is None:
            reply, status = failure(reply['id'], 'METHOD_NOT_FOUND', 'Unknown method', 'none'), 1
        else:
            reply['result'] = match
    print(json.dumps(reply, ensure_ascii=True))
    return status


if __name__ == '__main__':
    sys.exit(main())

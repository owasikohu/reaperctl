#!/usr/bin/env python3
"""Minimal external reaperctl/2 client using only the Python standard library."""
import argparse
import json
import math
import os
from pathlib import Path
import sys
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
    try:
        data = json.dumps(dict(protocol=PROTOCOL,id=request_id,method=method,params=params),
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
        temporary.rename(request)
        owns_temp = False
        published = True
        deadline = time.monotonic() + timeout
        while True:
            try:
                with response.open('rb') as stream:
                    data = stream.read(8 * 1024**2 + 1)
            except FileNotFoundError:
                pass
            else:
                if len(data) > 8 * 1024**2:
                    raise ValueError('Response exceeds 8 MiB')
                def unique_fields(pairs):
                    result = dict(pairs)
                    if len(result) != len(pairs):
                        raise ValueError('Duplicate response field')
                    return result
                def invalid_number(_):
                    raise ValueError('Invalid response number')
                payload = json.loads(data.decode('utf-8'),object_pairs_hook=unique_fields,
                                     parse_constant=invalid_number)
                if (not isinstance(payload,dict) or payload.get('protocol') != PROTOCOL
                        or payload.get('id') != request_id or type(payload.get('ok')) is not bool
                        or ('result' in payload) != payload['ok'] or ('error' in payload) == payload['ok']):
                    raise ValueError('Invalid response envelope')
                response.unlink()
                return payload, 0 if payload['ok'] else 1
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                return failure(request_id, 'TIMEOUT', 'No response. Inspect before retrying.', 'unknown'), 124
            time.sleep(min(.02, remaining))
    except (OSError, ValueError, RecursionError, KeyboardInterrupt) as exc:
        return failure(request_id, 'TRANSPORT_ERROR', 'Request interrupted or transport failed.',
                       'unknown' if published else 'none'), 130 if isinstance(exc, KeyboardInterrupt) else 1
    finally:
        for path, owned in ((temporary, owns_temp), (request, published)):
            if owned:
                try:
                    path.unlink(missing_ok=True)
                except OSError:
                    pass


def failure(request_id, code, message, effects):
    return dict(protocol=PROTOCOL,id=request_id,ok=False,
                error=dict(code=code,message=message,effects=effects))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('method')
    parser.add_argument('params', nargs='?', default='{}', help='JSON object or - for stdin')
    parser.add_argument('--ipc-dir', type=Path, default=Path(
        os.environ.get('REAPERCTL_IPC_DIR') or Path(__file__).resolve().parent / '.reaperctl-ipc'))
    parser.add_argument('--timeout', type=float, default=5)
    args = parser.parse_args()
    if not math.isfinite(args.timeout) or args.timeout <= 0:
        parser.error('timeout must be finite and positive')
    try:
        params = json.loads(sys.stdin.read() if args.params == '-' else args.params)
    except (ValueError, RecursionError):
        parser.error('params must be valid JSON')
    if type(params) is not dict:
        parser.error('params must be a JSON object')
    reply, status = call(args.ipc_dir, args.method, params, args.timeout)
    print(json.dumps(reply, ensure_ascii=True))
    return status


if __name__ == '__main__':
    sys.exit(main())

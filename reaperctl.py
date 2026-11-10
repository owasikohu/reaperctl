#!/usr/bin/env python3
"""Inspect, query and edit REAPER, or execute synchronous Lua through the file bridge."""
import argparse
import json
import math
import os
from pathlib import Path
import sys
import time
import uuid


def execute_source(source, directory, timeout):
    request_id = uuid.uuid4().hex
    request = directory / f"request-{request_id}.lua"
    response = directory / f"response-{request_id}.json"
    temporary = directory / f"request-{request_id}.tmp"
    try:
        directory.mkdir(mode=0o700, parents=True, exist_ok=True)
        deadline = time.monotonic() + timeout
        expires = math.ceil(time.time() + timeout)
        with temporary.open("x", encoding="utf-8", newline="\n") as stream:
            stream.write(f"-- expires: {expires}\n{source}")
        temporary.replace(request)
        while True:
            try:
                payload = json.loads(response.read_text(encoding="utf-8"))
            except FileNotFoundError:
                pass
            else:
                if (not isinstance(payload, dict) or payload.get("id") != request_id
                        or type(payload.get("ok")) is not bool
                        or ("result" if payload["ok"] else "error") not in payload):
                    raise ValueError("Invalid bridge response")
                response.unlink()
                return payload, 0 if payload["ok"] else 1
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                return {"id": request_id, "ok": False, "error": "timeout",
                        "message": "No response before timeout; execution may have started. "
                                   "Inspect REAPER before retrying edits."}, 124
            time.sleep(min(0.05, remaining))
    except (OSError, ValueError) as exc:
        return {"id": request_id, "ok": False, "error": str(exc)}, 1
    finally:
        # Removing an unclaimed request cancels it. Never remove running work.
        for path in (temporary, request):
            try:
                path.unlink(missing_ok=True)
            except OSError:
                pass


def execute(script, directory, timeout):
    try:
        source = script.read_text(encoding="utf-8-sig")
    except (OSError, ValueError) as exc:
        return {"ok": False, "error": str(exc)}, 1
    return execute_source(source, directory, timeout)


def positive_seconds(value):
    value = float(value)
    if not math.isfinite(value) or value <= 0:
        raise argparse.ArgumentTypeError("timeout must be finite and positive")
    return value


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ('exec', 'inspect', 'query', 'edit'):
        command = commands.add_parser(name)
        if name == 'exec':
            command.add_argument('script', type=Path)
        elif name == 'inspect':
            command.add_argument('--fx', action='store_true')
        else:
            command.add_argument('request', help='JSON file, or - for stdin')
        command.add_argument('--timeout', type=positive_seconds, default=10.0)
        command.add_argument('--ipc-dir', type=Path, default=Path(
            os.environ.get('REAPER_AGENT_DIR', str(Path(__file__).resolve().parent / '.reaper-agent'))))
    args = parser.parse_args()
    try:
        if args.command == 'exec':
            payload, status = execute(args.script, args.ipc_dir.resolve(), args.timeout)
        else:
            import semantic
            try:
                if args.command == 'inspect':
                    data = {'fx': args.fx}
                else:
                    source = (sys.stdin.read() if args.request == '-' else
                              Path(args.request).read_text(encoding='utf-8-sig'))
                    data = semantic.parse_request(source)
                payload, status = semantic.call(args.command, data, lambda source:
                    execute_source(source, args.ipc_dir.resolve(), args.timeout))
            except (OSError, ValueError, RecursionError) as exc:
                payload, status = {'ok': False, 'error': {'code': 'invalid_request',
                                  'path': '$', 'message': str(exc)}}, 1
    except KeyboardInterrupt:
        payload, status = {"ok": False, "error": "interrupted", "message":
                           "Execution may have started; inspect REAPER before retrying."}, 130
    if args.command != 'exec' and not payload.get('ok') and not isinstance(payload.get('error'), dict):
        payload['error'] = {'code': 'interrupted', 'message': payload['error'],
                            'execution_unknown': True}
    print(json.dumps(payload, ensure_ascii=False, allow_nan=False))
    return status


if __name__ == "__main__":
    sys.exit(main())

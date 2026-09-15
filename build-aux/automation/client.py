#!/usr/bin/env python3
"""Send frame-by-frame input to an explicitly started Creator GUI session.

Coordinates are logical GUI coordinates from response.json, not screen pixels.
This client never sends OS mouse/keyboard events or changes the clipboard.
"""
import argparse
import json
from pathlib import Path
import time


def request(session, steps, timeout=30):
    session = Path(session)
    if not (session / 'ready.json').exists():
        raise RuntimeError('Creator session is not ready')
    dest = session / 'request.json'
    if dest.exists():
        raise RuntimeError('Another request is waiting; use one client per session')
    request_id = time.time_ns()
    tmp = session / 'request.tmp'
    tmp.write_text(json.dumps({'id': request_id, 'steps': steps}), encoding='utf-8')
    tmp.replace(dest)
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        response = session / 'response.json'
        if response.exists():
            value = json.loads(response.read_text(encoding='utf-8'))
            if value.get('id') == request_id:
                if not value.get('ok'):
                    raise RuntimeError(value.get('error', 'Screenshot capture failed'))
                return value
        time.sleep(.03)
    raise TimeoutError('No acknowledgment; do not retry a possibly applied edit blindly')


def click(x, y, button=0):
    return [{'type': 'move', 'x': x, 'y': y},
            {'type': 'button', 'button': button, 'down': True},
            {'type': 'button', 'button': button, 'down': False}]


def drag(x1, y1, x2, y2, frames=20):
    return ([{'type': 'move', 'x': x1, 'y': y1},
             {'type': 'button', 'button': 0, 'down': True}]
            + [{'type': 'move', 'x': x1 + (x2-x1)*i/frames,
                'y': y1 + (y2-y1)*i/frames} for i in range(1, frames+1)]
            + [{'type': 'button', 'button': 0, 'down': False}])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('session', type=Path)
    parser.add_argument('steps', nargs='?', type=Path,
                        help='JSON array of input steps; omit to capture a frame')
    args = parser.parse_args()
    steps = json.loads(args.steps.read_text()) if args.steps else []
    print(json.dumps(request(args.session, steps), indent=2))

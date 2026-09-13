#!/usr/bin/env python3
"""Exercise actual Creator widgets in a hidden session using a disposable Aka copy.

Uses the default 1280x800 layout and the sample Aka rig. Evidence is written to
an explicit new output directory. Never operates the desktop mouse/keyboard.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import time

from client import request, click, drag


def model_json(path):
    raw = path.read_bytes()
    return json.loads(raw[12:12 + struct.unpack('>I', raw[8:12])[0]])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('executable', type=Path)
    parser.add_argument('model', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--observer', type=Path, help='Optional read-only desktop observer executable')
    args = parser.parse_args()
    binary, source, output = args.executable.resolve(), args.model.resolve(), args.output.resolve()
    output.mkdir()  # Refuse to reuse another test's files.
    model = output / 'Aka.test.inx'
    shutil.copy2(source, model)
    original_hash = hashlib.sha256(source.read_bytes()).hexdigest()
    original_animations = model_json(model)['animations'] or {}
    session = output / 'session'
    observe = lambda: json.loads(subprocess.check_output([str(args.observer)])) if args.observer else None
    before = observe()
    env = os.environ.copy()
    env['DYLD_LIBRARY_PATH'] = str(binary.parent)
    result = {}
    with (output / 'run.log').open('w') as log:
        process = subprocess.Popen([str(binary), '--gui-automation', str(session), str(model)],
                                   cwd=binary.parent, env=env, stdout=log, stderr=log)
        try:
            for _ in range(200):
                if process.poll() is not None:
                    raise RuntimeError('Creator exited: ' + (output / 'run.log').read_text())
                if (session / 'ready.json').exists():
                    break
                time.sleep(.1)
            else:
                raise TimeoutError('Creator did not become ready')

            def run(steps, evidence=None):
                value = request(session, steps)
                if evidence:
                    shutil.copy2(session / 'frame.png', output / evidence)
                return value

            start = run([], 'before.png')
            assert (start['logicalWidth'], start['logicalHeight']) == (1280, 800)
            run(click(60, 10), 'file-menu.png')
            run(click(550, 100))
            run(drag(166, 356, 176, 356), 'drag.png')
            run(click(1264, 36))  # Animation editor.
            run(click(140, 10)); run(click(170, 190))  # Animation List.
            run(click(140, 10)); run(click(155, 79))  # Timeline.
            run(click(105, 758))  # New animation.
            run(click(220, 100) + [{'type': 'text', 'text': 'Background GUI TestX'},
                                 {'type': 'key', 'key': 523, 'down': True},
                                 {'type': 'key', 'key': 523, 'down': False}], 'text.png')
            run(click(495, 362))  # Create.
            # Save through the same shortcut handler as a normal keyboard.
            run([{'type': 'key', 'key': 641, 'down': True},  # ModCtrl
                 {'type': 'key', 'key': 564, 'down': True},  # S
                 {'type': 'key', 'key': 564, 'down': False},
                 {'type': 'key', 'key': 641, 'down': False}], 'saved.png')
            animations = model_json(model)['animations']
            assert 'Background GUI Test' in animations, 'GUI text/backspace/create/save failed'
            for name, animation in original_animations.items():
                assert animations[name] == animation, 'An existing animation changed'
            result['gui_text_backspace_create_and_shortcut_save'] = True

            previous = run([])
            try:
                run([{'type': 'move', 'x': 999, 'y': 500},
                     {'type': 'button', 'button': 99, 'down': True}])
                raise AssertionError('Invalid batch accepted')
            except RuntimeError as error:
                assert 'invalid mouse button' in str(error)
            current = run([])
            assert (previous['mouseX'], previous['mouseY']) == (current['mouseX'], current['mouseY'])
            result['invalid_batch_rejected_before_input_and_recovery'] = True
            # File > Open must stay in the private GUI, without a native dialog.
            run(click(60, 10)); run(click(65, 51), 'native-dialog-blocked.png')
            after = observe()
            if before is not None:
                result['desktop_before'] = before
                result['desktop_after'] = after
                # A user may independently move the pointer while this runs.
                result['desktop_samples_equal'] = before == after
            run([{'type': 'stop'}])
            assert process.wait(timeout=10) == 0
            assert not (session / 'ready.json').exists()
            result['clean_shutdown'] = True
            assert hashlib.sha256(source.read_bytes()).hexdigest() == original_hash
            result['source_model_unchanged'] = True
            (output / 'result.json').write_text(json.dumps(result, indent=2))
            print(json.dumps(result, indent=2))
        finally:
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=10)


if __name__ == '__main__':
    main()

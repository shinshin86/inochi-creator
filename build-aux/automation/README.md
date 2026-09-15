# Isolated background GUI input (experimental)

`--gui-automation` runs the real Creator panels, widgets, model renderer and
save handlers in a hidden SDL/OpenGL window. Input is delivered directly to
ImGui, one step per frame. The SDL input backend is not initialized in this
mode, so its global mouse polling, capture, cursor, clipboard and IME callbacks
cannot interfere with the private input. Normal launches retain the SDL backend.

This is a new application input interface; it does not fix or replace a computer
use tool's macOS event delivery. The original cause of unresponsive synthetic
OS clicks has not been established. Verified on Apple Silicon macOS with the
existing ImGui 1.88 WIP library. Other platforms are unverified.

## Build and start

Build dependencies as described in `docs/macos-build.md`, then use the separate
output configuration to avoid replacing an existing app:

```sh
dub build --compiler=ldc2 --config=osx-automation
```

Place the matching cimgui, SDL2 and FreeType dylibs next to the executable (or
provide them through the loader's library path). Use a copy of the project:

```sh
mkdir -p testing/gui-input
cp /path/to/model.inx testing/gui-input/model-copy.inx
DYLD_LIBRARY_PATH="$PWD/out/automation" out/automation/inochi-creator \
  --gui-automation "$PWD/testing/gui-input/session" \
  "$PWD/testing/gui-input/model-copy.inx"
```

The session directory must be new; its parent must exist. It is private to the
current user and holds separate settings, layout, fonts and autosaves. Startup
completes Quick Setup only in this isolated configuration. This is a hidden
window, not a display-server-free renderer: a logged-in macOS graphics session
is still required. SDL's `SDL_MAC_BACKGROUND_APP` hint prevents activation.

## Control and observe

Wait for `ready.json`, then send one request at a time:

```sh
python3 build-aux/automation/client.py testing/gui-input/session steps.json
```

Omit `steps.json` to capture without input. Its contents are a JSON array:

```json
[
  {"type": "move", "x": 60, "y": 10},
  {"type": "button", "button": 0, "down": true},
  {"type": "button", "button": 0, "down": false}
]
```

Coordinates are logical GUI units. On a Retina display the returned `frame.png`
can be twice `logicalWidth`/`logicalHeight`; scale coordinates accordingly.

Supported steps: `move` (x,y), `button` (button 0..4,down), `key` (named ImGuiKey
integer,down), `text` (UTF-8 text), `wheel` (x,y), `wait` (frames), `release`, and
`stop` (last step only). Modifier state is explicit: e.g. ModCtrl=641 with S=564
for Creator's Ctrl+S shortcut, Backspace=523. These values match the pinned
binding; they are not macOS keycodes. `client.py` also provides click/drag helpers.

The server validates the entire batch before delivery, limits its size/duration,
and acknowledges after two settle frames. `response.json` contains the request
ID, dimensions, private pointer coordinates, active widget ID and success state.
A matching `frame.png` is the actual rendered GUI. Do not blindly retry edits
when a client times out; inspect the response and image first. There is one
client per session, with at most one outstanding request.

`stop` exits without implicitly saving edits; save through the GUI first.
A session also exits after five minutes without an accepted request. `ready.json`
is removed on normal shutdown. OS file/folder dialogs and browser launches are
blocked with an in-GUI explanation; load a model copy at startup and use Save.
Clipboard shortcuts and native IME composition are unsupported; use `text`.
The mode advances its UI clock by 1/60 s per frame and is intended for controlled
editing/inspection, not benchmarking real-time playback or production streaming.

## Recording a preview

In isolated Animation Edit sessions, the model render target uses the drawable
pixel density (including Retina) while preserving the camera framing. Other
editing modes and normal app launches keep their existing rendering behavior.

`resize` changes only the hidden window; logical dimensions must be 640..2048
by 480..1600. For example:

```json
[{"type":"resize","width":1280,"height":1200}]
```

Start playback with GUI input, then end a request with
`{"type":"record","frames":180}`. It captures every second simulated frame,
producing 90 PNGs at exactly 30 fps, including normal physics updates. `frames`
must be even, between 2 and 1200, and fit the batch's existing 1200-frame limit.
Use a longer client timeout for recording (`request(..., timeout=120)`).
The response reports `recordingDir` and `recordedFrames`; files are named
`frame-0000.png` onwards in a new session-local directory. They contain the full
GUI, so crop to the model viewport before sharing a video. Check the resulting
frames, final crop, credit text and media metadata before publication.

## Reproduce the smoke test

The sample Aka rig and default 1280x800 layout are required. The output directory
must not exist. The test makes its own model copy and stops its child process.

```sh
python3 build-aux/automation/smoke.py out/automation/inochi-creator \
  /path/to/Aka.original-rig_2.inx testing/gui-smoke
```

It captures File-menu opening, a Head::Roll drag, text plus Backspace, creation
of an empty test animation, Ctrl+S, and rejection of native file dialogs. It
checks the saved animation name, preservation of existing animations, rejection
of an invalid batch before input, recovery, clean shutdown and the source hash.
Inspect the PNGs to verify the model pose and dialog; successful JSON responses
alone do not prove the appearance. An optional `--observer` executable may emit
JSON before/after to record the desktop pointer and foreground app. Equal samples
support lack of interference during that test but are not continuous monitoring.

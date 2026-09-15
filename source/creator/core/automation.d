/**
 * Opt-in, isolated GUI sessions. Commands enter ImGui, not the OS event queue.
 * The normal SDL backend is deliberately not initialized in these sessions:
 * it polls the shared cursor, captures it, and updates the system clipboard/IME.
 */
module creator.core.automation;

import bindbc.imgui;
import bindbc.opengl;
import bindbc.sdl;
import std.exception : enforce;
import std.file : exists, mkdir, readText, write, rename, remove, getSize;
import std.json;
import std.path : absolutePath, buildPath;
import std.process : environment;
import std.string : toStringz;
import std.math : isFinite;
import std.datetime.stopwatch : MonoTime;

bool incAutomationEnabled;
bool incAutomationFinished;
private {
    string sessionDir;
    JSONValue[] steps;
    size_t nextStep;
    int waiting;
    bool pending;
    long requestId;
    ulong frame;
    MonoTime lastRequest;
    bool stopAfterReply;
    bool ownsSession;
    int recordingFrames;
    int recordedFrames;
    string recordingDir;
}

// Native dialogs and browser launches cannot use the private ImGui input path.
bool incAutomationBlockDesktopAction() {
    if (!incAutomationEnabled) return false;
    import creator.widgets.dialog : incDialog;
    incDialog("Background GUI session",
        "This action opens a desktop window and is unavailable in this session. " ~
        "Pass a model copy at startup, and use Save to save that copy.");
    return true;
}

void incAutomationShutdown() {
    if (!ownsSession) return;
    auto ready = buildPath(sessionDir, "ready.json");
    if (exists(ready)) remove(ready);
}

string[] incAutomationConfigure(string[] args) {
    if (args.length < 2 || args[1] != "--gui-automation") return args;
    incAutomationEnabled = true;
    enforce(args.length == 3 || args.length == 4,
        "usage: inochi-creator --gui-automation <new-session-directory> [model-copy.inx]");
    sessionDir = absolutePath(args[2]);
    enforce(!exists(sessionDir), "automation session directory must not already exist");
    mkdir(sessionDir);
    ownsSession = true;
    version(Posix) {
        import core.sys.posix.sys.stat : chmod;
        import std.conv : octal;
        enforce(chmod(sessionDir.toStringz, octal!"700") == 0, "cannot protect session directory");
    }
    // Do not read or overwrite the user's normal settings/layout/autosaves.
    environment["INOCHI_CONFIG_PATH"] = buildPath(sessionDir, "config");
    lastRequest = MonoTime.currTime;
    return args.length == 4 ? [args[0], args[3]] : [args[0]];
}

void incAutomationInit() {
    auto io = igGetIO();
    io.ConfigFlags &= ~ImGuiConfigFlags.ViewportsEnable;
    io.ConfigFlags |= ImGuiConfigFlags.NoMouseCursorChange;
    io.BackendPlatformName = "creator_isolated_input";
    // This mode has no native clipboard, IME, cursor or platform window backend.
    io.GetClipboardTextFn = null;
    io.SetClipboardTextFn = null;
    io.SetPlatformImeDataFn = null;
    ImGuiIO_AddFocusEvent(io, true);
}

private double number(JSONValue v, string name) {
    auto n = v[name].get!double;
    enforce(n.isFinite && n >= -100000 && n <= 100000, "invalid coordinate/value");
    return n;
}

// Validate the complete request before delivering any input.
private void validateSteps(JSONValue[] values) {
    enforce(values.length <= 600, "at most 600 steps per request");
    long totalFrames;
    foreach (i, s; values) {
        totalFrames++;
        switch (s["type"].str) {
            case "move": number(s, "x"); number(s, "y"); break;
            case "button":
                enforce(s["button"].integer >= 0 && s["button"].integer < 5, "invalid mouse button");
                s["down"].boolean;
                break;
            case "key":
                enforce(s["key"].integer >= ImGuiKey.Tab && s["key"].integer < ImGuiKey.COUNT,
                    "key must be a named ImGuiKey value");
                s["down"].boolean;
                break;
            case "text":
                enforce(s["text"].str.length <= 16384, "text too long");
                foreach (c; s["text"].str) enforce(c != '\0', "text contains NUL");
                break;
            case "wheel": number(s, "x"); number(s, "y"); break;
            case "wait":
                auto count = s["frames"].integer;
                enforce(count >= 1 && count <= 600, "wait must be 1..600 frames");
                totalFrames += count - 1;
                break;
            case "resize":
                enforce(s["width"].integer >= 640 && s["width"].integer <= 2048 &&
                        s["height"].integer >= 480 && s["height"].integer <= 1600,
                        "hidden window size must be 640..2048 by 480..1600");
                break;
            case "record":
                enforce(i == values.length-1, "record must be the last step");
                auto count = s["frames"].integer;
                enforce(count >= 2 && count <= 1200 && count % 2 == 0,
                        "record requires an even frame count in 2..1200");
                totalFrames += count-1;
                break;
            case "release": break;
            case "stop":
                enforce(i == values.length-1, "stop must be the last step");
                break;
            default: throw new Exception("unknown input step");
        }
    }
    enforce(totalFrames <= 1200, "request exceeds 1200 frames");
}

private void releaseInput() {
    auto io = igGetIO();
    ImGuiIO_ClearInputKeys(io);
    ImGuiIO_ClearInputCharacters(io);
    foreach (b; 0..5) ImGuiIO_AddMouseButtonEvent(io, b, false);
}

private void atomicJSON(string name, JSONValue value) {
    auto dest = buildPath(sessionDir, name);
    write(dest ~ ".tmp", value.toPrettyString());
    rename(dest ~ ".tmp", dest);
}

void incAutomationNewFrame(SDL_Window* window) {
    auto io = igGetIO();
    int w, h, dw, dh;
    SDL_GetWindowSize(window, &w, &h);
    SDL_GL_GetDrawableSize(window, &dw, &dh);
    io.DisplaySize = ImVec2(w, h);
    io.DisplayFramebufferScale = ImVec2(cast(float)dw/w, cast(float)dh/h);
    io.DeltaTime = 1.0f/60;
    frame++;

    // A lost client cannot leave an unattended process or held input forever.
    if ((MonoTime.currTime - lastRequest).total!"seconds" > 300) {
        releaseInput();
        incAutomationFinished = true;
        return;
    }
    auto request = buildPath(sessionDir, "request.json");
    if (!pending && exists(request)) {
        try {
            enforce(getSize(request) <= 1024*1024, "request too large");
            auto value = parseJSON(readText(request));
            remove(request);
            requestId = value["id"].integer;
            steps = value["steps"].array;
            validateSteps(steps);
            nextStep = 0;
            waiting = 0;
            pending = true;
            lastRequest = MonoTime.currTime;
        } catch (Exception e) {
            if (exists(request)) remove(request);
            steps = null;
            releaseInput();
            atomicJSON("response.json", JSONValue([
                "id": JSONValue(requestId), "ok": JSONValue(false), "error": JSONValue(e.msg)]));
        }
    }
    if (waiting > 0) { waiting--; return; }
    if (!pending || nextStep >= steps.length) return;
    auto s = steps[nextStep++];
    switch (s["type"].str) {
        case "move": ImGuiIO_AddMousePosEvent(io, cast(float)number(s,"x"), cast(float)number(s,"y")); break;
        case "button": ImGuiIO_AddMouseButtonEvent(io, cast(int)s["button"].integer, s["down"].boolean); break;
        case "key": ImGuiIO_AddKeyEvent(io, cast(ImGuiKey)s["key"].integer, s["down"].boolean); break;
        case "text": ImGuiIO_AddInputCharactersUTF8(io, s["text"].str.toStringz); break;
        case "wheel": ImGuiIO_AddMouseWheelEvent(io, cast(float)number(s,"x"), cast(float)number(s,"y")); break;
        case "wait": waiting = cast(int)s["frames"].integer-1; break;
        case "resize":
            SDL_SetWindowSize(window, cast(int)s["width"].integer, cast(int)s["height"].integer);
            break;
        case "record":
            import std.conv : to;
            recordingDir = buildPath(sessionDir, "recording-" ~ requestId.to!string);
            enforce(!exists(recordingDir), "recording directory already exists");
            mkdir(recordingDir);
            recordingFrames = cast(int)s["frames"].integer;
            recordedFrames = 0;
            break;
        case "release": releaseInput(); break;
        case "stop": releaseInput(); stopAfterReply = true; break;
        default: assert(0);
    }
}

void incAutomationEndFrame(SDL_Window* window) {
    if (frame == 3) atomicJSON("ready.json", JSONValue(["ready": JSONValue(true)]));
    if (recordingFrames > 0) {
        // Capture each second simulated frame: exact 30 fps, including physics.
        // Disk/encoding delays do not change the fixed 1/60 s GUI clock.
        if (recordingFrames % 2 == 0) {
            import std.format : format;
            enforce(captureGUI(window, buildPath(recordingDir,
                format("frame-%04d.png", recordedFrames))) == 0, "recording write failed");
            recordedFrames++;
        }
        recordingFrames--;
        if (recordingFrames > 0) return;
    }
    if (!pending || nextStep != steps.length || waiting != 0) return;
    // Two settle frames allow ImGui's input queue and click-release actions to
    // complete before acknowledging and capturing the resulting GUI.
    static int settled;
    if (settled++ < 2) return;
    settled = 0;
    pending = false;
    auto io = igGetIO();
    int w, h;
    SDL_GL_GetDrawableSize(window, &w, &h);
    auto error = captureGUI(window, buildPath(sessionDir,"frame.tmp.png"));
    if (error == 0) rename(buildPath(sessionDir,"frame.tmp.png"),buildPath(sessionDir,"frame.png"));
    atomicJSON("response.json", JSONValue([
        "id": JSONValue(requestId), "ok": JSONValue(error == 0),
        "frame": JSONValue(frame), "width": JSONValue(w), "height": JSONValue(h),
        "logicalWidth": JSONValue(io.DisplaySize.x), "logicalHeight": JSONValue(io.DisplaySize.y),
        "mouseX": JSONValue(io.MousePos.x), "mouseY": JSONValue(io.MousePos.y),
        "activeId": JSONValue(igGetActiveID()),
        "recordingDir": JSONValue(recordingDir), "recordedFrames": JSONValue(recordedFrames)]));
    recordingDir = null;
    recordedFrames = 0;
    steps = null;
    if (stopAfterReply) incAutomationFinished = true;
}

private int captureGUI(SDL_Window* window, string filename) {
    int w, h;
    SDL_GL_GetDrawableSize(window, &w, &h);
    auto pixels = new ubyte[cast(size_t)w*h*4];
    glPixelStorei(GL_PACK_ALIGNMENT, 1);
    glReadPixels(0, 0, w, h, GL_RGBA, GL_UNSIGNED_BYTE, pixels.ptr);
    // OpenGL stores the bottom row first.
    auto row = new ubyte[w*4];
    foreach (y; 0..h/2) {
        auto top = pixels[y*w*4..(y+1)*w*4];
        auto bottom = pixels[(h-1-y)*w*4..(h-y)*w*4];
        row[] = top[]; top[] = bottom[]; bottom[] = row[];
    }
    import imagefmt : write_image;
    return write_image(filename, w,h,pixels,4);
}

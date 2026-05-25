/*
    Copyright © 2020-2023, Inochi2D Project
    Distributed under the 2-Clause BSD License, see LICENSE file.
    
    Authors: Luna Nielsen
*/
module creator.cli;

import std.exception : enforce;
import std.file : rename;
import std.format : format;
import std.path : baseName;
import std.stdio;
import std.string : fromStringz, replace, toStringz;

import bindbc.opengl;
import bindbc.sdl;
import creator.ext : ExPuppet, incInitExt;
import inochi2d;

version(OSX) {
    enum const(char)*[] INC_CLI_SDL_VERSIONS = ["libSDL2.dylib", "libSDL2-2.0.dylib", "libSDL2-2.0.0.dylib"];
} else version(Windows) {
    enum const(char)*[] INC_CLI_SDL_VERSIONS = ["SDL2.dll"];
} else {
    enum const(char)*[] INC_CLI_SDL_VERSIONS = [
        "libSDL2-2.0.so.0",
        "libSDL2-2.0.so",
        "libSDL2.so",
        "/usr/local/lib/libSDL2-2.0.so.0",
        "/usr/local/lib/libSDL2-2.0.so",
        "/usr/local/lib/libSDL2.so",
    ];
}

private {
    bool incCliRuntimeInitialized;
    SDL_Window* incCliWindow;
    SDL_GLContext incCliGlContext;
}

/**
    Runs the headless Creator CLI when the process was launched with --cli or
    --headless. Returns false for normal GUI launches.
*/
bool incRunCliIfRequested(string[] args, out int exitCode) {
    exitCode = 0;
    if (args.length < 2) return false;
    if (args[1] != "--cli" && args[1] != "--headless") return false;

    try {
        exitCode = incRunCli(args[2 .. $]);
    } catch (Throwable ex) {
        stderr.writeln("error: ", ex.msg);
        debug stderr.writeln(ex.info);
        exitCode = 1;
    }

    return true;
}

private int incRunCli(string[] args) {
    if (args.length == 0 || args[0] == "help" || args[0] == "--help" || args[0] == "-h") {
        incPrintUsage();
        return 0;
    }

    switch (args[0]) {
        case "inspect":
            enforce(args.length == 2, "usage: inochi-creator --cli inspect <model.inx>");
            incInspect(args[1]);
            return 0;
        case "validate":
            enforce(args.length == 2, "usage: inochi-creator --cli validate <model.inx>");
            incValidate(args[1]);
            return 0;
        case "roundtrip":
            enforce(args.length == 3, "usage: inochi-creator --cli roundtrip <input.inx> <output.inx>");
            incRoundtrip(args[1], args[2]);
            return 0;
        default:
            throw new Exception("unknown CLI command: " ~ args[0]);
    }
}

private void incPrintUsage() {
    writeln("Inochi Creator headless CLI");
    writeln("");
    writeln("Usage:");
    writeln("  inochi-creator --cli inspect <model.inx>");
    writeln("  inochi-creator --cli validate <model.inx>");
    writeln("  inochi-creator --cli roundtrip <input.inx> <output.inx>");
    writeln("");
    writeln("Commands:");
    writeln("  inspect    Load a model and print structural summary JSON.");
    writeln("  validate   Load a model and exit non-zero if it cannot be read.");
    writeln("  roundtrip  Load a model and write it back to a new .inx file.");
}

private Puppet incLoadCliPuppet(string path) {
    incInitCliRuntime();
    incInitExt();

    Puppet puppet = inLoadPuppet!ExPuppet(path);
    enforce(puppet !is null, "failed to load puppet");
    enforce(puppet.root !is null, "puppet has no root node");
    puppet.rescanNodes();
    return puppet;
}

private void incInitCliRuntime() {
    if (incCliRuntimeInitialized) return;

    SDLSupport sdlSupport = SDLSupport.noLibrary;
    foreach (ver; INC_CLI_SDL_VERSIONS) {
        sdlSupport = loadSDL(ver);
        if (sdlSupport != SDLSupport.noLibrary && sdlSupport != SDLSupport.badLibrary) break;
    }

    enforce(sdlSupport != SDLSupport.noLibrary, "SDL2 library not found");
    enforce(sdlSupport != SDLSupport.badLibrary, "bad SDL2 library found");
    enforce(SDL_Init(SDL_INIT_VIDEO) == 0, "error initializing SDL2: %s".format(SDL_GetError().fromStringz));

    SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK, SDL_GLprofile.SDL_GL_CONTEXT_PROFILE_CORE);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION, 3);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION, 2);
    SDL_GL_SetAttribute(SDL_GL_DOUBLEBUFFER, 1);
    SDL_GL_SetAttribute(SDL_GL_DEPTH_SIZE, 24);
    SDL_GL_SetAttribute(SDL_GL_STENCIL_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_RED_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_GREEN_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_BLUE_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_ALPHA_SIZE, 8);

    auto flags = cast(SDL_WindowFlags)(SDL_WINDOW_OPENGL | SDL_WINDOW_HIDDEN);
    incCliWindow = SDL_CreateWindow(
        "Inochi Creator CLI".toStringz,
        SDL_WINDOWPOS_UNDEFINED,
        SDL_WINDOWPOS_UNDEFINED,
        64,
        64,
        flags
    );
    enforce(incCliWindow !is null, "failed to create hidden SDL window: %s".format(SDL_GetError().fromStringz));

    incCliGlContext = SDL_GL_CreateContext(incCliWindow);
    if (!incCliGlContext) {
        SDL_DestroyWindow(incCliWindow);
        incCliWindow = null;
        SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK, SDL_GLprofile.SDL_GL_CONTEXT_PROFILE_CORE);
        SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION, 3);
        SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION, 1);
        incCliWindow = SDL_CreateWindow(
            "Inochi Creator CLI".toStringz,
            SDL_WINDOWPOS_UNDEFINED,
            SDL_WINDOWPOS_UNDEFINED,
            64,
            64,
            flags
        );
        enforce(incCliWindow !is null, "failed to create hidden SDL window: %s".format(SDL_GetError().fromStringz));
        incCliGlContext = SDL_GL_CreateContext(incCliWindow);
    }
    enforce(incCliGlContext !is null, "failed to create GL context: %s".format(SDL_GetError().fromStringz));

    auto glSupport = loadOpenGL();
    enforce(glSupport != GLSupport.noLibrary, "OpenGL library could not be loaded");
    enforce(glSupport != GLSupport.noContext, "no valid OpenGL context was found");

    inInit(() { return 0.0; });
    incCliRuntimeInitialized = true;
}

private void incInspect(string path) {
    auto puppet = incLoadCliPuppet(path);

    writeln("{");
    writefln(`  "file": "%s",`, incJsonEscape(path.baseName));
    writefln(`  "nodes": %s,`, incCountNodes(puppet.root));
    writefln(`  "parts": %s,`, puppet.getAllParts().length);
    writefln(`  "parameters": %s,`, puppet.parameters.length);
    writefln(`  "animations": %s,`, puppet.getAnimations().length);
    writefln(`  "textures": %s`, puppet.textureSlots.length);
    writeln("}");
}

private void incValidate(string path) {
    auto puppet = incLoadCliPuppet(path);
    writefln("ok: %s nodes, %s parts, %s parameters", incCountNodes(puppet.root), puppet.getAllParts().length, puppet.parameters.length);
}

private void incRoundtrip(string inputPath, string outputPath) {
    auto puppet = incLoadCliPuppet(inputPath);
    puppet.populateTextureSlots();

    string swapPath = outputPath ~ ".swp";
    inWriteINPPuppet(puppet, swapPath);
    rename(swapPath, outputPath);
    writeln("ok: wrote ", outputPath.baseName);
}

private size_t incCountNodes(Node node) {
    size_t count = 1;
    foreach (child; node.children) {
        count += incCountNodes(child);
    }
    return count;
}

private string incJsonEscape(string value) {
    return value
        .replace(`\`, `\\`)
        .replace(`"`, `\"`)
        .replace("\n", `\n`)
        .replace("\r", `\r`)
        .replace("\t", `\t`);
}

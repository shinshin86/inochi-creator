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
import creator.ext : ExParameterGroup, ExPuppet, incInitExt;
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
        case "parameters":
            enforce(args.length == 2, "usage: inochi-creator --cli parameters <model.inx>");
            incParameters(args[1]);
            return 0;
        case "nodes":
            enforce(args.length == 2 || args.length == 3, "usage: inochi-creator --cli nodes <model.inx> [name-filter]");
            incNodes(args[1], args.length == 3 ? args[2] : "");
            return 0;
        case "rig-check":
            enforce(args.length == 2, "usage: inochi-creator --cli rig-check <model.inx>");
            incRigCheck(args[1]);
            return 0;
        case "compare":
            enforce(args.length == 3, "usage: inochi-creator --cli compare <left.inx> <right.inx>");
            incCompare(args[1], args[2]);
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
    writeln("  inochi-creator --cli parameters <model.inx>");
    writeln("  inochi-creator --cli nodes <model.inx> [name-filter]");
    writeln("  inochi-creator --cli rig-check <model.inx>");
    writeln("  inochi-creator --cli compare <left.inx> <right.inx>");
    writeln("  inochi-creator --cli roundtrip <input.inx> <output.inx>");
    writeln("");
    writeln("Commands:");
    writeln("  inspect    Load a model and print structural summary JSON.");
    writeln("  validate   Load a model and exit non-zero if it cannot be read.");
    writeln("  parameters Print parameter summary JSON.");
    writeln("  nodes      Print node summary JSON, optionally filtered by name.");
    writeln("  rig-check  Check whether common motion rig categories are present.");
    writeln("  compare    Compare two model structural summaries.");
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

private struct incModelSummary {
    size_t nodes;
    size_t parts;
    size_t parameters;
    size_t animations;
    size_t textures;
}

private incModelSummary incSummarize(Puppet puppet) {
    incModelSummary summary;
    summary.nodes = incCountNodes(puppet.root);
    summary.parts = puppet.getAllParts().length;
    summary.parameters = incCollectParameters(puppet).length;
    summary.animations = puppet.getAnimations().length;
    summary.textures = puppet.textureSlots.length;
    return summary;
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
    auto summary = incSummarize(puppet);

    writeln("{");
    writefln(`  "file": "%s",`, incJsonEscape(path.baseName));
    writefln(`  "nodes": %s,`, summary.nodes);
    writefln(`  "parts": %s,`, summary.parts);
    writefln(`  "parameters": %s,`, summary.parameters);
    writefln(`  "animations": %s,`, summary.animations);
    writefln(`  "textures": %s`, summary.textures);
    writeln("}");
}

private void incValidate(string path) {
    auto puppet = incLoadCliPuppet(path);
    auto summary = incSummarize(puppet);
    writefln("ok: %s nodes, %s parts, %s parameters", summary.nodes, summary.parts, summary.parameters);
}

private void incParameters(string path) {
    auto puppet = incLoadCliPuppet(path);
    auto parameters = incCollectParameters(puppet);

    writeln("{");
    writefln(`  "file": "%s",`, incJsonEscape(path.baseName));
    writeln(`  "parameters": [`);
    foreach (i, parameter; parameters) {
        writefln(`    { "name": "%s", "uuid": %s, "vec2": %s, "min": [%s, %s], "max": [%s, %s], "axisPoints": [%s, %s] }%s`,
            incJsonEscape(parameter.name),
            parameter.uuid,
            parameter.isVec2 ? "true" : "false",
            parameter.min.x,
            parameter.min.y,
            parameter.max.x,
            parameter.max.y,
            parameter.axisPointCount(0),
            parameter.axisPointCount(1),
            i + 1 == parameters.length ? "" : ","
        );
    }
    writeln("  ]");
    writeln("}");
}

private void incNodes(string path, string filter) {
    import std.algorithm.searching : canFind;
    import std.string : toLower;

    auto puppet = incLoadCliPuppet(path);
    Node[] nodes;
    incCollectNodes(puppet.root, nodes);
    auto normalizedFilter = filter.toLower;

    writeln("{");
    writefln(`  "file": "%s",`, incJsonEscape(path.baseName));
    writeln(`  "nodes": [`);
    size_t written;
    foreach (node; nodes) {
        if (filter.length > 0 && !node.name.toLower.canFind(normalizedFilter)) continue;
        if (written > 0) writeln(",");
        writef(`    { "name": "%s", "uuid": %s, "type": "%s", "children": %s, "supportedParams": %s }`,
            incJsonEscape(node.name),
            node.uuid,
            incJsonEscape(node.typeId),
            node.children.length,
            incJsonStringArray(incSupportedNodeParams(node))
        );
        written++;
    }
    writeln("");
    writeln("  ]");
    writeln("}");
}

private void incRigCheck(string path) {
    auto puppet = incLoadCliPuppet(path);
    auto parameters = incCollectParameters(puppet);

    auto categories = [
        incRigCategory("head", ["head", "face angle", "angle"]),
        incRigCategory("body", ["body", "torso", "breath"]),
        incRigCategory("mouth", ["mouth", "口"]),
        incRigCategory("eyes", ["eye", "eyes", "目"]),
        incRigCategory("brows", ["brow", "眉"]),
        incRigCategory("arms", ["arm", "腕", "shoulder", "肩"]),
        incRigCategory("hands", ["hand", "手"]),
        incRigCategory("hair", ["hair", "髪"]),
        incRigCategory("clothes", ["skirt", "cloth", "sleeve", "服", "袖"]),
        incRigCategory("lowerBody", ["leg", "foot", "腰", "脚", "足"]),
        incRigCategory("tail", ["tail", "尻尾"])
    ];

    writeln("{");
    writefln(`  "file": "%s",`, incJsonEscape(path.baseName));
    writeln(`  "categories": [`);
    foreach (i, category; categories) {
        auto matches = incFindParameterMatches(parameters, category.patterns);
        writefln(`    { "name": "%s", "present": %s, "matches": %s }%s`,
            category.name,
            matches.length > 0 ? "true" : "false",
            incJsonStringArray(matches),
            i + 1 == categories.length ? "" : ","
        );
    }
    writeln("  ]");
    writeln("}");
}

private void incCompare(string leftPath, string rightPath) {
    auto left = incSummarize(incLoadCliPuppet(leftPath));
    auto right = incSummarize(incLoadCliPuppet(rightPath));

    writeln("{");
    writefln(`  "left": "%s",`, incJsonEscape(leftPath.baseName));
    writefln(`  "right": "%s",`, incJsonEscape(rightPath.baseName));
    writeln(`  "diff": {`);
    writefln(`    "nodes": %s,`, cast(long)right.nodes - cast(long)left.nodes);
    writefln(`    "parts": %s,`, cast(long)right.parts - cast(long)left.parts);
    writefln(`    "parameters": %s,`, cast(long)right.parameters - cast(long)left.parameters);
    writefln(`    "animations": %s,`, cast(long)right.animations - cast(long)left.animations);
    writefln(`    "textures": %s`, cast(long)right.textures - cast(long)left.textures);
    writeln("  }");
    writeln("}");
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

private void incCollectNodes(Node node, ref Node[] nodes) {
    if (node is null) return;
    nodes ~= node;
    foreach (child; node.children) {
        incCollectNodes(child, nodes);
    }
}

private Parameter[] incCollectParameters(Puppet puppet) {
    Parameter[] parameters;
    foreach (parameter; puppet.parameters) {
        incCollectParameter(parameter, parameters);
    }
    return parameters;
}

private void incCollectParameter(Parameter parameter, ref Parameter[] parameters) {
    if (parameter is null) return;

    if (auto group = cast(ExParameterGroup)parameter) {
        foreach (child; group.children) {
            incCollectParameter(child, parameters);
        }
        return;
    }

    parameters ~= parameter;
}

private struct incRigCategory {
    string name;
    string[] patterns;
}

private string[] incFindParameterMatches(Parameter[] parameters, string[] patterns) {
    import std.algorithm.searching : canFind;
    import std.string : toLower;

    string[] matches;
    foreach (parameter; parameters) {
        auto name = parameter.name.toLower;
        foreach (pattern; patterns) {
            if (name.canFind(pattern.toLower)) {
                matches ~= parameter.name;
                break;
            }
        }
    }
    return matches;
}

private string incJsonStringArray(string[] values) {
    string result = "[";
    foreach (i, value; values) {
        if (i > 0) result ~= ", ";
        result ~= `"` ~ incJsonEscape(value) ~ `"`;
    }
    result ~= "]";
    return result;
}

private string[] incSupportedNodeParams(Node node) {
    static immutable string[] candidates = [
        "zSort",
        "transform.t.x",
        "transform.t.y",
        "transform.t.z",
        "transform.r.x",
        "transform.r.y",
        "transform.r.z",
        "transform.s.x",
        "transform.s.y",
        "deform",
        "opacity"
    ];

    string[] supported;
    foreach (candidate; candidates) {
        if (node.hasParam(candidate)) supported ~= candidate;
    }
    return supported;
}

private string incJsonEscape(string value) {
    return value
        .replace(`\`, `\\`)
        .replace(`"`, `\"`)
        .replace("\n", `\n`)
        .replace("\r", `\r`)
        .replace("\t", `\t`);
}

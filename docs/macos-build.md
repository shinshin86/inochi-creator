# Building on macOS

This document describes a local Apple Silicon build of Inochi Creator.

The current macOS release binaries may fail on recent macOS versions because
they were built with an older D runtime. Building from source with a recent LDC
toolchain avoids that runtime issue.

## Requirements

- macOS on Apple Silicon
- Xcode Command Line Tools
- Homebrew
- LDC 1.42.0 or newer
- DUB
- CMake
- pkg-config

Install the Homebrew dependencies:

```bash
brew install ldc dub cmake pkgconf
```

Check the compiler and package manager:

```bash
ldc2 --version
dub --version
```

## Dependencies

Inochi Creator currently needs local checkouts for some forked dependencies.

Until the macOS CMake fixes are available upstream in `i2d-imgui`, use a branch
that contains those fixes. For example:

```bash
mkdir -p tmp/macos-build-deps
cd tmp/macos-build-deps

git clone https://github.com/shinshin86/i2d-imgui.git --recurse-submodules
git clone https://github.com/Inochi2D/dcv-i2d.git

cd i2d-imgui
git switch macos-cmake-fix
git submodule update --init --recursive

cd ../../..
dub add-local tmp/macos-build-deps/i2d-imgui "0.8.1"
dub add-local tmp/macos-build-deps/dcv-i2d "0.3.0"
```

If the `macos-cmake-fix` branch has already been merged upstream, clone the
upstream `Inochi2D/i2d-imgui` repository and use the merged branch or tag
instead.

## Build

Build the metadata first:

```bash
dub build --config=meta
```

Build an Apple Silicon application bundle:

```bash
dub build --build=release --compiler=ldc2 --config=osx-full --arch=arm64-apple-macos
```

Finish the macOS app bundle:

```bash
bash build-aux/osx/osxbundle.sh
```

The generated application is:

```text
out/Inochi Creator.app
```

## Run

Launch the app from Finder or with:

```bash
open "out/Inochi Creator.app"
```

To verify the binary architecture:

```bash
file "out/Inochi Creator.app/Contents/MacOS/inochi-creator"
```

The local Apple Silicon build should report a Mach-O `arm64` executable.

## Notes

- This document covers the local Apple Silicon path. The universal macOS build
  path also builds `x86_64` and combines binaries with `lipo`.
- Signing, notarization, and DMG generation are separate packaging steps.
- `out/`, `.dub/`, and local dependency checkouts under `tmp/` are build
  artifacts and should not be committed.

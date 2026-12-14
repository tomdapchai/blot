#!/bin/sh
# Runs the test suite with swift-testing.
#
# Command Line Tools ships Testing.framework but does not put its directory on
# SwiftPM's default search path, so `swift test` alone fails with
# "no such module 'Testing'". These flags point the compiler and the linker at
# the toolchain's copy. XCTest is not shipped with Command Line Tools at all,
# so this project's tests must use swift-testing (`import Testing`).
set -eu

cd "$(dirname "$0")"

FRAMEWORKS=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
LIBDIR=/Library/Developer/CommandLineTools/Library/Developer/usr/lib

# A stray LIBRARY_PATH in the shell profile makes the linker print a warning
# on every build; the tests should stay quiet.
unset LIBRARY_PATH 2>/dev/null || true

exec swift test \
    -Xswiftc -F -Xswiftc "$FRAMEWORKS" \
    -Xswiftc -I -Xswiftc "$FRAMEWORKS/Testing.framework/Modules" \
    -Xlinker -F -Xlinker "$FRAMEWORKS" \
    -Xlinker -framework -Xlinker Testing \
    -Xlinker -rpath -Xlinker "$FRAMEWORKS" \
    -Xlinker -rpath -Xlinker "$LIBDIR" \
    "$@"

#!/bin/sh
# Recompile every runtime MoonScript module (including those in subdirectories)
# and refresh its fingerprint sidecar. test/, tools/, moonscript/ and tmp/ are
# deliberately untouched: they are not runtime plugin modules. moonc produces
# the .lua, the sidecar stores the sha256 of the .moon without a trailing
# newline, exactly as the loader expects.
set -eu

cd "$(dirname "$0")/.."

find . -type d \( -name test -o -name tools -o -name moonscript -o -name tmp \) -prune -o \
    -type f -name '*.moon' -print | sed 's|^\./||' | sort |
while IFS= read -r moon; do
    lua=${moon%.moon}.lua
    hash=$lua.sha256
    # `moonc -p` is the same compiler output as `moonc <file>`, on stdout.
    moonc -p "$moon" > "$lua"
    printf '%s' "$(sha256sum "$moon" | cut -d ' ' -f 1)" > "$hash"
    echo "refreshed $lua + $hash"
done

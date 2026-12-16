#!/bin/bash
# Run from the translation root after make -f ios/Makefile libs.
set -eu
target=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
python3 "$target/scripts/assist_defaults.py" gen "$work"
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
jobs=()
for file in "$work"/code_*.c; do
    xcrun clang -target arm64-apple-ios26.0 -isysroot "$sdk" -O2 -g0 -w -DRT_RELAX_FP \
        -Iframework/runtime -Igen -c "$file" -o "${file%.c}.o" &
    jobs+=($!)
done
for job in "${jobs[@]}"; do
    wait "$job"
done
cp ios/build/libgame.a "$work/libgame.a"
ar rcs "$work/libgame.a" "$work"/code_*.o
mv "$work/libgame.a" "$target/build/libgame.a"
rm "$work"/code_*.c "$work"/code_*.o
rmdir "$work"

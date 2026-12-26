#!/bin/bash
# Builds the library Feather adds to apps for Fix Shared App Data, for iPhone and Apple TV.
# It's compressed so that it isn't seen as part of Feather's own code.
set -euo pipefail

cd "$(dirname "$0")"
OUT="../Feather/Resources"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

build() { # name, SDK, target
	xcrun --sdk "$2" clang -target "$3" -isysroot "$(xcrun --sdk "$2" --show-sdk-path)" \
		-dynamiclib -Os -Wall -Werror -fno-objc-arc -fapplication-extension \
		-install_name "@loader_path/FSG.dylib" -framework Foundation \
		SharedGroupsFix.m -o "$TMP/$1"
	xcrun strip -x "$TMP/$1"
	python3 - "$TMP/$1" "$OUT/SharedGroupsFix-$1.z" <<'PY'
import sys, zlib
squeeze = zlib.compressobj(9, zlib.DEFLATED, -15)
data = open(sys.argv[1], "rb").read()
open(sys.argv[2], "wb").write(squeeze.compress(data) + squeeze.flush())
PY
}

if [ "${1:-}" = "--mac" ]; then # for tests
	OUT="$2"
	build mac macosx arm64-apple-macos13
else
	build ios iphoneos arm64-apple-ios14
	build tvos appletvos arm64-apple-tvos14
fi

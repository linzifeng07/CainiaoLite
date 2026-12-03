#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OUT_DIR="${SCRIPT_DIR}/Build"
OUT_DYLIB="${OUT_DIR}/CainiaoLite.dylib"
SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"

mkdir -p "${OUT_DIR}"

echo "[build] SDK: ${SDK_PATH}"
xcrun clang \
  -arch arm64 \
  -isysroot "${SDK_PATH}" \
  -miphoneos-version-min=14.0 \
  -Wl,-no_fixup_chains \
  -fobjc-arc \
  -fmodules \
  -O2 \
  -Wall -Wextra -Wno-unused-parameter -Werror=unguarded-availability \
  -dynamiclib \
  -install_name "@rpath/CainiaoLite.dylib" \
  -compatibility_version 1.0.0 \
  -current_version 1.0.0 \
  -framework Foundation \
  -framework UIKit \
  -framework WebKit \
  -framework QuartzCore \
  -o "${OUT_DYLIB}" \
  "${SCRIPT_DIR}/Sources/CNLiteGlassUI.m" \
  "${SCRIPT_DIR}/Sources/CNLiteAutoImporter.m" \
  "${SCRIPT_DIR}/Sources/CNLiteAccountViewController.m" \
  "${SCRIPT_DIR}/Sources/CNLiteTweak.m"

echo "[build] Built ${OUT_DYLIB}"
ls -lh "${OUT_DYLIB}"

#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="RAWtoHDRHEIFMac"
APP_BUNDLE="build/${APP_NAME}.app"
BIN_PATH="${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

rm -rf build
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

echo "==> Compiling Swift sources..."
swiftc \
    -target arm64-apple-macos15.0 \
    -parse-as-library \
    -O \
    -framework SwiftUI \
    -framework AppKit \
    -framework CoreImage \
    -framework ImageIO \
    -framework UniformTypeIdentifiers \
    Sources/*.swift \
    -o "${BIN_PATH}"

cp Info.plist "${APP_BUNDLE}/Contents/Info.plist"

echo "==> Built: ${APP_BUNDLE}"
echo "Run with:  open ${APP_BUNDLE}"

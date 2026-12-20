#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
OUT_DIR="$ROOT_DIR/Frameworks"
XCFRAMEWORK="$OUT_DIR/Live2DCore.xcframework"
HEADERS_DIR="$SCRIPT_DIR/include"

cd "$SCRIPT_DIR"

echo "==> Building Live2DCore for iOS device (aarch64-apple-ios)..."
SDKROOT="$(xcrun --sdk iphoneos --show-sdk-path)" \
  IPHONEOS_DEPLOYMENT_TARGET=17.0 \
  cargo +nightly build --release --target aarch64-apple-ios

echo "==> Building Live2DCore for iOS Simulator (aarch64-apple-ios-sim)..."
SDKROOT="$(xcrun --sdk iphonesimulator --show-sdk-path)" \
  IPHONEOS_DEPLOYMENT_TARGET=17.0 \
  cargo +nightly build --release --target aarch64-apple-ios-sim

echo "==> Building Live2DCore for watchOS device arm64_32 (Apple Watch Ultra 1 / S4-S8)..."
SDKROOT="$(xcrun --sdk watchos --show-sdk-path)" \
  WATCHOS_DEPLOYMENT_TARGET=10.0 \
  cargo +nightly build --release -Z build-std=std,panic_abort --target arm64_32-apple-watchos

echo "==> Building Live2DCore for watchOS device arm64 (Apple Watch S9 / Ultra 2+)..."
SDKROOT="$(xcrun --sdk watchos --show-sdk-path)" \
  WATCHOS_DEPLOYMENT_TARGET=10.0 \
  cargo +nightly build --release -Z build-std=std,panic_abort --target aarch64-apple-watchos

echo "==> Building Live2DCore for watchOS Simulator (aarch64-apple-watchos-sim)..."
SDKROOT="$(xcrun --sdk watchsimulator --show-sdk-path)" \
  WATCHOS_DEPLOYMENT_TARGET=10.0 \
  cargo +nightly build --release -Z build-std=std,panic_abort --target aarch64-apple-watchos-sim

echo "==> Creating universal watchOS device static library (arm64_32 + arm64)..."
mkdir -p "$SCRIPT_DIR/target/watchos-universal"
lipo -create \
  "$SCRIPT_DIR/target/arm64_32-apple-watchos/release/liblive2d_core.a" \
  "$SCRIPT_DIR/target/aarch64-apple-watchos/release/liblive2d_core.a" \
  -output "$SCRIPT_DIR/target/watchos-universal/liblive2d_core.a"

echo "==> Creating Live2DCore.xcframework..."
rm -rf "$XCFRAMEWORK"
mkdir -p "$OUT_DIR"

xcodebuild -create-xcframework \
  -library "$SCRIPT_DIR/target/aarch64-apple-ios/release/liblive2d_core.a" -headers "$HEADERS_DIR" \
  -library "$SCRIPT_DIR/target/aarch64-apple-ios-sim/release/liblive2d_core.a" -headers "$HEADERS_DIR" \
  -library "$SCRIPT_DIR/target/watchos-universal/liblive2d_core.a" -headers "$HEADERS_DIR" \
  -library "$SCRIPT_DIR/target/aarch64-apple-watchos-sim/release/liblive2d_core.a" -headers "$HEADERS_DIR" \
  -output "$XCFRAMEWORK"

echo "==> Done: $XCFRAMEWORK"
ls -la "$XCFRAMEWORK"

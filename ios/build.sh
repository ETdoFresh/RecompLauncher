#!/bin/bash
set -eu
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export IPHONEOS_DEPLOYMENT_TARGET=16.0
sdk=${1:-iphonesimulator}
case "$sdk" in
    iphonesimulator) target=aarch64-apple-ios-sim ;;
    iphoneos) target=aarch64-apple-ios ;;
    *) exit 2 ;;
esac
if [ "$#" -gt 0 ]; then shift; fi
RL_SDK="$sdk" python3 prepare.py
xcodegen generate
cargo build --manifest-path src-tauri/Cargo.toml --locked --features custom-protocol --target "$target" --release
mkdir -p "build/$sdk"
ln -sf "../../src-tauri/target/$target/release/librecomp_ios.a" "build/$sdk/librecomp_ios.a"
xcodebuild -project RecompLauncher.xcodeproj -scheme RecompLauncher -configuration Release \
    -sdk "$sdk" -derivedDataPath build/DerivedData ARCHS=arm64 "$@" build

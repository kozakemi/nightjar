#!/usr/bin/env bash
# Builds nightjar-ios (the iOS/iPadOS app's C ABI over the shared engine) into
# protocol/target/ios/NightjarCore.xcframework, with device and simulator slices.
#
# Needs macOS with Xcode, and rustup with the aarch64-apple-ios and aarch64-apple-ios-sim
# targets (Intel simulators are not built).
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# protocol/.cargo/config.toml sets the aarch64 crypto cfgs, so cargo must run from here.
cd "$here"
out="$here/target/ios"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
profile="${IOS_PROFILE:-release}"
dir="$profile"
[ "$profile" = "dev" ] && dir=debug

for target in aarch64-apple-ios aarch64-apple-ios-sim; do
    cargo build --manifest-path "$here/Cargo.toml" -p nightjar-ios --profile "$profile" --target "$target" --locked
done

rm -rf "$out/NightjarCore.xcframework"
mkdir -p "$out"
xcodebuild -create-xcframework \
    -library "$here/target/aarch64-apple-ios/$dir/libnightjar_ios.a" -headers "$here/ios/include" \
    -library "$here/target/aarch64-apple-ios-sim/$dir/libnightjar_ios.a" -headers "$here/ios/include" \
    -output "$out/NightjarCore.xcframework"
echo "Wrote $out/NightjarCore.xcframework"

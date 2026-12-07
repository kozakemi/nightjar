#!/usr/bin/env bash
# Builds an unsigned Nightjar.ipa for iPhone and iPad (arm64 devices).
#
# The IPA is not signed: re-sign it before installing (Sideloadly, AltStore, `codesign`, or
# Xcode's Organizer). Needs macOS with Xcode, xcodegen (`brew install xcodegen`), and rustup
# with the aarch64-apple-ios target.
#
# Usage: scripts/build-ios-ipa.sh [output.ipa]    (default: ios/build/Nightjar.ipa)
# Env:   IOS_PROFILE=release|dev   Rust profile (default release)
#        CONFIGURATION=Release|Debug   Xcode configuration (default Release)
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
# Homebrew's rustup is keg-only; use it when cargo is not already on PATH.
if ! command -v cargo >/dev/null 2>&1 && [ -d /opt/homebrew/opt/rustup/bin ]; then
    export PATH="/opt/homebrew/opt/rustup/bin:$PATH"
fi
configuration="${CONFIGURATION:-Release}"
ipa="${1:-$root/ios/build/Nightjar.ipa}"
derived="$root/ios/build/derived"

for tool in cargo xcodegen xcodebuild; do
    command -v "$tool" >/dev/null 2>&1 || { echo "error: $tool not found" >&2; exit 1; }
done

# 1. Rust engine as an XCFramework (the device slice is what the IPA links).
"$root/protocol/build-ios.sh"

# 2. Xcode project, then an unsigned device build.
(cd "$root/ios" && xcodegen generate --quiet)
rm -rf "$derived"
xcodebuild -project "$root/ios/Nightjar.xcodeproj" -scheme Nightjar \
    -configuration "$configuration" -sdk iphoneos -destination 'generic/platform=iOS' \
    -derivedDataPath "$derived" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
    -quiet \
    build

app="$derived/Build/Products/$configuration-iphoneos/Nightjar.app"
[ -d "$app" ] || { echo "error: $app was not produced" >&2; exit 1; }

# 3. Payload/Nightjar.app, zipped.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/Payload"
cp -R "$app" "$work/Payload/"
mkdir -p "$(dirname "$ipa")"
rm -f "$ipa"
(cd "$work" && zip -qry "$ipa" Payload)
echo "Wrote $ipa ($(du -h "$ipa" | cut -f1), unsigned)"

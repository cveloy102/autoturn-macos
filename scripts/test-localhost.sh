#!/bin/bash
# Manual acceptance gate, does not toggle the VPN or use sudo.
set -euo pipefail
umask 077
ROOT=$(cd "$(dirname "$0")/.." && pwd)
if [ -x /Library/Developer/CommandLineTools/usr/bin/swiftc ]; then
  SWIFTC=/Library/Developer/CommandLineTools/usr/bin/swiftc
  SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk
else
  SWIFTC=$(xcrun --find swiftc)
  SDK=$(xcrun --sdk macosx --show-sdk-path)
fi
work=$(/usr/bin/mktemp -d /tmp/autoturn-localhost-test.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
"$SWIFTC" -sdk "$SDK" -module-cache-path "$work/modules" "$ROOT/TestsLoopback/main.swift" -o "$work/test-localhost"
"$work/test-localhost"

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dest="WMOS.app/Contents"
mkdir -p "$dest/MacOS"
cp Info.plist "$dest/Info.plist"
ditto Resources "$dest/Resources"
swiftc -target arm64-apple-macosx26.0 -swift-version 5 -parse-as-library src/*.swift -O -whole-module-optimization -o "$dest/MacOS/WMOS"
codesign --force --sign - WMOS.app
codesign --verify --deep --strict WMOS.app
if [[ "${1:-}" == "--dmg" ]]; then
  dmgbuild -s dmg.py WMOS WMOS.dmg
  hdiutil verify WMOS.dmg
fi

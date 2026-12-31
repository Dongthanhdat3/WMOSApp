#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dest="Sixtwo Launch.app/Contents"
mkdir -p "$dest/MacOS"
cp Info.plist "$dest/Info.plist"
ditto Resources "$dest/Resources"
swiftc -target arm64-apple-macosx26.0 -swift-version 5 -parse-as-library src/*.swift -O -whole-module-optimization -o "$dest/MacOS/Sixtwo Launch"
codesign --force --sign - "Sixtwo Launch.app"
codesign --verify --deep --strict "Sixtwo Launch.app"
if [[ "${1:-}" == "--dmg" ]]; then
  python3 Installer/package.py "Sixtwo Launch"
fi

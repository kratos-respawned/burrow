#!/bin/sh
set -e
cd "$(dirname "$0")"
mkdir -p build/Burrow.app/Contents/MacOS build/Burrow.app/Contents/Resources
swiftc -O checks/main.swift $(ls Sources/*.swift | grep -v main.swift) -o build/check && build/check
cp Info.plist build/Burrow.app/Contents/
cp Resources/Burrow.icns build/Burrow.app/Contents/Resources/
cp -R Resources/Fonts Resources/Art build/Burrow.app/Contents/Resources/
rm -rf build/Burrow.dSYM
swiftc -O -g Sources/*.swift -o build/Burrow
# Function names live in build/Burrow.dSYM so crash reports stay readable, the shipped binary goes without them.
strip -x build/Burrow
mv build/Burrow build/Burrow.app/Contents/MacOS/Burrow
# A real identity keeps the same designated requirement across builds, so macOS keeps Burrow's permissions.
identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ { print $2; exit }')
codesign -s "${identity:--}" --force build/Burrow.app
if [ "$1" = "install" ]; then
  pkill -x Burrow || true
  rm -rf ~/Applications/Burrow.app && mkdir -p ~/Applications && cp -R build/Burrow.app ~/Applications/
  open ~/Applications/Burrow.app
fi

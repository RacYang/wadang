#!/bin/zsh
# Renders all battery icon states to build/render/icons.png for visual checks.
set -e
cd "${0:A:h}/.."
S=Wadang/Wadang
B=$(mktemp -d)
cp tools/render-icons.swift "$B/main.swift"
swiftc -O -o "$B/render" $S/Battery/BatteryReading.swift $S/Battery/BatteryStatus.swift $S/StatusItem/BatteryIcon.swift "$B/main.swift"
mkdir -p build/render
"$B/render" build/render/icons.png
rm -rf "$B"

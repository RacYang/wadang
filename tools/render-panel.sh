#!/bin/zsh
# Renders the dial panel in every state to build/render/panel.png, the pulse to build/render/pulse.png,
# and the ring turned to where the power goes to build/render/use.png.
set -e
cd "${0:A:h}/.."
S=Wadang/Wadang
B=$(mktemp -d)
cp tools/render-panel.swift "$B/main.swift"
swiftc -O -o "$B/render" $S/Battery/*.swift $S/StatusItem/BatteryIcon.swift $S/StatusItem/BatteryPanel.swift $S/StatusItem/AppLabel.swift $S/StatusItem/DialPrint.swift $S/StatusItem/Card.swift "$B/main.swift"
mkdir -p build/render
"$B/render" build/render/panel.png build/render/pulse.png build/render/use.png
rm -rf "$B"

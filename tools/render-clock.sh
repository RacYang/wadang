#!/bin/zsh
# Renders the clock card states and the menu bar text to build/render/clock.png, and the opening
# replay frame by frame to build/render/clock-replay.png, for visual checks.
set -e
cd "${0:A:h}/.."
S=Wadang/Wadang
B=build/render-clock-bin
mkdir -p "$B" build/render
cp tools/render-clock.swift "$B/main.swift"
swiftc -O -o "$B/render" $S/Battery/*.swift $S/Clock/*.swift $S/StatusItem/BatteryIcon.swift \
    $S/StatusItem/BatteryPanel.swift $S/StatusItem/AppLabel.swift $S/StatusItem/DialPrint.swift $S/StatusItem/ClockPanel.swift $S/StatusItem/Card.swift "$B/main.swift"
"$B/render" build/render/clock.png build/render/clock-replay.png

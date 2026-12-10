#!/bin/zsh
# Renders the AI quota card states and the menu bar glyph to build/render/quota.png, and the
# design's card alone at 3x to build/render/quota-card@3x.png (docs/images/quota.png is it at 2x).
set -e
cd "${0:A:h}/.."
S=Wadang/Wadang
B=build/render-quota-bin
mkdir -p "$B" build/render
cp tools/render-quota.swift "$B/main.swift"
swiftc -O -o "$B/render" $S/Quota/*.swift $S/Update/Release.swift $S/StatusItem/QuotaPanel.swift \
    $S/StatusItem/QuotaGlyph.swift $S/StatusItem/Card.swift "$B/main.swift"
"$B/render" build/render/quota.png build/render/quota-card@3x.png

# Sourced by the render tools: builds `$1` (a .swift file in tools/) with the app's own sources,
# under the same settings, into `$BIN`. Run from the repository root.
B=build/render-bin/${1:r}
mkdir -p "$B" build/render
cp "tools/$1" "$B/main.swift"
# Its pictures lie beside it: an unbundled tool looks for them there.
cp Wadang/Wadang/Assets.xcassets/*.imageset/*.png "$B"
BIN=$B/render
swiftc -O -swift-version 6 -default-isolation MainActor \
    -enable-upcoming-feature NonisolatedNonsendingByDefault -enable-upcoming-feature InferIsolatedConformances \
    -enable-upcoming-feature MemberImportVisibility -o "$BIN" \
    Wadang/Wadang/**/*.swift~Wadang/Wadang/AppDelegate.swift~*/main.swift(N) tools/samples.swift "$B/main.swift"

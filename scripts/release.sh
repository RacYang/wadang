#!/bin/zsh
# Builds a Developer ID release of Wadang with the account signed in to Xcode.
#   scripts/release.sh submit   archive, sign with Developer ID and send to Apple's notary service
#   scripts/release.sh finish   once Apple has notarized it: export the stapled app and make the dmg
# Output: build/release/Wadang-<version>.dmg
set -euo pipefail
cd "${0:A:h}/.."
OUT=build/release
ARCHIVE=$OUT/Wadang.xcarchive

case "${1:-}" in
submit)
    rm -rf $OUT && mkdir -p $OUT
    xcodebuild -project Wadang/Wadang.xcodeproj -scheme Wadang -configuration Release \
        -destination 'generic/platform=macOS' -archivePath $ARCHIVE archive -quiet
    xcodebuild -exportArchive -archivePath $ARCHIVE -exportPath $OUT/submitted \
        -exportOptionsPlist scripts/ExportOptions.plist -allowProvisioningUpdates
    ;;
finish)
    xcodebuild -exportNotarizedApp -archivePath $ARCHIVE -exportPath $OUT/app
    APP=$OUT/app/Wadang.app
    VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" $APP/Contents/Info.plist)
    xcrun stapler validate $APP
    spctl --assess --type execute --verbose=2 $APP
    STAGE=$OUT/dmg && rm -rf $STAGE && mkdir -p $STAGE
    cp -R $APP $STAGE/ && ln -s /Applications $STAGE/Applications
    hdiutil create -volname Wadang -srcfolder $STAGE -fs APFS -format ULFO -ov $OUT/Wadang-$VERSION.dmg -quiet
    rm -rf $STAGE
    echo $OUT/Wadang-$VERSION.dmg
    ;;
*)
    echo "usage: $0 submit|finish" >&2; exit 2 ;;
esac

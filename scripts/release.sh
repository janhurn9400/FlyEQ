#!/bin/zsh
# Builds the release files into build/release/:
#   FlyEQ-<version>.dmg   macOS app, ad-hoc signed, Finder window with drag-to-Applications layout
#   FlyEQ-<version>.ipa   iOS app, unsigned, for AltStore / SideStore (they sign it on the device)
#   FlyEQ-<version>.apk   Android app, signed with the release key (~/.android/flyeq-release.properties, see android/README.md)
#   SHA256SUMS.txt
#   appcast.xml (repo root)  Sparkle feed for Mac updates, DMG signed with the EdDSA key (keychain account "flyeq")
# Usage: scripts/release.sh            (from anywhere; needs Xcode, xcodegen, python3, a JDK and the Android SDK)
# Set DEVELOPER_DIR to pick an Xcode, e.g. DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
set -euo pipefail

ROOT=${0:A:h:h}
OUT=$ROOT/build/release
WORK=$ROOT/build/work
cd $ROOT

VERSION=$(sed -n 's/.*MARKETING_VERSION: "\(.*\)"/\1/p' FlyEQ/project.yml)
echo "FlyEQ $VERSION"
rm -rf $OUT $WORK && mkdir -p $OUT $WORK

(cd FlyEQ && xcodegen -q)

# Tests first: nothing ships when RaceKit's tests fail.
(cd RaceKit && swift test -q)

# --- macOS ---------------------------------------------------------------
xcodebuild -project FlyEQ/FlyEQ.xcodeproj -scheme FlyEQ -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath $WORK/dd-mac build -quiet
APP=$WORK/dd-mac/Build/Products/Release/FlyEQ.app
codesign --verify --deep --strict $APP

# dmgbuild writes the Finder layout directly (no Finder scripting needed).
if [[ ! -x $ROOT/build/venv-release/bin/dmgbuild ]]; then
  python3 -m venv $ROOT/build/venv-release
  $ROOT/build/venv-release/bin/pip install -q -r scripts/requirements-release.txt
fi
tiffutil -cathidpicheck scripts/dmg/background.png scripts/dmg/background@2x.png -out $WORK/background.tiff
$ROOT/build/venv-release/bin/dmgbuild -s scripts/dmg/settings.py \
  -D app=$APP -D background=$WORK/background.tiff "FlyEQ" $OUT/FlyEQ-$VERSION.dmg

# --- iOS -----------------------------------------------------------------
xcodebuild -project FlyEQ/FlyEQ.xcodeproj -scheme FlyEQ -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath $WORK/dd-ios \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build -quiet
mkdir -p $WORK/ipa/Payload
cp -R $WORK/dd-ios/Build/Products/Release-iphoneos/FlyEQ.app $WORK/ipa/Payload/
# Ad-hoc signature carrying the entitlements (App Group for the widgets): signing services such as AltStore,
# SideStore or FlareStore re-sign the app and take the entitlements from the binary. Extension first, then the app.
IOSAPP=$WORK/ipa/Payload/FlyEQ.app
for appex in $IOSAPP/PlugIns/*.appex(N); do
  codesign -f -s - --entitlements FlyEQ/Widgets/FlyEQWidgets.entitlements $appex
done
codesign -f -s - --entitlements FlyEQ/Sources/FlyEQ-iOS.entitlements $IOSAPP
(cd $WORK/ipa && zip -qry $OUT/FlyEQ-$VERSION.ipa Payload)

# --- Android -------------------------------------------------------------
# Same version as the Apple apps (read from FlyEQ/project.yml by Gradle). An unsigned APK cannot be installed, and
# every release must carry the same key, so the build stops without the signing setup.
[[ -f android/keystore.properties || -f ~/.android/flyeq-release.properties ]] || { echo "Release key missing (~/.android/flyeq-release.properties), see android/README.md"; exit 1; }
(cd android && ./gradlew -q :race:test :app:assembleRelease)
APK=android/app/build/outputs/apk/release/app-release.apk
SDK=${ANDROID_HOME:-$HOME/Library/Android/sdk}
APKSIGNER=$(ls -d $SDK/build-tools/*(N) | tail -1)/apksigner
$APKSIGNER verify $APK
cp $APK $OUT/FlyEQ-$VERSION.apk

(cd $OUT && shasum -a 256 *.dmg *.ipa *.apk > SHA256SUMS.txt)

# App source for AltStore/SideStore: points at the IPA of the GitHub release v$VERSION. Commit it with the release.
# Pass the release notes to use them as the update text: RELEASE_NOTES=notes.md scripts/release.sh
python3 scripts/update-altstore-source.py ${RELEASE_NOTES:-}

# Feed for the Mac app's updates (Sparkle): points at the DMG of the GitHub release v$VERSION. Commit it with the release.
python3 scripts/update-appcast.py $WORK/dd-mac/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update ${RELEASE_NOTES:-}
echo "\nDone:"; ls -lh $OUT

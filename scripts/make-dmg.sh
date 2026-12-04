#!/bin/bash
# Builds Frame in Release and packs it into a disk image for testers, in build/.
#
# With a "Developer ID Application" certificate in the keychain, the app and image are signed
# with it and, if a notarytool profile is stored, notarized by Apple and stapled: they then
# open like any downloaded app. Without one the app is signed only to run, and macOS stops
# testers the first time they open it (see "Opening an alpha build" in the README).
#
#   scripts/make-dmg.sh
#
# Settings, all optional:
#   SIGN_IDENTITY   the certificate to sign with; by default the first Developer ID Application one
#   NOTARY_PROFILE  the notarytool keychain profile; default frame-notary. Store one with
#                   xcrun notarytool store-credentials frame-notary --apple-id … --team-id …
#   SKIP_NOTARIZE=1 sign but don't send to Apple
set -euo pipefail

cd "$(dirname "$0")/.."
root=$(pwd)
out="$root/build"
derived="$out/DerivedData"
notary_profile=${NOTARY_PROFILE:-frame-notary}

version=$(sed -n 's/.*MARKETING_VERSION = \(.*\);/\1/p' Frame.xcodeproj/project.pbxproj | head -1)
# Every commit gets its own build number, so testers' copies can be told apart.
build=$(git rev-list --count HEAD)
commit=$(git rev-parse --short HEAD)
if [[ -n $(git status --porcelain --untracked-files=no) ]]; then
    commit="$commit-modified"
    echo "warning: uncommitted changes are included in this build" >&2
fi
name="Frame-$version-$build"

identity=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning |
    sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}

signing=()
if [[ -n $identity ]]; then
    team=$(sed -n 's/.*(\([A-Z0-9]\{10\}\))$/\1/p' <<<"$identity")
    echo "Signing with $identity"
    signing=(CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=$identity" "DEVELOPMENT_TEAM=$team"
        "OTHER_CODE_SIGN_FLAGS=--timestamp")
else
    echo "warning: no Developer ID Application certificate; the app is signed to run only," >&2
    echo "         and testers have to allow it in System Settings the first time" >&2
    signing=(CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual)
fi

rm -rf "$out/dmg" "$out/$name.dmg"
xcodebuild build \
    -project Frame.xcodeproj -scheme Frame -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$derived" \
    CURRENT_PROJECT_VERSION="$build" "${signing[@]}" \
    2>&1 | grep -E '^/.+: (error|warning): |^xcodebuild: error|\*\* BUILD' || true
app="$derived/Build/Products/Release/Frame.app"
[[ -d $app ]] || { echo "error: the build failed" >&2; exit 1; }

# Nothing that lets a debugger attach may ship.
if codesign -d --entitlements - --xml "$app" 2>/dev/null | grep -q get-task-allow; then
    echo "error: the app has the get-task-allow entitlement" >&2
    exit 1
fi
codesign --verify --deep --strict "$app"

# The image: the app beside a link to Applications, to drag it onto.
mkdir -p "$out/dmg"
ditto "$app" "$out/dmg/Frame.app"
ln -s /Applications "$out/dmg/Applications"
hdiutil create -quiet -volname "Frame $version" -srcfolder "$out/dmg" -fs APFS -format ULFO "$out/$name.dmg"
rm -rf "$out/dmg"

if [[ -n $identity ]]; then
    codesign --sign "$identity" --timestamp "$out/$name.dmg"
    if [[ ${SKIP_NOTARIZE:-} == 1 ]]; then
        echo "warning: not notarized (SKIP_NOTARIZE=1)" >&2
    elif xcrun notarytool history --keychain-profile "$notary_profile" >/dev/null 2>&1; then
        echo "Sending to Apple for notarization; this usually takes a few minutes"
        xcrun notarytool submit "$out/$name.dmg" --keychain-profile "$notary_profile" --wait
        xcrun stapler staple "$out/$name.dmg"
        spctl --assess --type open --context context:primary-signature -v "$out/$name.dmg"
    else
        echo "warning: not notarized: no notarytool profile named $notary_profile" >&2
    fi
fi

echo
echo "$out/$name.dmg"
echo "Frame $version ($build), commit $commit, $(du -h "$out/$name.dmg" | cut -f1 | tr -d ' ')"

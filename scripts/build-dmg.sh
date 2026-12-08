#!/bin/sh
set -eu

cd "$(dirname "$0")/.."

if [ -z "${DEVELOPER_ID_APP:-}" ]; then
    DETECTED_ID="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -n 1 || true)"
    if [ -n "${DETECTED_ID}" ]; then
        export DEVELOPER_ID_APP="${DETECTED_ID}"
    fi
fi

./scripts/build-app.sh

APP_NAME="Open Socket"
APP_PATH="build/${APP_NAME}.app"
INFO_PLIST="${APP_PATH}/Contents/Info.plist"

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "${INFO_PLIST}" 2>/dev/null || echo "1.0.0")"
OUTPUT_DMG="build/Open-Socket-${VERSION}.dmg"

STAGING_DIR="build/.dmg-staging"
trap 'rm -rf "${STAGING_DIR}"' EXIT

rm -rf "${STAGING_DIR}" "${OUTPUT_DMG}"
mkdir -p "${STAGING_DIR}"

ditto "${APP_PATH}" "${STAGING_DIR}/${APP_NAME}.app"
ln -s /Applications "${STAGING_DIR}/Applications"

hdiutil create -volname "Open Socket" -srcfolder "${STAGING_DIR}" -ov -format UDZO "${OUTPUT_DMG}"

if [ -n "${DEVELOPER_ID_APP:-}" ]; then
    codesign --force --timestamp --sign "${DEVELOPER_ID_APP}" "${OUTPUT_DMG}"
    codesign --verify --strict "${OUTPUT_DMG}"
fi

if [ -n "${NOTARY_PROFILE:-}" ]; then
    xcrun notarytool submit "${OUTPUT_DMG}" --keychain-profile "${NOTARY_PROFILE}" --wait
    xcrun stapler staple "${OUTPUT_DMG}"
    xcrun stapler validate "${OUTPUT_DMG}"
    echo "Built, signed, notarised, and stapled ${OUTPUT_DMG}"
elif [ -n "${DEVELOPER_ID_APP:-}" ]; then
    echo "Built and signed ${OUTPUT_DMG} (not notarised; pass NOTARY_PROFILE=<profile> to notarise and staple)"
else
    echo "Built ad-hoc signed ${OUTPUT_DMG} (no Developer ID Application certificate found)"
fi

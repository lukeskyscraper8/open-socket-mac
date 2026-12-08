#!/bin/sh
set -eu

cd "$(dirname "$0")/.."

./scripts/build-app.sh

APP_NAME="Open Socket"
BUNDLE_ID="io.github.lukeskyscraper8.open-socket"
PKG_ID="${BUNDLE_ID}.pkg"
APP_PATH="build/${APP_NAME}.app"
INFO_PLIST="${APP_PATH}/Contents/Info.plist"

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "${INFO_PLIST}" 2>/dev/null || echo "1.0.0")"
OUTPUT_PKG="build/Open-Socket-${VERSION}.pkg"

STAGING_DIR="build/.pkg-staging"
ROOT_DIR="${STAGING_DIR}/root"
COMPONENTS_PLIST="${STAGING_DIR}/components.plist"
COMPONENT_PKG="${STAGING_DIR}/OpenSocket-component.pkg"
DISTRIBUTION_XML="${STAGING_DIR}/Distribution.xml"

trap 'rm -rf "${STAGING_DIR}"' EXIT

rm -rf "${STAGING_DIR}" "${OUTPUT_PKG}"
mkdir -p "${ROOT_DIR}"

ditto "${APP_PATH}" "${ROOT_DIR}/${APP_NAME}.app"

pkgbuild --analyze --root "${ROOT_DIR}" "${COMPONENTS_PLIST}"
plutil -replace 0.BundleIsRelocatable -bool NO "${COMPONENTS_PLIST}"

pkgbuild \
    --root "${ROOT_DIR}" \
    --component-plist "${COMPONENTS_PLIST}" \
    --identifier "${PKG_ID}" \
    --version "${VERSION}" \
    --install-location "/Applications" \
    "${COMPONENT_PKG}"

cat > "${DISTRIBUTION_XML}" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>Open Socket</title>
    <domains enable_localSystem="true"/>
    <allowed-os-versions>
        <os-version min="14.0"/>
    </allowed-os-versions>
    <options customize="never" require-scripts="false"/>
    <choices-outline>
        <line choice="default">
            <line choice="${PKG_ID}"/>
        </line>
    </choices-outline>
    <choice id="default"/>
    <choice id="${PKG_ID}" visible="false">
        <pkg-ref id="${PKG_ID}"/>
    </choice>
    <pkg-ref id="${PKG_ID}" version="${VERSION}" onConclusion="none">OpenSocket-component.pkg</pkg-ref>
</installer-gui-script>
EOF

if [ -n "${DEVELOPER_ID_INSTALLER:-}" ]; then
    productbuild \
        --distribution "${DISTRIBUTION_XML}" \
        --package-path "${STAGING_DIR}" \
        --sign "${DEVELOPER_ID_INSTALLER}" \
        "${OUTPUT_PKG}"
    echo "Built and signed ${OUTPUT_PKG}"
else
    productbuild \
        --distribution "${DISTRIBUTION_XML}" \
        --package-path "${STAGING_DIR}" \
        "${OUTPUT_PKG}"
    echo "Built unsigned ${OUTPUT_PKG}"
    echo "Note: unsigned packages require right-click -> Open (or Privacy & Security approval) on other Macs until signed with a Developer ID Installer certificate and notarised."
fi

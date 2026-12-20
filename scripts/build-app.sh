#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PACKAGE_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_ROOT="$(cd "${PACKAGE_DIR}/.." && pwd)"

APP_NAME="Noir Control"
BUNDLE_ID="com.noirgear.NoirControl"
DIST_DIR="${PACKAGE_DIR}/dist"
APP_DIR="${DIST_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
ICO_SOURCE="${REPO_ROOT}/Noir M1 Nex/res/logo.ico"

echo "Building NoirControlApp (release)..."
swift build -c release --disable-sandbox --package-path "${PACKAGE_DIR}"
BIN_PATH="$(swift build -c release --disable-sandbox --package-path "${PACKAGE_DIR}" --show-bin-path)/NoirControlApp"

if [[ ! -x "${BIN_PATH}" ]]; then
    echo "Error: compiled binary not found at ${BIN_PATH}" >&2
    exit 1
fi

rm -rf "${APP_DIR}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/NoirControlApp"
chmod +x "${MACOS_DIR}/NoirControlApp"

GLB_RESOURCE="${PACKAGE_DIR}/Sources/NoirControlApp/Resources/noir-m1-nex.glb"
if [[ -f "${GLB_RESOURCE}" ]]; then
    cp "${GLB_RESOURCE}" "${RESOURCES_DIR}/noir-m1-nex.glb"
fi

LOGO_RESOURCE="${PACKAGE_DIR}/Sources/NoirControlApp/Resources/noir-logo.png"
if [[ -f "${LOGO_RESOURCE}" ]]; then
    cp "${LOGO_RESOURCE}" "${RESOURCES_DIR}/noir-logo.png"
fi

BIN_DIR="$(dirname "${BIN_PATH}")"
for BUNDLE_PATH in "${BIN_DIR}"/*.bundle; do
    if [[ -e "${BUNDLE_PATH}" ]]; then
        cp -R "${BUNDLE_PATH}" "${RESOURCES_DIR}/"
    fi
done

if [[ -f "${ICO_SOURCE}" ]]; then
    sips -s format icns "${ICO_SOURCE}" --out "${RESOURCES_DIR}/AppIcon.icns" >/dev/null
fi

cat > "${CONTENTS_DIR}/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>NoirControlApp</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

codesign --force --deep --sign - "${APP_DIR}"
codesign --verify --deep --strict "${APP_DIR}"

echo "Built and signed: ${APP_DIR}"

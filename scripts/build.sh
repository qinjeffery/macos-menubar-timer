#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION_FILE="VERSION"
if [ ! -f "${VERSION_FILE}" ]; then
    echo "error: ${VERSION_FILE} is missing."
    exit 1
fi

source "${VERSION_FILE}"

if [ -z "${APP_VERSION:-}" ] || [ -z "${BUILD_NUMBER:-}" ]; then
    echo "error: ${VERSION_FILE} must define APP_VERSION and BUILD_NUMBER."
    exit 1
fi

echo "Building Timelist in Release mode..."
swift build --disable-sandbox -c release --arch arm64 --arch x86_64

APP_NAME="Timelist"
BUILD_DIR="$(swift build --disable-sandbox -c release --arch arm64 --arch x86_64 --show-bin-path)"
if [ ! -f "${BUILD_DIR}/${APP_NAME}" ]; then
    echo "error: release executable not found in ${BUILD_DIR}."
    exit 1
fi
APP_BUNDLE="${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
PKGINFO_PATH="${CONTENTS_DIR}/PkgInfo"
CODE_SIGN_IDENTITY="${CODE_SIGN_IDENTITY:--}"

echo "Creating .app bundle structure..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}"
mkdir -p "${RESOURCES_DIR}"

# Copy binary
cp "${BUILD_DIR}/${APP_NAME}" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"

# Copy resources (AppIcon.icns, AppIcon.png, app-logo.png)
if [ -d "Resources" ]; then
    echo "Copying resources into .app bundle..."
    cp Resources/AppIcon.icns Resources/AppIcon.png Resources/app-logo.png "${RESOURCES_DIR}/"
fi

# Copy SPM resource bundle (required for Bundle.module to work)
if [ -d "${BUILD_DIR}/Timelist_Timelist.bundle" ]; then
    echo "Copying SPM resource bundle..."
    cp -R "${BUILD_DIR}/Timelist_Timelist.bundle" "${RESOURCES_DIR}/"
fi

# Create Info.plist
cat << EOF > "${CONTENTS_DIR}/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Timelist</string>
    <key>CFBundleIdentifier</key>
    <string>com.minimalist.Timelist</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Timelist</string>
    <key>CFBundleDisplayName</key>
    <string>Timelist</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIconName</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.productivity</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

printf "APPL????" > "${PKGINFO_PATH}"

echo "Signing ${APP_BUNDLE}..."
if [ "${CODE_SIGN_IDENTITY}" = "-" ]; then
    echo "warning: using ad-hoc signing; set CODE_SIGN_IDENTITY to a Developer ID Application identity before shipping."
    codesign --force --deep -s - "${APP_BUNDLE}"
else
    codesign --force --deep --options runtime --timestamp -s "${CODE_SIGN_IDENTITY}" "${APP_BUNDLE}"
    codesign --verify --deep --strict --verbose=2 "${APP_BUNDLE}"
fi

echo "Successfully built ${APP_BUNDLE}!"

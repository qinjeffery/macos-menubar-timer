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

APP_NAME="Timelist"
APP_BUNDLE="${APP_BUNDLE_PATH:-${APP_NAME}-AppStore.app}"
TMP_ROOT="${TMPDIR:-/tmp}/timelist-app-store-build"
SRC_DIR="${TMP_ROOT}/src"
BUILD_DIR="${TMP_ROOT}/build"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
PKGINFO_PATH="${CONTENTS_DIR}/PkgInfo"
ENTITLEMENTS_PATH="Resources/TimelistAppStore.entitlements"
APP_STORE_BUNDLE_ID="${APP_STORE_BUNDLE_ID:-com.timelistapp.timelist}"
APP_STORE_VERSION="${APP_STORE_VERSION:-${APP_VERSION}}"
APP_STORE_BUILD_NUMBER="${APP_STORE_BUILD_NUMBER:-${BUILD_NUMBER}}"
DEFAULT_IDENTITY="Apple Distribution: Jeffery Qin (RCAJ65Y685)"
if [ -z "${CODE_SIGN_IDENTITY:-}" ]; then
    if security find-identity -p codesigning -v | grep -q "${DEFAULT_IDENTITY}"; then
        CODE_SIGN_IDENTITY="${DEFAULT_IDENTITY}"
    else
        CODE_SIGN_IDENTITY="-"
    fi
fi
DEFAULT_PROFILE="Resources/Timelist_Mac_App_Store.provisionprofile"
if [ -z "${PROVISIONING_PROFILE:-}" ] && [ -f "${DEFAULT_PROFILE}" ]; then
    PROVISIONING_PROFILE="${DEFAULT_PROFILE}"
else
    PROVISIONING_PROFILE="${PROVISIONING_PROFILE:-}"
fi

echo "Preparing isolated App Store source copy..."
rm -rf "${TMP_ROOT}"
mkdir -p "${SRC_DIR}"
cp -R Package.swift Sources Tests Resources VERSION "${SRC_DIR}/"

echo "Building ${APP_NAME} with APP_STORE enabled..."
(
    cd "${SRC_DIR}"
    TIMELIST_APP_STORE=1 swift build --disable-sandbox --build-path "${BUILD_DIR}" -c release --arch arm64 --arch x86_64
)

PRODUCTS_DIR="$(cd "${SRC_DIR}" && TIMELIST_APP_STORE=1 swift build --disable-sandbox --build-path "${BUILD_DIR}" -c release --arch arm64 --arch x86_64 --show-bin-path)"
if [ ! -f "${PRODUCTS_DIR}/${APP_NAME}" ]; then
    echo "error: release executable not found in ${PRODUCTS_DIR}."
    exit 1
fi

echo "Creating App Store app bundle..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${PRODUCTS_DIR}/${APP_NAME}" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"

if [ -d "Resources" ]; then
    cp -R Resources/* "${RESOURCES_DIR}/"
fi

if [ -d "${PRODUCTS_DIR}/Timelist_Timelist.bundle" ]; then
    cp -R "${PRODUCTS_DIR}/Timelist_Timelist.bundle" "${RESOURCES_DIR}/"
fi

if [ -d "${RESOURCES_DIR}/Timelist_Timelist.bundle" ]; then
    # App Store validation requires that resource bundles (containing no Mach-O executable) must NOT declare CFBundleExecutable.
    /usr/libexec/PlistBuddy -c "Delete :CFBundleExecutable" "${RESOURCES_DIR}/Timelist_Timelist.bundle/Contents/Info.plist" 2>/dev/null || true
fi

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
    <string>${APP_STORE_BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Timelist</string>
    <key>CFBundleDisplayName</key>
    <string>Timelist</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_STORE_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${APP_STORE_BUILD_NUMBER}</string>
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

if [ -n "${PROVISIONING_PROFILE}" ]; then
    if [ ! -f "${PROVISIONING_PROFILE}" ]; then
        echo "error: provisioning profile not found: ${PROVISIONING_PROFILE}"
        exit 1
    fi
    cp "${PROVISIONING_PROFILE}" "${CONTENTS_DIR}/embedded.provisionprofile"
fi

echo "Signing ${APP_BUNDLE}..."
if [ -d "${RESOURCES_DIR}/Timelist_Timelist.bundle" ]; then
    if [ "${CODE_SIGN_IDENTITY}" != "-" ]; then
        codesign --force --timestamp --options runtime -s "${CODE_SIGN_IDENTITY}" "${RESOURCES_DIR}/Timelist_Timelist.bundle"
    else
        codesign --force -s - "${RESOURCES_DIR}/Timelist_Timelist.bundle"
    fi
fi

if [ "${CODE_SIGN_IDENTITY}" = "-" ]; then
    echo "warning: using ad-hoc signing. Use an Apple Distribution identity and provisioning profile for App Store upload."
    codesign --force --deep --entitlements "${ENTITLEMENTS_PATH}" -s - "${APP_BUNDLE}"
else
    codesign --force --deep --options runtime --timestamp --entitlements "${ENTITLEMENTS_PATH}" -s "${CODE_SIGN_IDENTITY}" "${APP_BUNDLE}"
    codesign --verify --deep --strict --verbose=2 "${APP_BUNDLE}"
fi

echo "Created ${APP_BUNDLE}."
echo "Verify sandbox entitlement with:"
echo "codesign -dvvv --entitlements - ${APP_BUNDLE}"

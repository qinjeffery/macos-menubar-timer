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
APP_BUNDLE="${APP_NAME}-AppStore.app"
DIST_DIR="dist"
PKG_NAME="${APP_NAME}-AppStore-${APP_VERSION}-b${BUILD_NUMBER}.pkg"
PKG_PATH="${DIST_DIR}/${PKG_NAME}"

CODE_SIGN_IDENTITY="${CODE_SIGN_IDENTITY:-Apple Distribution: Jeffery Qin (RCAJ65Y685)}"
INSTALLER_SIGN_IDENTITY="${INSTALLER_SIGN_IDENTITY:-3rd Party Mac Developer Installer: Jeffery Qin (RCAJ65Y685)}"
PROVISIONING_PROFILE="${PROVISIONING_PROFILE:-Resources/Timelist_Mac_App_Store.provisionprofile}"
APPLE_ID="${APPLE_ID:-jefferyyqin@gmail.com}"
APPLE_APP_SPECIFIC_PASSWORD="${APPLE_APP_SPECIFIC_PASSWORD:-ahck-zjqf-syzw-xscb}"
UPLOAD="${UPLOAD:-1}"

echo "========================================================"
echo " Publishing ${APP_NAME} to Mac App Store"
echo " Version: ${APP_VERSION} (Build ${BUILD_NUMBER})"
echo "========================================================"

export APP_STORE_VERSION="${APP_VERSION}"
export APP_STORE_BUILD_NUMBER="${BUILD_NUMBER}"
export APP_BUNDLE_PATH="${APP_BUNDLE}"
export CODE_SIGN_IDENTITY="${CODE_SIGN_IDENTITY}"
export PROVISIONING_PROFILE="${PROVISIONING_PROFILE}"

# 1. Build & sign App Store bundle
echo ""
echo "==> Step 1: Building App Store bundle..."
./scripts/build_app_store.sh

# 2. Package into signed installer PKG
echo ""
echo "==> Step 2: Packaging into signed .pkg installer..."
mkdir -p "${DIST_DIR}"
rm -f "${PKG_PATH}"

productbuild \
    --component "${APP_BUNDLE}" /Applications \
    --sign "${INSTALLER_SIGN_IDENTITY}" \
    "${PKG_PATH}"

echo "Created signed installer package: ${PKG_PATH}"

# 3. Validate package with Apple
echo ""
echo "==> Step 3: Validating package with App Store Connect..."
xcrun altool \
    --validate-app \
    -f "${PKG_PATH}" \
    -t macos \
    -u "${APPLE_ID}" \
    -p "${APPLE_APP_SPECIFIC_PASSWORD}"

echo "Validation passed successfully!"

# 4. Upload package to App Store Connect
if [ "${UPLOAD}" = "1" ]; then
    echo ""
    echo "==> Step 4: Uploading to App Store Connect..."
    xcrun altool \
        --upload-app \
        -f "${PKG_PATH}" \
        -t macos \
        -u "${APPLE_ID}" \
        -p "${APPLE_APP_SPECIFIC_PASSWORD}"

    echo ""
    echo "========================================================"
    echo " Successfully uploaded ${PKG_NAME} to App Store Connect!"
    echo " App Version: ${APP_VERSION} (Build: ${BUILD_NUMBER})"
    echo "========================================================"
    echo "Next steps in App Store Connect:"
    echo "1. Go to https://appstoreconnect.apple.com/apps/6813670412"
    echo "2. Under macOS App -> 1.0.2 (Prepare for Submission):"
    echo "3. Scroll to the 'Build' section and select Build ${BUILD_NUMBER} once processing finishes (5-15 mins)."
    echo "4. Submit for App Review!"
else
    echo "Skipping upload (UPLOAD=${UPLOAD})."
fi

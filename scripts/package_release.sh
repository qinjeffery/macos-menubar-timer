#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="Timelist"
DMG_NAME="${APP_NAME}.dmg"
DMG_DIR="docs"
DMG_PATH="${DMG_DIR}/${DMG_NAME}"
STAGING_DIR=".build/dmg-staging"
CODE_SIGN_IDENTITY="${CODE_SIGN_IDENTITY:--}"
NOTARIZE="${NOTARIZE:-0}"
NOTARYTOOL_PROFILE="${NOTARYTOOL_PROFILE:-}"
APPLE_ID="${APPLE_ID:-}"
APPLE_TEAM_ID="${APPLE_TEAM_ID:-}"
APPLE_APP_SPECIFIC_PASSWORD="${APPLE_APP_SPECIFIC_PASSWORD:-}"

echo "Building release app bundle..."
./scripts/build.sh

echo "Preparing DMG contents..."
mkdir -p "${DMG_DIR}"
rm -rf "${STAGING_DIR}"
mkdir -p "${STAGING_DIR}"

# Copy the app into the staging directory
cp -R "${APP_NAME}.app" "${STAGING_DIR}/"

# Create a symlink to /Applications so users can drag-and-drop
ln -s /Applications "${STAGING_DIR}/Applications"

# Remove old DMG if it exists
rm -f "${DMG_PATH}"

echo "Creating DMG..."
hdiutil create \
  -volname "${APP_NAME}" \
  -srcfolder "${STAGING_DIR}" \
  -ov \
  -format UDZO \
  "${DMG_PATH}"

if [ "${CODE_SIGN_IDENTITY}" != "-" ]; then
    echo "Signing ${DMG_PATH}..."
    codesign --force --timestamp -s "${CODE_SIGN_IDENTITY}" "${DMG_PATH}"
else
    echo "warning: ${DMG_PATH} is not Developer ID signed; set CODE_SIGN_IDENTITY before shipping."
fi

if [ "${NOTARIZE}" = "1" ]; then
    if [ "${CODE_SIGN_IDENTITY}" = "-" ]; then
        echo "error: notarization requires CODE_SIGN_IDENTITY to be a Developer ID Application identity."
        exit 1
    fi

    echo "Submitting ${DMG_PATH} for notarization..."
    if [ -n "${NOTARYTOOL_PROFILE}" ]; then
        xcrun notarytool submit "${DMG_PATH}" --keychain-profile "${NOTARYTOOL_PROFILE}" --wait
    elif [ -n "${APPLE_ID}" ] && [ -n "${APPLE_TEAM_ID}" ] && [ -n "${APPLE_APP_SPECIFIC_PASSWORD}" ]; then
        xcrun notarytool submit "${DMG_PATH}" \
          --apple-id "${APPLE_ID}" \
          --team-id "${APPLE_TEAM_ID}" \
          --password "${APPLE_APP_SPECIFIC_PASSWORD}" \
          --wait
    else
        echo "error: set NOTARYTOOL_PROFILE or APPLE_ID, APPLE_TEAM_ID, and APPLE_APP_SPECIFIC_PASSWORD to notarize."
        exit 1
    fi

    echo "Stapling notarization ticket..."
    xcrun stapler staple "${DMG_PATH}"
    xcrun stapler validate "${DMG_PATH}"
    spctl --assess --type open --context context:primary-signature --verbose "${DMG_PATH}"
else
    echo "warning: skipping notarization; set NOTARIZE=1 before shipping to avoid Gatekeeper download warnings."
fi

# Clean up staging directory
rm -rf "${STAGING_DIR}"

echo "Created ${DMG_PATH} successfully!"
echo "Size: $(du -sh "${DMG_PATH}" | cut -f1)"

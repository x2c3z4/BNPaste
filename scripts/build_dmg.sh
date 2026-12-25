#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="BNPaste"
BUNDLE_ID="com.fengli.bnpaste"
VERSION="1.0.9"
BUILD_NUMBER="10"

BUILD_SCRATCH_DIR="${BUILD_SCRATCH_DIR:-/tmp/bnpaste-release-build}"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
DMG_PATH="${DIST_DIR}/${APP_NAME}.dmg"

WORK_DIR="$(mktemp -d /tmp/bnpaste-dmg.XXXXXX)"
cleanup() {
  rm -rf "${WORK_DIR}"
}
trap cleanup EXIT

STAGE_APP_BUNDLE="${WORK_DIR}/${APP_NAME}.app"
DMG_STAGING="${WORK_DIR}/dmg-staging"
STAGE_DMG="${WORK_DIR}/${APP_NAME}.dmg"
ICON_WORK="${WORK_DIR}/icon-work"
ICONSET_DIR="${ICON_WORK}/AppIcon.iconset"
CERT_CHECK_PEM="${WORK_DIR}/candidate-cert.pem"

verify_cert_by_sha1() {
  local cert_sha1="$1"
  security find-certificate -a -Z -p 2>/dev/null \
    | awk -v target="${cert_sha1}" '
        $0 == ("SHA-1 hash: " target) { matched = 1; next }
        matched && /-----BEGIN CERTIFICATE-----/ { printing = 1 }
        printing { print }
        printing && /-----END CERTIFICATE-----/ { exit }
      ' > "${CERT_CHECK_PEM}"

  if [[ ! -s "${CERT_CHECK_PEM}" ]]; then
    return 1
  fi

  local verify_output
  verify_output="$(security verify-cert -c "${CERT_CHECK_PEM}" -p codeSign -R ocsp 2>&1 || true)"
  if printf '%s\n' "${verify_output}" | grep -Eiq 'CSSMERR_TP_CERT_REVOKED|REVOKED|expired|NOT_YET_VALID'; then
    return 1
  fi
  printf '%s\n' "${verify_output}" | grep -q 'certificate verification successful'
}

bundle_has_revoked_signature() {
  local target_bundle="$1"
  local spctl_output
  spctl_output="$(spctl -a -t exec -vv "${target_bundle}" 2>&1 || true)"
  if printf '%s\n' "${spctl_output}" | grep -Eiq 'CSSMERR_TP_CERT_REVOKED|REVOKED'; then
    echo "    spctl reported revoked certificate:" >&2
    printf '%s\n' "${spctl_output}" >&2
    return 0
  fi

  if command -v syspolicy_check >/dev/null 2>&1; then
    local syspolicy_output
    syspolicy_output="$(syspolicy_check distribution "${target_bundle}" 2>&1 || true)"
    if printf '%s\n' "${syspolicy_output}" | grep -Eiq 'revoked'; then
      echo "    syspolicy_check reported revoked certificate:" >&2
      printf '%s\n' "${syspolicy_output}" >&2
      return 0
    fi
  fi

  return 1
}

sign_and_validate_bundle() {
  local identity="$1"
  local target_bundle="$2"
  echo "==> Signing ${target_bundle} (identity: ${identity})..."
  xattr -cr "${target_bundle}" || return 1
  codesign --force --deep --sign "${identity}" --identifier "${BUNDLE_ID}" "${target_bundle}" || return 1
  codesign --verify --deep --strict --verbose=2 "${target_bundle}" || return 1

  if [[ "${identity}" != "-" ]]; then
    if bundle_has_revoked_signature "${target_bundle}"; then
      return 1
    fi
  fi
  return 0
}

echo "==> Building ${APP_NAME} (Release)..."
cd "${ROOT_DIR}"
swift build -c release --scratch-path "${BUILD_SCRATCH_DIR}"

BINARY_PATH="$(swift build -c release --scratch-path "${BUILD_SCRATCH_DIR}" --show-bin-path)/${APP_NAME}"
if [[ ! -x "${BINARY_PATH}" ]]; then
  echo "Error: compiled binary not found at ${BINARY_PATH}" >&2
  exit 1
fi

echo "==> Generating macOS AppIcon.icns..."
mkdir -p "${ICONSET_DIR}" "${STAGE_APP_BUNDLE}/Contents/MacOS" "${STAGE_APP_BUNDLE}/Contents/Resources"

MASTER_PNG="${ICON_WORK}/AppIcon-1024.png"
swift "${ROOT_DIR}/scripts/generate_icon.swift" "${MASTER_PNG}"

sips -z 16 16     "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_16x16.png" >/dev/null
sips -z 32 32     "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_16x16@2x.png" >/dev/null
sips -z 32 32     "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_32x32.png" >/dev/null
sips -z 64 64     "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_32x32@2x.png" >/dev/null
sips -z 128 128   "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_128x128.png" >/dev/null
sips -z 256 256   "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_128x128@2x.png" >/dev/null
sips -z 256 256   "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_256x256.png" >/dev/null
sips -z 512 512   "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_256x256@2x.png" >/dev/null
sips -z 512 512   "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_512x512.png" >/dev/null
cp "${MASTER_PNG}" "${ICONSET_DIR}/icon_512x512@2x.png"

iconutil -c icns "${ICONSET_DIR}" -o "${STAGE_APP_BUNDLE}/Contents/Resources/AppIcon.icns"

echo "==> Assembling ${STAGE_APP_BUNDLE}..."
cp "${BINARY_PATH}" "${STAGE_APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
chmod +x "${STAGE_APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

cat > "${STAGE_APP_BUNDLE}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>BNPaste 需要屏幕录制权限以截取屏幕、吸取颜色并创建桌面贴图。</string>
</dict>
</plist>
PLIST

SELECTED_IDENTITY=""
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  if ! sign_and_validate_bundle "${SIGN_IDENTITY}" "${STAGE_APP_BUNDLE}"; then
    echo "Error: Signing identity ${SIGN_IDENTITY} is revoked or failed validation." >&2
    exit 1
  fi
  SELECTED_IDENTITY="${SIGN_IDENTITY}"
else
  CANDIDATES=()
  while IFS= read -r candidate_sha1; do
    if [[ -n "${candidate_sha1}" ]]; then
      CANDIDATES+=("${candidate_sha1}")
    fi
  done < <(
    security find-identity -v -p codesigning 2>/dev/null \
      | grep -v -E 'REVOKED|ERR_' \
      | awk '
          /Developer ID Application:/ { dev_id[++dev_id_count] = $2; next }
          /Apple Development:/ { apple_dev[++apple_dev_count] = $2; next }
          END {
            for (idx = 1; idx <= dev_id_count; idx++) print dev_id[idx];
            for (idx = 1; idx <= apple_dev_count; idx++) print apple_dev[idx];
          }
        ' || true
  )

  if [[ ${#CANDIDATES[@]} -gt 0 ]]; then
    for candidate in "${CANDIDATES[@]}"; do
      if ! verify_cert_by_sha1 "${candidate}"; then
        echo "==> Skipping unusable or revoked signing identity: ${candidate}"
        continue
      fi
      if sign_and_validate_bundle "${candidate}" "${STAGE_APP_BUNDLE}"; then
        SELECTED_IDENTITY="${candidate}"
        break
      else
        echo "==> Skipping signing identity rejected by Gatekeeper policy: ${candidate}"
      fi
    done
  fi

  if [[ -z "${SELECTED_IDENTITY}" ]]; then
    echo "==> No valid non-revoked signing identity found; falling back to ad-hoc signing (-)."
    SELECTED_IDENTITY="-"
    sign_and_validate_bundle "-" "${STAGE_APP_BUNDLE}"
  fi
fi

echo "==> Packaging ${STAGE_DMG}..."
mkdir -p "${DMG_STAGING}"
ditto --norsrc "${STAGE_APP_BUNDLE}" "${DMG_STAGING}/${APP_NAME}.app"
xattr -cr "${DMG_STAGING}/${APP_NAME}.app"
codesign --verify --deep --strict "${DMG_STAGING}/${APP_NAME}.app"
ln -s /Applications "${DMG_STAGING}/Applications"

hdiutil_ok=0
for attempt in 1 2 3; do
  if hdiutil create \
    -volname "${APP_NAME}" \
    -srcfolder "${DMG_STAGING}" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "${STAGE_DMG}"; then
    hdiutil_ok=1
    break
  fi
  echo "==> hdiutil create busy (attempt ${attempt}/3), retrying..." >&2
  sleep 2
done
if [[ "${hdiutil_ok}" -ne 1 ]]; then
  echo "Error: hdiutil create failed after 3 attempts." >&2
  exit 1
fi

echo "==> Verifying ${STAGE_DMG}..."
hdiutil verify "${STAGE_DMG}"

echo "==> Publishing artifacts to ${DIST_DIR}..."
mkdir -p "${DIST_DIR}"
rm -rf "${APP_BUNDLE}" "${DMG_PATH}"
ditto --norsrc "${STAGE_APP_BUNDLE}" "${APP_BUNDLE}"
cp "${STAGE_DMG}" "${DMG_PATH}"
xattr -cr "${APP_BUNDLE}" "${DMG_PATH}" 2>/dev/null || true

echo "==> Verifying ${DMG_PATH}..."
hdiutil verify "${DMG_PATH}"

echo "==> Done! Signed with ${SELECTED_IDENTITY}. DMG ready at: ${DMG_PATH}"

#!/usr/bin/env bash
# 对已签名的 Developer ID DMG 做公证并装订。需要本机 notarytool 凭据。
# 用法：
#   NOTARY_KEYCHAIN_PROFILE=treelet-notary ./scripts/notarize-mac-dmg.sh path/to/app.dmg
set -euo pipefail

DMG="${1:-}"
if [[ -z "${DMG}" || ! -f "${DMG}" ]]; then
  echo "usage: $0 path/to.dmg" >&2
  exit 1
fi

NOTARY_ARGS=()
if [[ -n "${NOTARY_KEYCHAIN_PROFILE:-}" ]]; then
  NOTARY_ARGS+=(--keychain-profile "${NOTARY_KEYCHAIN_PROFILE}")
elif [[ -n "${APP_STORE_CONNECT_KEY_PATH:-}" && -n "${APP_STORE_CONNECT_KEY_ID:-}" && -n "${APP_STORE_CONNECT_ISSUER_ID:-}" ]]; then
  NOTARY_ARGS+=(--key "${APP_STORE_CONNECT_KEY_PATH}" --key-id "${APP_STORE_CONNECT_KEY_ID}" --issuer "${APP_STORE_CONNECT_ISSUER_ID}")
else
  echo "skip notarize: set NOTARY_KEYCHAIN_PROFILE or App Store Connect API key env vars" >&2
  exit 0
fi

echo "==> notarytool submit ${DMG}"
xcrun notarytool submit "${DMG}" "${NOTARY_ARGS[@]}" --wait
echo "==> stapler staple ${DMG}"
xcrun stapler staple "${DMG}"
xcrun stapler validate "${DMG}"
echo "==> notarized: ${DMG}"

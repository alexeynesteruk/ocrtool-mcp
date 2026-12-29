#!/bin/bash
#
# Build, optionally sign/notarize, and package a release for ocrtool-mcp.
#
# Usage:
#   ./scripts/build-release.sh [version]
#
# Environment variables:
#   APP_NAME               Default: ocrtool-mcp
#   OUTPUT_DIR             Default: release
#   RELEASE_REPOSITORY      GitHub repository URL or owner/name. Default: current workflow or origin repository.
#   SIGN_IDENTITY          Developer ID identity. If empty, signing is skipped.
#   NOTARIZE               auto | always | never   Default: auto
#   KEYCHAIN_PROFILE       Optional notarytool keychain profile.
#   APPLE_ID               Optional fallback for notarization
#   APPLE_TEAM_ID          Required with APPLE_ID fallback
#   APPLE_APP_PASSWORD     Optional fallback for notarization
#   UPDATE_FORMULA         true | false           Default: true
#   RUN_TESTS              true | false           Default: true
#

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd -P)"
cd "$ROOT_DIR"

source "$ROOT_DIR/scripts/version.sh"

VERSION_INPUT="${1:-${VERSION:-$(read_repo_version)}}"
VERSION="${VERSION_INPUT#v}"

APP_NAME="${APP_NAME:-ocrtool-mcp}"
OUTPUT_DIR_INPUT="${OUTPUT_DIR:-release}"
if [[ "$OUTPUT_DIR_INPUT" == /* ]]; then
  OUTPUT_DIR_CANDIDATE="$OUTPUT_DIR_INPUT"
else
  OUTPUT_DIR_CANDIDATE="${ROOT_DIR}/${OUTPUT_DIR_INPUT}"
fi
OUTPUT_DIR="$(python3 - "$OUTPUT_DIR_CANDIDATE" <<'PY'
import os
import sys

print(os.path.realpath(sys.argv[1]))
PY
)"
case "$OUTPUT_DIR" in
  "$ROOT_DIR"/*) ;;
  *)
    echo "OUTPUT_DIR must resolve inside the repository: ${OUTPUT_DIR}" >&2
    exit 1
    ;;
esac
if [[ "$OUTPUT_DIR" == "$ROOT_DIR" || "$OUTPUT_DIR" == "/" ]]; then
  echo "Refusing unsafe OUTPUT_DIR: ${OUTPUT_DIR}" >&2
  exit 1
fi

RELEASE_REPOSITORY="$(read_release_repository)"
SIGN_IDENTITY="${SIGN_IDENTITY-}"
NOTARIZE_MODE="${NOTARIZE:-auto}"
KEYCHAIN_PROFILE="${KEYCHAIN_PROFILE-}"
APPLE_ID="${APPLE_ID-}"
APPLE_TEAM_ID="${APPLE_TEAM_ID-}"
APPLE_APP_PASSWORD="${APPLE_APP_PASSWORD-}"
UPDATE_FORMULA="${UPDATE_FORMULA:-true}"
RUN_TESTS="${RUN_TESTS:-true}"

UNIVERSAL_NAME="${APP_NAME}-v${VERSION}-universal"
ARCHIVE_NAME="${UNIVERSAL_NAME}-macos.tar.gz"
ZIP_NAME="${UNIVERSAL_NAME}.zip"
BINARY_PATH=".build/apple/Products/Release/${APP_NAME}"
ARCHIVE_PATH="${OUTPUT_DIR}/${ARCHIVE_NAME}"
UNIVERSAL_PATH="${OUTPUT_DIR}/${UNIVERSAL_NAME}"
CHECKSUMS_PATH="${OUTPUT_DIR}/checksums.txt"
METADATA_PATH="${OUTPUT_DIR}/release-metadata.json"
FORMULA_PATH="Formula/${APP_NAME}.rb"

echo "Building ${APP_NAME} v${VERSION}"

rm -rf -- "$ROOT_DIR/.build/apple" "$OUTPUT_DIR"
mkdir -p "$OUTPUT_DIR"

if [[ "$RUN_TESTS" == "true" ]]; then
  swift test
fi

swift build -c release --arch arm64 --arch x86_64

file "$BINARY_PATH"
lipo -info "$BINARY_PATH"

SIGNING_PERFORMED="false"
if [[ -n "$SIGN_IDENTITY" ]] && grep -Fq "$SIGN_IDENTITY" < <(security find-identity -v -p codesigning 2>/dev/null); then
  echo "Signing binary with identity: $SIGN_IDENTITY"
  codesign --sign "$SIGN_IDENTITY" \
    --options runtime \
    --timestamp \
    --force \
    "$BINARY_PATH"
  codesign --verify --verbose "$BINARY_PATH"
  SIGNING_PERFORMED="true"
else
  echo "Signing skipped: identity not available in current keychain."
fi

cp "$BINARY_PATH" "$UNIVERSAL_PATH"
python3 test/python/test_mcp_stdio.py "$UNIVERSAL_PATH"

tar -czf "$ARCHIVE_PATH" -C "$OUTPUT_DIR" "$UNIVERSAL_NAME"

ARCHIVE_SHA="$(shasum -a 256 "$ARCHIVE_PATH" | awk '{print $1}')"
BINARY_SHA="$(shasum -a 256 "$UNIVERSAL_PATH" | awk '{print $1}')"

{
  echo "${BINARY_SHA}  ${UNIVERSAL_NAME}"
  echo "${ARCHIVE_SHA}  ${ARCHIVE_NAME}"
} > "$CHECKSUMS_PATH"

NOTARIZATION_PERFORMED="false"
if [[ "$NOTARIZE_MODE" != "never" ]]; then
  SHOULD_NOTARIZE="false"

  PROFILE_AVAILABLE="false"
  ENV_CREDENTIALS_AVAILABLE="false"
  if [[ -n "$KEYCHAIN_PROFILE" ]] && grep -Fq "$KEYCHAIN_PROFILE" < <(xcrun notarytool list-profiles 2>/dev/null); then
    PROFILE_AVAILABLE="true"
  fi
  if [[ -n "$APPLE_ID" && -n "$APPLE_TEAM_ID" && -n "$APPLE_APP_PASSWORD" ]]; then
    ENV_CREDENTIALS_AVAILABLE="true"
  fi

  if [[ "$NOTARIZE_MODE" == "always" ]]; then
    if [[ "$SIGNING_PERFORMED" != "true" ]]; then
      echo "NOTARIZE=always requires a signed binary." >&2
      exit 1
    fi
    if [[ "$PROFILE_AVAILABLE" != "true" && "$ENV_CREDENTIALS_AVAILABLE" != "true" ]]; then
      echo "NOTARIZE=always requires a keychain profile or complete Apple credentials." >&2
      exit 1
    fi
    SHOULD_NOTARIZE="true"
  elif [[ "$SIGNING_PERFORMED" == "true" && ( "$PROFILE_AVAILABLE" == "true" || "$ENV_CREDENTIALS_AVAILABLE" == "true" ) ]]; then
    SHOULD_NOTARIZE="true"
  fi

  if [[ "$SHOULD_NOTARIZE" == "true" ]]; then
    (
      cd "$OUTPUT_DIR"
      zip -q -r "$ZIP_NAME" "$UNIVERSAL_NAME"
    )

    if [[ "$PROFILE_AVAILABLE" == "true" ]]; then
      xcrun notarytool submit "${OUTPUT_DIR}/${ZIP_NAME}" \
        --keychain-profile "$KEYCHAIN_PROFILE" \
        --wait
    else
      xcrun notarytool submit "${OUTPUT_DIR}/${ZIP_NAME}" \
        --apple-id "${APPLE_ID}" \
        --team-id "${APPLE_TEAM_ID}" \
        --password "${APPLE_APP_PASSWORD}" \
        --wait
    fi

    spctl --assess --verbose "$UNIVERSAL_PATH" || true
    rm -f "${OUTPUT_DIR}/${ZIP_NAME}"
    NOTARIZATION_PERFORMED="true"
  else
    echo "Notarization skipped."
  fi
fi

cat > "$METADATA_PATH" <<EOF
{
  "name": "${APP_NAME}",
  "version": "${VERSION}",
  "binary": "${UNIVERSAL_NAME}",
  "archive": "${ARCHIVE_NAME}",
  "archiveSha256": "${ARCHIVE_SHA}",
  "binarySha256": "${BINARY_SHA}",
  "signed": ${SIGNING_PERFORMED},
  "notarized": ${NOTARIZATION_PERFORMED}
}
EOF

if [[ "$UPDATE_FORMULA" == "true" && "$VERSION" != "dev" ]]; then
  cat > "$FORMULA_PATH" <<EOF
require "json"

class OcrtoolMcp < Formula
  desc "macOS native OCR MCP server powered by the Vision framework"
  homepage "${RELEASE_REPOSITORY}"
  url "${RELEASE_REPOSITORY}/releases/download/v${VERSION}/${ARCHIVE_NAME}"
  sha256 "${ARCHIVE_SHA}"
  license "MIT"

  depends_on :macos => :monterey

  def install
    bin.install "${UNIVERSAL_NAME}" => "ocrtool-mcp"
  end

  test do
    input = <<~JSON
      {"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"homebrew-test","version":"1.0"}}}
      {"jsonrpc":"2.0","method":"notifications/initialized"}
      {"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}
    JSON
    responses = pipe_output("#{bin}/ocrtool-mcp", input, 0).lines.map { |line| JSON.parse(line) }
    tool_names = responses.last.fetch("result").fetch("tools").map { |tool| tool.fetch("name") }

    assert_equal 2, responses.length
    assert_includes tool_names, "ocr_extract_text"
  end
end
EOF
  echo "Updated ${FORMULA_PATH}"
fi

echo
echo "Release artifacts:"
ls -lh "$OUTPUT_DIR"
echo
echo "Checksums:"
cat "$CHECKSUMS_PATH"

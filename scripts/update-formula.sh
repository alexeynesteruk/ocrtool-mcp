#!/bin/bash
#
# Update Formula/ocrtool-mcp.rb to point at a GitHub Release archive.
#
# Usage:
#   ./scripts/update-formula.sh <version> <archive-sha256>
#

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

source "$ROOT_DIR/scripts/version.sh"

if [[ $# -ne 2 ]]; then
  echo "Usage: ./scripts/update-formula.sh <version> <archive-sha256>"
  exit 1
fi

VERSION="$(normalize_version "$1")"
ARCHIVE_SHA="$2"
APP_NAME="ocrtool-mcp"
RELEASE_REPOSITORY="$(read_release_repository)"
ARCHIVE_NAME="${APP_NAME}-v${VERSION}-universal-macos.tar.gz"
UNIVERSAL_NAME="${APP_NAME}-v${VERSION}-universal"
FORMULA_PATH="${ROOT_DIR}/Formula/${APP_NAME}.rb"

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

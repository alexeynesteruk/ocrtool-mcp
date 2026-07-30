#!/bin/bash
#
# Code signing script for ocrtool-mcp
# Usage: ./scripts/sign.sh <binary-path> [signing-identity]
#

set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 ]]; then
    echo "Usage: ./scripts/sign.sh <binary-path> [signing-identity]" >&2
    exit 1
fi

BINARY_PATH="$1"
IDENTITY="${2:-${SIGN_IDENTITY-}}"

echo "🔐 Signing binary: $BINARY_PATH"

# Check if binary exists
if [ ! -f "$BINARY_PATH" ]; then
    echo "❌ Error: Binary not found at $BINARY_PATH"
    exit 1
fi

if [[ -z "$IDENTITY" ]]; then
    echo "Error: provide a signing identity as the second argument or SIGN_IDENTITY." >&2
    exit 1
fi

# Sign the binary
codesign --sign "$IDENTITY" \
    --options runtime \
    --timestamp \
    --force \
    "$BINARY_PATH"

echo "✅ Binary signed successfully"

# Verify signature
echo "🔍 Verifying signature..."
codesign --verify --verbose "$BINARY_PATH"
codesign --display --verbose=4 "$BINARY_PATH"

echo ""
echo "✅ Code signing complete!"

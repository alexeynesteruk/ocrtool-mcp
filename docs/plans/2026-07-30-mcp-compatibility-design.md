# MCP Compatibility Hardening Design

## Context

The Homebrew tap currently installs `ocrtool-mcp` v1.0.0. That release performs OCR through a custom JSON-RPC method, but it does not implement the complete MCP lifecycle expected by current clients. It also writes a startup banner to standard output, which breaks MCP framing. Claude Code therefore times out while connecting.

Upstream v1.0.6 already implements `initialize`, `notifications/initialized`, `tools/list`, and `tools/call`. It also keeps standard output limited to JSON-RPC responses. The current Swift unit suite verifies the core server behavior, and a direct Claude Code health check confirms that the v1.0.6 executable connects successfully.

The upstream repository has no pull requests. One divergent fork contains Swedish-specific defaults and an incomplete discovery implementation based on the obsolete v1.0.0 structure. Those commits are not suitable for integration because upstream v1.0.6 supersedes them.

## Decision

Maintain the standards-compliant upstream v1.0.6 code in `alexeynesteruk/ocrtool-mcp` and add executable-level regression gates rather than cherry-picking obsolete fork commits.

## Changes

1. Add a Python smoke test that launches an arbitrary `ocrtool-mcp` binary through stdio.
2. Verify that initialization succeeds, every stdout message is valid JSON, and `tools/list` exposes `ocr_extract_text`.
3. Run the smoke test in CI against the Swift debug executable.
4. Run the same smoke test in release automation against the packaged universal binary.
5. Strengthen the Homebrew formula test so it validates MCP discovery instead of checking only `--help`.
6. Build the fork locally and install the maintained binary at `~/.local/bin/ocrtool-mcp`.
7. Point Codex, Claude Code, and Cursor at the maintained binary and verify real client connectivity plus OCR output.

## Compatibility

- Transport remains newline-delimited JSON-RPC over stdio.
- Tool name remains `ocr_extract_text`.
- Existing local path, file URL, HTTP URL, and Base64 inputs remain unchanged.
- Existing v1.0.6 clients and configurations remain compatible.

## Testing

- Existing Swift unit and OCR integration tests must remain green.
- The new executable smoke test must fail against the installed v1.0.0 binary and pass against the fork build.
- Claude Code must report the installed server as connected.
- A generated image containing known text must be recognized through the MCP `tools/call` interface.

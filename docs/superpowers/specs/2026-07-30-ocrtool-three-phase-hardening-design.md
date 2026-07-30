# OCRTool Three-Phase Hardening Design

## Goal

Harden the maintained `ocrtool-mcp` fork in three ordered patches while preserving compatibility with Codex, Claude Code, Cursor, and existing legacy MCP clients.

## Phase 1: Repository Cleanup and English Defaults

- Remove the stale checked-in legacy executable and prevent it from returning.
- Replace obsolete `.mcp` metadata with the current tool name, version, inputs, outputs, and limits.
- Resolve the bundled skill binary from CLI override, environment, PATH, then local build output.
- Change the default OCR language from `zh+en` to `en` in runtime behavior, schemas, help, skill tooling, examples, and documentation.
- Preserve explicit Russian support through `ru`, `ru-RU`, and mixed values such as `en+ru`.
- Remove the obsolete desktop image-renaming helper that contains a developer-specific path and shell execution.

## Phase 2: OCR Correctness and Input Security

- Query Apple Vision for languages supported by the selected recognition level instead of trusting one static list.
- Reject a language when fast recognition does not support it, with guidance to use accurate mode.
- Keep accurate Russian OCR supported and tested.
- Restrict remote inputs to HTTP and HTTPS, block private and local destinations by default, and validate redirects.
- Permit insecure HTTP or private destinations only through explicit environment opt-ins.
- Enforce a single 50 MB limit for local files, remote downloads, and decoded Base64 images.
- Validate HTTP status and image MIME type, and stop downloads when the streaming limit is exceeded.
- Replace concurrently mutated URLSession closure variables with an isolated download delegate.

## Phase 3: Modern MCP and Release Modernization

- Support initialize-era MCP `2024-11-05`, `2025-06-18`, and `2025-11-25`.
- Support modern MCP `2026-07-28` requests through per-request metadata.
- Implement `server/discover` and unsupported-version responses.
- Add modern result metadata, cache hints, `resultType`, `structuredContent`, and an OCR `outputSchema` while retaining text content for legacy clients.
- Use `oneOf` for mutually exclusive image inputs.
- Guard release output deletion and parameterize repository, tap, signing identity, and team settings.
- Update GitHub Actions majors and add deterministic metadata, protocol, Swift 6, and packaged-binary checks.
- Declare the actual minimum supported macOS version in the Homebrew formula.

## Compatibility

- Existing user-scope MCP registrations continue to point at `~/.local/bin/ocrtool-mcp`.
- Legacy clients continue to initialize normally.
- Modern clients can discover and call the same `ocr_extract_text` tool without initialization.
- Text output remains available even when structured content is returned.
- Remote localhost tests use explicit test policy rather than weakening production defaults.

## Verification

- Tests are written first for each behavior and observed failing before implementation.
- Run Swift tests with warnings as errors and Swift 6 language mode.
- Run AddressSanitizer, executable stdio tests, Python tests, JSON validation, Ruby syntax, ShellCheck, and universal release packaging.
- Install the final universal binary into `~/.local/bin/ocrtool-mcp` and verify Codex, Claude Code, Cursor configuration, legacy MCP, modern MCP, English OCR, and Russian OCR.

## Non-Goals

- No Swedish-specific defaults or localization.
- No PDF processing. `pdftools` remains the PDF OCR system.
- No remote HTTP transport server.
- No publication, tag, GitHub release, or commit without explicit user approval.

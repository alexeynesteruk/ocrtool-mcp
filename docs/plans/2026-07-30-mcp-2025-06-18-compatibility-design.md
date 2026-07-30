# MCP 2025-06-18 Compatibility Design

## Goal

Allow current MCP clients that initialize with protocol version `2025-06-18` to start `ocrtool-mcp` while preserving explicit protocol validation.

## Root Cause

The three-phase hardening implementation introduced a strict initialize-era protocol allow-list containing `2024-11-05` and `2025-11-25`. The installed binary was built from that worktree. A client requesting `2025-06-18` therefore receives the server-generated JSON-RPC `-32602` error before initialization completes.

## Design

- Add `2025-06-18` to the initialize-era protocol list.
- Echo the accepted requested version in the initialize result.
- Advertise `2025-06-18` through modern server discovery.
- Retain strict rejection of unknown initialize-era versions.
- Add Swift and executable stdio regression coverage for initialization followed by `notifications/initialized` and `tools/list`.
- Update English and Chinese protocol documentation.

## Verification

- Observe the new focused Swift test fail before changing production code.
- Observe the executable stdio regression fail against the current installed binary.
- Run focused and full Swift tests after implementation.
- Run warnings-as-errors, Swift 6 compatibility, AddressSanitizer, Python metadata and skill tests, ShellCheck, JSON checks, Ruby syntax, release packaging, and packaged-binary stdio tests.
- Rebuild and atomically install the universal binary.
- Re-run the exact `2025-06-18` initialize request and complete the stdio lifecycle against the installed binary.

## Publishing

Commit the complete three-phase hardening worktree on `feature/three-phase-hardening`, fast-forward the repository default branch `master`, and push `origin/master`.

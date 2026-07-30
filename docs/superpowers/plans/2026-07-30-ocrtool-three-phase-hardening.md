# OCRTool Three-Phase Hardening Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver repository cleanup, secure and correct OCR inputs, and dual-era MCP support in three independently verified patches.

**Architecture:** Keep the newline-delimited stdio executable and the existing Swift core. Add explicit runtime policy types for remote inputs, query Vision capabilities by recognition level, and route legacy or modern MCP semantics from request metadata. Preserve text content while adding modern structured results.

**Tech Stack:** Swift 5.9 package, AppKit, Vision, Foundation URLSession, XCTest, Python unittest, Bash, Homebrew Ruby formula, GitHub Actions.

---

### Task 1: Clean Repository and Default to English

**Files:**
- Delete: `ocrtool-mcp`
- Delete: `test/python/rename_images_by_ocr.py`
- Modify: `.gitignore`
- Modify: `.mcp/config.json`
- Replace: `.mcp/schema/ocr_text.json` with `.mcp/schema/ocr_extract_text.json`
- Modify: `Sources/OCRToolMCPCore/OCRToolMCPServer.swift`
- Modify: `Sources/OCRToolMCP/main.swift`
- Modify: `skill/ocr-workflow/SKILL.md`
- Modify: `skill/ocr-workflow/scripts/run_ocr.py`
- Modify: `README.md`
- Modify: `README.zh.md`
- Modify: `scripts/check-version-consistency.sh`
- Test: `Tests/OCRToolMCPCoreTests/OCRToolMCPServerTests.swift`
- Create: `test/python/test_skill_runner.py`

- [ ] Add tests asserting omitted `lang` uses English, Russian remains accepted, the tool schema advertises English as default, and the skill runner defaults to English.
- [ ] Run focused tests and confirm failures mention the old `zh+en` default.
- [ ] Change runtime, schema, help, skill, and documentation defaults to `en`.
- [ ] Remove stale executable and helper, update binary resolution and ignore rules, and rewrite accurate MCP metadata.
- [ ] Run Swift and Python tests and confirm the phase passes.

### Task 2: Harden Languages, URLs, and Payload Limits

**Files:**
- Modify: `Sources/OCRToolMCPCore/OCRToolMCPServer.swift`
- Modify: `Tests/OCRToolMCPCoreTests/OCRToolMCPServerTests.swift`
- Modify: `README.md`
- Modify: `README.zh.md`

- [ ] Add failing tests for Russian fast-mode rejection, accurate Russian acceptance, private URL rejection, disallowed schemes, HTTP status failures, MIME failures, redirect validation, oversized remote data, oversized Base64, and oversized local files.
- [ ] Add a runtime policy that defaults to public HTTPS and supports explicit environment opt-ins for HTTP and private destinations.
- [ ] Query Vision languages for the selected recognition level and resolve aliases against the returned list.
- [ ] Implement a bounded URLSession delegate with status, MIME, redirect, and incremental size validation.
- [ ] Apply the same 50 MB limit to local and Base64 inputs.
- [ ] Run focused tests, Swift 6 warning checks, full tests, and AddressSanitizer.

### Task 3: Add Modern MCP and Release Modernization

**Files:**
- Modify: `Sources/OCRToolMCPCore/OCRToolMCPServer.swift`
- Modify: `Sources/OCRToolMCP/main.swift`
- Modify: `Tests/OCRToolMCPCoreTests/OCRToolMCPServerTests.swift`
- Modify: `test/python/test_mcp_stdio.py`
- Create: `test/python/test_metadata.py`
- Modify: `scripts/build-release.sh`
- Modify: `scripts/update-formula.sh`
- Modify: `scripts/notarize.sh`
- Modify: `Formula/ocrtool-mcp.rb`
- Modify: `.github/workflows/ci.yml`
- Modify: `.github/workflows/release.yml`
- Modify: `README.md`
- Modify: `README.zh.md`

- [ ] Add failing tests for `server/discover`, modern per-request metadata, unsupported versions, modern tools/list cache fields, `structuredContent`, `outputSchema`, and `oneOf` inputs.
- [ ] Implement initialize-era `2024-11-05`, `2025-06-18`, and `2025-11-25` plus modern `2026-07-28` request routing.
- [ ] Add modern discovery, result metadata, cache hints, structured OCR output, and strict schemas.
- [ ] Add modern executable lifecycle coverage and metadata consistency tests.
- [ ] Guard release paths, parameterize repository and signing settings, update action majors, and declare macOS Monterey for Homebrew.
- [ ] Run the complete verification matrix and build a universal release binary.

### Task 4: Install and Verify the Shared Binary

**Files:**
- Update outside repository: `~/.local/bin/ocrtool-mcp`

- [ ] Build a universal release binary with signing and notarization disabled for local installation.
- [ ] Replace the shared binary atomically and verify both architectures.
- [ ] Verify Claude Code, Codex, and Cursor registrations still point to the shared binary.
- [ ] Run legacy and modern MCP lifecycle tests against the installed binary.
- [ ] Run real English and Russian OCR calls against the installed binary.
- [ ] Confirm both the feature worktree and primary checkout have expected clean states except for the intended feature diff.

Commits, pushes, tags, releases, and pull requests require separate user approval.

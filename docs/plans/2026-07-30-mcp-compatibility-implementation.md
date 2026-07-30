# MCP Compatibility Hardening Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Prevent legacy or stdout-contaminated OCR binaries from passing CI, release packaging, or Homebrew validation.

**Architecture:** Keep the working Swift MCP server unchanged. Add a process-level Python smoke test that exercises the executable through stdio, then reuse that test in CI and release packaging. Strengthen generated Homebrew formula tests with the same lifecycle expectations.

**Tech Stack:** Swift 5.9, XCTest, Python 3 standard library, GitHub Actions, Homebrew formula Ruby.

---

### Task 1: Add executable MCP smoke test

**Files:**
- Create: `test/python/test_mcp_stdio.py`

**Step 1: Write the failing test**

Create a Python `unittest` program that accepts a binary path, starts it with pipes, sends `initialize`, `notifications/initialized`, and `tools/list`, and requires each stdout line to decode as JSON.

**Step 2: Verify the regression is detected**

Run: `python3 test/python/test_mcp_stdio.py /opt/homebrew/bin/ocrtool-mcp`

Expected: FAIL because v1.0.0 emits a non-JSON startup banner or does not expose `ocr_extract_text` through `tools/list`.

**Step 3: Verify current source passes**

Run: `swift build && python3 test/python/test_mcp_stdio.py .build/debug/ocrtool-mcp`

Expected: PASS.

**Step 4: Commit**

```bash
git add test/python/test_mcp_stdio.py
git commit -m "test: add executable MCP smoke coverage"
```

### Task 2: Gate CI and release artifacts

**Files:**
- Modify: `.github/workflows/ci.yml`
- Modify: `.github/workflows/release.yml`
- Modify: `scripts/build-release.sh`

**Step 1: Add smoke-test invocations**

Run the Python smoke test against `.build/debug/ocrtool-mcp` in CI and against each packaged universal binary in release automation and `build-release.sh`.

**Step 2: Run focused verification**

Run: `swift test && swift build && python3 test/python/test_mcp_stdio.py .build/debug/ocrtool-mcp`

Expected: all checks pass.

**Step 3: Commit**

```bash
git add .github/workflows/ci.yml .github/workflows/release.yml scripts/build-release.sh
git commit -m "ci: validate packaged MCP lifecycle"
```

### Task 3: Strengthen Homebrew formula validation

**Files:**
- Modify: `Formula/ocrtool-mcp.rb`
- Modify: `scripts/update-formula.sh`
- Modify: `scripts/build-release.sh`

**Step 1: Replace help-only tests**

Use `pipe_output` to send the MCP initialization and discovery sequence, parse every response line as JSON, and assert that `ocr_extract_text` is advertised.

**Step 2: Verify formula generation**

Run: `./scripts/update-formula.sh 1.0.6 acabe911d786ec6feefe7331da74673ef52747a8c7bf6f0222e60e1ca75735ea`

Expected: generated formula retains the stronger MCP lifecycle test.

**Step 3: Commit**

```bash
git add Formula/ocrtool-mcp.rb scripts/update-formula.sh scripts/build-release.sh
git commit -m "test: validate MCP discovery in formula"
```

### Task 4: Document legacy binary troubleshooting

**Files:**
- Modify: `README.md`
- Modify: `README.zh.md`
- Modify: `CHANGELOG.md`

**Step 1: Add upgrade guidance**

Document that v1.0.0 used a legacy custom JSON-RPC interface and that current MCP clients require v1.0.6 or later.

**Step 2: Commit**

```bash
git add README.md README.zh.md CHANGELOG.md
git commit -m "docs: explain legacy MCP timeout recovery"
```

### Task 5: Build, install, and publish the fork

**Files:**
- Install: `~/.local/bin/ocrtool-mcp`
- Modify: `~/.codex/config.toml`
- Modify: `~/.claude.json`
- Modify: `~/.cursor/mcp.json`

**Step 1: Run full verification**

Run: `swift test`

Run: `SIGN_IDENTITY="" NOTARIZE=never UPDATE_FORMULA=false ./scripts/build-release.sh local`

Expected: tests pass and a universal packaged binary is produced.

**Step 2: Install the binary**

Copy the packaged binary to `~/.local/bin/ocrtool-mcp` with executable permissions.

**Step 3: Repoint clients**

Set Codex, Claude Code, and Cursor to `/Users/anesteruk/.local/bin/ocrtool-mcp`.

**Step 4: Verify client health and OCR**

Run Claude Code MCP health checks and execute a direct `tools/call` against a generated image containing known text.

**Step 5: Publish and merge**

Push the feature branch, open a pull request in `alexeynesteruk/ocrtool-mcp`, and merge it after local verification passes.

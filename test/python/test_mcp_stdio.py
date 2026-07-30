#!/usr/bin/env python3

import json
import pathlib
import selectors
import subprocess
import sys
import time
import unittest


if len(sys.argv) < 2:
    raise SystemExit("Usage: test_mcp_stdio.py <path-to-ocrtool-mcp>")

BINARY_PATH = pathlib.Path(sys.argv.pop(1)).expanduser().resolve()


class MCPStdioSmokeTest(unittest.TestCase):
    def setUp(self):
        self.assertTrue(BINARY_PATH.is_file(), f"Binary not found: {BINARY_PATH}")
        self.process = subprocess.Popen(
            [str(BINARY_PATH)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            bufsize=1,
        )

    def tearDown(self):
        if self.process.stdin:
            self.process.stdin.close()
        if self.process.poll() is None:
            self.process.terminate()
            try:
                self.process.wait(timeout=2)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait()
        if self.process.stdout:
            self.process.stdout.close()
        if self.process.stderr:
            self.process.stderr.close()

    def send(self, payload):
        self.assertIsNotNone(self.process.stdin)
        self.process.stdin.write(json.dumps(payload) + "\n")
        self.process.stdin.flush()

    def receive_json(self):
        self.assertIsNotNone(self.process.stdout)
        selector = selectors.DefaultSelector()
        selector.register(self.process.stdout, selectors.EVENT_READ)
        deadline = time.monotonic() + 5

        try:
            while time.monotonic() < deadline:
                if not selector.select(timeout=0.25):
                    continue
                line = self.process.stdout.readline()
                self.assertTrue(line, "MCP server closed stdout before responding")
                try:
                    return json.loads(line)
                except json.JSONDecodeError as error:
                    self.fail(f"MCP server emitted non-JSON stdout: {line.rstrip()!r}: {error}")
        finally:
            selector.close()

        self.fail("MCP server did not respond within five seconds")

    def modern_params(self, values=None, protocol_version="2026-07-28"):
        params = dict(values or {})
        params["_meta"] = {
            "io.modelcontextprotocol/protocolVersion": protocol_version,
            "io.modelcontextprotocol/clientInfo": {
                "name": "stdio-smoke-test",
                "version": "1.0",
            },
            "io.modelcontextprotocol/clientCapabilities": {},
        }
        return params

    def test_initializes_and_advertises_ocr_tool(self):
        self.send(
            {
                "jsonrpc": "2.0",
                "id": 1,
                "method": "initialize",
                "params": {
                    "protocolVersion": "2024-11-05",
                    "capabilities": {},
                    "clientInfo": {"name": "stdio-smoke-test", "version": "1.0"},
                },
            }
        )
        initialize = self.receive_json()
        self.assertEqual(initialize.get("id"), 1)
        self.assertIn("tools", initialize["result"]["capabilities"])

        self.send({"jsonrpc": "2.0", "method": "notifications/initialized"})
        self.send({"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}})
        tools_response = self.receive_json()
        self.assertEqual(tools_response.get("id"), 2)
        tool_names = [tool["name"] for tool in tools_response["result"]["tools"]]
        self.assertIn("ocr_extract_text", tool_names)

    def test_initializes_with_2025_06_18_and_advertises_ocr_tool(self):
        self.send(
            {
                "jsonrpc": "2.0",
                "id": 1,
                "method": "initialize",
                "params": {
                    "protocolVersion": "2025-06-18",
                    "capabilities": {},
                    "clientInfo": {"name": "stdio-smoke-test", "version": "1.0"},
                },
            }
        )
        initialize = self.receive_json()
        self.assertEqual(initialize.get("id"), 1)
        self.assertEqual(initialize["result"]["protocolVersion"], "2025-06-18")

        self.send({"jsonrpc": "2.0", "method": "notifications/initialized"})
        self.send({"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}})
        tools_response = self.receive_json()
        self.assertEqual(tools_response.get("id"), 2)
        tool_names = [tool["name"] for tool in tools_response["result"]["tools"]]
        self.assertIn("ocr_extract_text", tool_names)

    def test_modern_discovery_returns_protocol_and_cache_metadata(self):
        self.send(
            {
                "jsonrpc": "2.0",
                "id": "discover-1",
                "method": "server/discover",
                "params": self.modern_params(),
            }
        )
        response = self.receive_json()
        result = response["result"]
        server_info = result["_meta"]["io.modelcontextprotocol/serverInfo"]

        self.assertEqual(response.get("id"), "discover-1")
        self.assertEqual(result["resultType"], "complete")
        self.assertEqual(result["ttlMs"], 3_600_000)
        self.assertEqual(result["cacheScope"], "public")
        self.assertIn("2024-11-05", result["supportedVersions"])
        self.assertIn("2025-06-18", result["supportedVersions"])
        self.assertIn("2025-11-25", result["supportedVersions"])
        self.assertIn("2026-07-28", result["supportedVersions"])
        self.assertEqual(server_info["name"], "ocrtool-mcp")

    def test_modern_tools_list_advertises_strict_input_and_output_schemas(self):
        self.send(
            {
                "jsonrpc": "2.0",
                "id": "tools-1",
                "method": "tools/list",
                "params": self.modern_params(),
            }
        )
        response = self.receive_json()
        result = response["result"]
        tool = next(
            tool for tool in result["tools"] if tool["name"] == "ocr_extract_text"
        )

        self.assertEqual(result["resultType"], "complete")
        self.assertEqual(result["ttlMs"], 300_000)
        self.assertEqual(result["cacheScope"], "public")
        self.assertIn("io.modelcontextprotocol/serverInfo", result["_meta"])
        self.assertIn("oneOf", tool["inputSchema"])
        self.assertNotIn("anyOf", tool["inputSchema"])
        self.assertEqual(tool["outputSchema"]["type"], "object")
        self.assertTrue(tool["annotations"]["readOnlyHint"])

    def test_modern_requests_reject_unsupported_protocol_versions(self):
        self.send(
            {
                "jsonrpc": "2.0",
                "id": "unsupported-1",
                "method": "tools/list",
                "params": self.modern_params(protocol_version="1900-01-01"),
            }
        )
        response = self.receive_json()

        self.assertEqual(response.get("id"), "unsupported-1")
        self.assertEqual(response["error"]["code"], -32022)
        self.assertIn("2026-07-28", response["error"]["data"]["supported"])


if __name__ == "__main__":
    unittest.main()

#!/usr/bin/env python3

import json
import pathlib
import re
import unittest


ROOT = pathlib.Path(__file__).resolve().parents[2]
MAINTAINED_REPOSITORY = "https://github.com/alexeynesteruk/ocrtool-mcp"
UPSTREAM_REPOSITORY = "https://github.com/ihugang/ocrtool-mcp"


class MetadataConsistencyTest(unittest.TestCase):
    def read(self, relative_path):
        return (ROOT / relative_path).read_text(encoding="utf-8")

    def test_versions_and_schema_names_are_consistent(self):
        version = self.read("VERSION").strip()
        config = json.loads(self.read(".mcp/config.json"))
        server_source = self.read("Sources/OCRToolMCPCore/OCRToolMCPServer.swift")

        self.assertEqual(config["version"], version)
        self.assertRegex(
            server_source,
            rf'public static let serverVersion = "{re.escape(version)}"',
        )
        self.assertEqual(
            config["tools"][0]["inputSchema"],
            ".mcp/schema/ocr_extract_text.json",
        )
        self.assertTrue((ROOT / ".mcp/schema/ocr_extract_text.json").is_file())
        self.assertFalse((ROOT / ".mcp/schema/ocr_text.json").exists())

    def test_metadata_uses_maintained_fork_and_secure_defaults(self):
        config = json.loads(self.read(".mcp/config.json"))
        schema = json.loads(self.read(".mcp/schema/ocr_extract_text.json"))

        self.assertEqual(config["repository"], MAINTAINED_REPOSITORY)
        self.assertNotIn("HTTP URL", config["tools"][0]["description"])
        self.assertIn("HTTPS URL", config["tools"][0]["description"])
        self.assertEqual(config["defaults"]["lang"], "en")
        self.assertEqual(config["environment"]["OCRTOOL_MCP_ALLOW_HTTP"], "0")
        self.assertEqual(
            config["environment"]["OCRTOOL_MCP_ALLOW_PRIVATE_URLS"], "0"
        )
        self.assertEqual(schema["properties"]["lang"]["default"], "en")
        self.assertIn("HTTPS", schema["properties"]["url"]["description"])
        self.assertNotIn("HTTP or HTTPS", schema["properties"]["url"]["description"])
        self.assertIn("oneOf", schema)
        self.assertNotIn("anyOf", schema)

    def test_release_automation_is_fork_safe(self):
        release_files = [
            "scripts/build-release.sh",
            "scripts/update-formula.sh",
            "scripts/notarize.sh",
            "scripts/sign.sh",
            ".github/workflows/release.yml",
        ]
        combined = "\n".join(self.read(path) for path in release_files)

        self.assertNotIn(UPSTREAM_REPOSITORY, combined)
        self.assertNotIn("Hangzhou Gravity Cyberinfo", combined)
        self.assertNotIn("6X2HSWDZCR", combined)
        build_release = self.read("scripts/build-release.sh")
        self.assertIn("RELEASE_REPOSITORY", build_release)
        self.assertIn("os.path.realpath", build_release)
        self.assertIn("HOMEBREW_TAP", self.read(".github/workflows/release.yml"))

    def test_formula_and_workflows_use_supported_platforms_and_checks(self):
        formula = self.read("Formula/ocrtool-mcp.rb")
        ci = self.read(".github/workflows/ci.yml")
        release = self.read(".github/workflows/release.yml")

        self.assertIn(f'homepage "{MAINTAINED_REPOSITORY}"', formula)
        self.assertIn(
            f'url "{UPSTREAM_REPOSITORY}/releases/download/v1.0.6/',
            formula,
        )
        self.assertIn("depends_on :macos => :monterey", formula)
        self.assertIn("actions/checkout@v7.0.1", ci)
        self.assertIn("maxim-lobanov/setup-xcode@v1.7.0", ci)
        self.assertIn("swift test -Xswiftc -warnings-as-errors", ci)
        self.assertIn("test/python/test_metadata.py", ci)
        self.assertIn("shellcheck -x scripts/*.sh", ci)
        self.assertIn("actions/checkout@v7.0.1", release)
        self.assertIn("maxim-lobanov/setup-xcode@v1.7.0", release)
        self.assertIn("softprops/action-gh-release@v3.0.2", release)
        self.assertIn("test/python/test_metadata.py", release)

    def test_current_download_links_target_the_published_v1_0_6_release(self):
        expected = f"{UPSTREAM_REPOSITORY}/releases/download/v${{VERSION}}/"

        self.assertIn(expected, self.read("README.md"))
        self.assertIn(expected, self.read("README.zh.md"))

    def test_readme_does_not_reference_removed_helper(self):
        readme = self.read("README.md")

        self.assertNotIn("test/python/rename_images_by_ocr.py", readme)
        self.assertIn("server/discover", readme)
        self.assertIn("structuredContent", readme)

    def test_code_signing_guide_matches_parameterized_release_scripts(self):
        guide = self.read("docs/CODE_SIGNING.md")

        self.assertNotIn("6X2HSWDZCR", guide)
        self.assertNotIn("AC_PASSWORD", guide)
        self.assertIn("SIGN_IDENTITY", guide)
        self.assertIn("APPLE_SIGN_IDENTITY", guide)
        self.assertIn("APPLE_KEYCHAIN_PROFILE", guide)
        self.assertIn("OCRTOOL_NOTARY", guide)
        self.assertIn(
            "./scripts/sign.sh .build/apple/Products/Release/ocrtool-mcp",
            guide,
        )


if __name__ == "__main__":
    unittest.main()

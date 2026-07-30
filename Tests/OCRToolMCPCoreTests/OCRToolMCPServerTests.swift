import AppKit
import Foundation
import XCTest
@testable import OCRToolMCPCore

final class OCRToolMCPServerTests: XCTestCase {
    func testInitializeReturnsServerCapabilities() throws {
        var server = OCRToolMCPServer()

        let responseText = try XCTUnwrap(
            server.handleLine(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"test","version":"1.0.4"}}}"#)
        )
        let response = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(responseText.utf8)) as? [String: Any]
        )
        let result = try XCTUnwrap(response["result"] as? [String: Any])
        let serverInfo = try XCTUnwrap(result["serverInfo"] as? [String: Any])
        let capabilities = try XCTUnwrap(result["capabilities"] as? [String: Any])
        let tools = try XCTUnwrap(capabilities["tools"] as? [String: Any])

        XCTAssertEqual(result["protocolVersion"] as? String, "2024-11-05")
        XCTAssertEqual(serverInfo["name"] as? String, "ocrtool-mcp")
        XCTAssertEqual(serverInfo["version"] as? String, OCRToolMCPServer.serverVersion)
        XCTAssertEqual(tools["listChanged"] as? Bool, false)
    }

    func testInitializeSupportsLegacy2025Protocol() throws {
        var server = OCRToolMCPServer()

        let response = try send(
            to: &server,
            method: "initialize",
            id: 1,
            params: [
                "protocolVersion": "2025-11-25",
                "capabilities": [:],
                "clientInfo": ["name": "test", "version": "1.0"]
            ]
        )
        let result = try XCTUnwrap(response["result"] as? [String: Any])

        XCTAssertEqual(result["protocolVersion"] as? String, "2025-11-25")
    }

    func testInitializeSupports2025JuneProtocolLifecycle() throws {
        var server = OCRToolMCPServer()

        let initialize = try send(
            to: &server,
            method: "initialize",
            id: 1,
            params: [
                "protocolVersion": "2025-06-18",
                "capabilities": [:],
                "clientInfo": ["name": "test", "version": "1.0"]
            ]
        )
        let result = try XCTUnwrap(initialize["result"] as? [String: Any])
        XCTAssertEqual(result["protocolVersion"] as? String, "2025-06-18")

        _ = server.handleLine(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
        let tools = try send(to: &server, method: "tools/list", id: 2)
        let toolsResult = try XCTUnwrap(tools["result"] as? [String: Any])
        let definitions = try XCTUnwrap(toolsResult["tools"] as? [[String: Any]])

        XCTAssertTrue(definitions.contains { $0["name"] as? String == OCRToolMCPServer.toolName })
    }

    func testServerDiscoverReturnsModernCapabilities() throws {
        var server = OCRToolMCPServer()

        let response = try sendModern(to: &server, method: "server/discover", id: "discover-1")
        let result = try XCTUnwrap(response["result"] as? [String: Any])
        let supportedVersions = try XCTUnwrap(result["supportedVersions"] as? [String])
        let metadata = try XCTUnwrap(result["_meta"] as? [String: Any])
        let serverInfo = try XCTUnwrap(metadata["io.modelcontextprotocol/serverInfo"] as? [String: Any])

        XCTAssertEqual(result["resultType"] as? String, "complete")
        XCTAssertEqual(result["ttlMs"] as? Int, 3_600_000)
        XCTAssertEqual(result["cacheScope"] as? String, "public")
        XCTAssertTrue(supportedVersions.contains("2024-11-05"))
        XCTAssertTrue(supportedVersions.contains("2025-06-18"))
        XCTAssertTrue(supportedVersions.contains("2025-11-25"))
        XCTAssertTrue(supportedVersions.contains("2026-07-28"))
        XCTAssertEqual(serverInfo["name"] as? String, OCRToolMCPServer.serverName)
        XCTAssertEqual(serverInfo["version"] as? String, OCRToolMCPServer.serverVersion)
    }

    func testModernRequestRejectsUnsupportedProtocolVersion() throws {
        var server = OCRToolMCPServer()

        let response = try sendModern(
            to: &server,
            method: "tools/list",
            id: 1,
            protocolVersion: "1900-01-01"
        )
        let error = try XCTUnwrap(response["error"] as? [String: Any])
        let data = try XCTUnwrap(error["data"] as? [String: Any])

        XCTAssertEqual(error["code"] as? Int, -32022)
        XCTAssertEqual(data["requested"] as? String, "1900-01-01")
        XCTAssertEqual(Set(try XCTUnwrap(data["supported"] as? [String])), Set(OCRToolMCPServer.supportedProtocolVersions))
    }

    func testModernRequestRequiresClientCapabilitiesMetadata() throws {
        var server = OCRToolMCPServer()

        let response = try send(
            to: &server,
            method: "tools/list",
            id: 1,
            params: [
                "_meta": [
                    "io.modelcontextprotocol/protocolVersion": "2026-07-28"
                ]
            ]
        )
        let error = try XCTUnwrap(response["error"] as? [String: Any])

        XCTAssertEqual(error["code"] as? Int, -32602)
        XCTAssertTrue((error["message"] as? String)?.contains("clientCapabilities") == true)
    }

    func testToolsListRequiresInitializedNotification() throws {
        var server = OCRToolMCPServer()
        _ = server.handleLine(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"test","version":"1.0.4"}}}"#)

        let response = try XCTUnwrap(
            server.handleLine(#"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}"#)
        )

        XCTAssertTrue(response.contains("Server not ready"))
    }

    func testToolsListReturnsOCRToolAfterInitialization() throws {
        var server = OCRToolMCPServer()
        _ = server.handleLine(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"test","version":"1.0.4"}}}"#)
        _ = server.handleLine(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)

        let response = try XCTUnwrap(
            server.handleLine(#"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}"#)
        )

        XCTAssertTrue(response.contains(#""name":"ocr_extract_text""#))
        XCTAssertTrue(response.contains(#""inputSchema""#))
        XCTAssertTrue(response.contains("Default: en."))
        XCTAssertFalse(response.contains("Default: zh+en."))
    }

    func testModernToolsListIncludesCachingMetadataAndStrictSchemas() throws {
        var server = OCRToolMCPServer()

        let response = try sendModern(to: &server, method: "tools/list", id: 1)
        let result = try XCTUnwrap(response["result"] as? [String: Any])
        let tools = try XCTUnwrap(result["tools"] as? [[String: Any]])
        let tool = try XCTUnwrap(tools.first)
        let inputSchema = try XCTUnwrap(tool["inputSchema"] as? [String: Any])
        let outputSchema = try XCTUnwrap(tool["outputSchema"] as? [String: Any])
        let metadata = try XCTUnwrap(result["_meta"] as? [String: Any])

        XCTAssertEqual(result["resultType"] as? String, "complete")
        XCTAssertEqual(result["ttlMs"] as? Int, 300_000)
        XCTAssertEqual(result["cacheScope"] as? String, "public")
        XCTAssertNotNil(metadata["io.modelcontextprotocol/serverInfo"])
        XCTAssertNotNil(inputSchema["oneOf"])
        XCTAssertNil(inputSchema["anyOf"])
        XCTAssertEqual(outputSchema["type"] as? String, "object")
    }

    func testModernToolCallReturnsStructuredContentAndText() throws {
        let imageURL = try makeTestImage(text: "MODERN")
        defer { try? FileManager.default.removeItem(at: imageURL) }
        var server = OCRToolMCPServer()

        let response = try sendModern(
            to: &server,
            method: "tools/call",
            id: 1,
            params: [
                "name": OCRToolMCPServer.toolName,
                "arguments": [
                    "image_path": imageURL.path,
                    "format": "text"
                ]
            ]
        )
        let result = try XCTUnwrap(response["result"] as? [String: Any])
        let structuredContent = try XCTUnwrap(result["structuredContent"] as? [String: Any])
        let lines = try XCTUnwrap(structuredContent["lines"] as? [[String: Any]])
        let content = try XCTUnwrap(result["content"] as? [[String: Any]])
        let text = try XCTUnwrap(content.first?["text"] as? String)

        XCTAssertEqual(result["resultType"] as? String, "complete")
        XCTAssertEqual(result["isError"] as? Bool, false)
        XCTAssertNotNil(result["_meta"])
        XCTAssertTrue(normalized(text).contains("MODERN"), "Unexpected OCR output: \(text)")
        XCTAssertTrue(lines.contains { normalized($0["text"] as? String ?? "").contains("MODERN") })
    }

    func testToolCallDefaultsToEnglishWhenLanguageIsOmitted() throws {
        let imageURL = try makeTestImage(text: "ENGLISH")
        defer { try? FileManager.default.removeItem(at: imageURL) }

        let response = try callTool(arguments: [
            "image_path": imageURL.path,
            "format": "text"
        ])

        let toolText = try extractToolText(response)
        XCTAssertTrue(normalized(toolText).contains("ENGLISH"), "Unexpected OCR output: \(toolText)")
    }

    func testToolCallAcceptsRussianAliasInAccurateMode() throws {
        let imageURL = try makeTestImage(text: "ПРИВЕТ")
        defer { try? FileManager.default.removeItem(at: imageURL) }

        let response = try callTool(arguments: [
            "image_path": imageURL.path,
            "format": "text",
            "lang": "ru"
        ])

        let toolText = try extractToolText(response)
        XCTAssertTrue(normalized(toolText).contains("ПРИВЕТ"), "Unexpected OCR output: \(toolText)")
    }

    func testToolCallRejectsRussianInFastMode() throws {
        let imageURL = try makeTestImage(text: "ПРИВЕТ")
        defer { try? FileManager.default.removeItem(at: imageURL) }

        let response = try callTool(arguments: [
            "image_path": imageURL.path,
            "format": "text",
            "lang": "ru",
            "enhanced": false
        ])

        let errorText = try extractToolErrorText(response)
        XCTAssertTrue(errorText.contains("accurate mode"), "Unexpected error: \(errorText)")
        XCTAssertTrue(errorText.contains("ru-RU"), "Unexpected error: \(errorText)")
    }

    func testToolCallReturnsToolErrorForMissingImageInput() throws {
        var server = OCRToolMCPServer()
        _ = server.handleLine(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"test","version":"1.0.4"}}}"#)
        _ = server.handleLine(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)

        let response = try XCTUnwrap(
            server.handleLine(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"ocr_extract_text","arguments":{"format":"text","output":{"insertAsComment":true,"language":"python"}}}}"#)
        )

        XCTAssertTrue(response.contains(#""isError":true"#))
        XCTAssertTrue(response.contains("Exactly one of"))
    }

    func testToolCallRecognizesLocalImagePath() throws {
        let imageURL = try makeTestImage(text: "HELLO")
        defer { try? FileManager.default.removeItem(at: imageURL) }

        let response = try callTool(arguments: [
            "image_path": imageURL.path,
            "format": "text",
            "lang": "en"
        ])

        let toolText = try extractToolText(response)
        XCTAssertTrue(normalized(toolText).contains("HELLO"), "Unexpected OCR output: \(toolText)")
    }

    func testToolCallRecognizesFileURLInput() throws {
        let imageURL = try makeTestImage(text: "HELLO")
        defer { try? FileManager.default.removeItem(at: imageURL) }

        let response = try callTool(arguments: [
            "url": imageURL.absoluteString,
            "format": "text",
            "lang": "en"
        ])

        let toolText = try extractToolText(response)
        XCTAssertTrue(normalized(toolText).contains("HELLO"), "Unexpected OCR output: \(toolText)")
    }

    func testToolCallRecognizesHTTPURLInput() throws {
        let imageURL = try makeTestImage(text: "HELLO")
        defer { try? FileManager.default.removeItem(at: imageURL) }

        let server = try LocalHTTPServer(rootDirectory: imageURL.deletingLastPathComponent())
        defer { server.stop() }

        let response = try withRemoteOptIns {
            try callTool(arguments: [
                "url": server.url(for: imageURL.lastPathComponent).absoluteString,
                "format": "text",
                "lang": "en"
            ])
        }

        let toolText = try extractToolText(response)
        XCTAssertTrue(normalized(toolText).contains("HELLO"), "Unexpected OCR output: \(toolText)")
    }

    func testToolCallRejectsHTTPURLByDefault() throws {
        let response = try callTool(arguments: [
            "url": "http://example.com/image.png",
            "format": "text"
        ])

        let errorText = try extractToolErrorText(response)
        XCTAssertTrue(errorText.contains("HTTPS"), "Unexpected error: \(errorText)")
    }

    func testToolCallRejectsPrivateURLByDefault() throws {
        let response = try callTool(arguments: [
            "url": "https://127.0.0.1/image.png",
            "format": "text"
        ])

        let errorText = try extractToolErrorText(response)
        XCTAssertTrue(errorText.contains("private or local"), "Unexpected error: \(errorText)")
    }

    func testToolCallRejectsUnsupportedRemoteScheme() throws {
        let response = try callTool(arguments: [
            "url": "ftp://example.com/image.png",
            "format": "text"
        ])

        let errorText = try extractToolErrorText(response)
        XCTAssertTrue(errorText.contains("HTTPS"), "Unexpected error: \(errorText)")
    }

    func testToolCallReportsHTTPStatusFailure() throws {
        let server = try LocalHTTPServer(rootDirectory: FileManager.default.temporaryDirectory)
        defer { server.stop() }

        let response = try withRemoteOptIns {
            try callTool(arguments: [
                "url": server.url(for: "status-404").absoluteString,
                "format": "text"
            ])
        }

        let errorText = try extractToolErrorText(response)
        XCTAssertTrue(errorText.contains("HTTP status 404"), "Unexpected error: \(errorText)")
    }

    func testToolCallRejectsNonImageMIMEType() throws {
        let server = try LocalHTTPServer(rootDirectory: FileManager.default.temporaryDirectory)
        defer { server.stop() }

        let response = try withRemoteOptIns {
            try callTool(arguments: [
                "url": server.url(for: "text-response").absoluteString,
                "format": "text"
            ])
        }

        let errorText = try extractToolErrorText(response)
        XCTAssertTrue(errorText.contains("image MIME type"), "Unexpected error: \(errorText)")
    }

    func testDownloaderValidatesRedirectDestination() throws {
        let downloader = BoundedImageDownloader(
            policy: OCRRuntimePolicy(environment: ["OCRTOOL_MCP_ALLOW_HTTP": "1"])
        )
        let originalURL = try XCTUnwrap(URL(string: "https://example.com/image.png"))
        let redirectURL = try XCTUnwrap(URL(string: "https://127.0.0.1/image.png"))
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: originalURL)
        let response = try XCTUnwrap(
            HTTPURLResponse(url: originalURL, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: nil)
        )
        let request = URLRequest(url: redirectURL)
        var redirectDecision: URLRequest? = request

        downloader.urlSession(
            session,
            task: task,
            willPerformHTTPRedirection: response,
            newRequest: request
        ) { redirectDecision = $0 }

        XCTAssertNil(redirectDecision)
        session.invalidateAndCancel()
    }

    func testToolCallRejectsOversizedRemoteContentLength() throws {
        let server = try LocalHTTPServer(rootDirectory: FileManager.default.temporaryDirectory)
        defer { server.stop() }

        let response = try withRemoteOptIns {
            try callTool(arguments: [
                "url": server.url(for: "oversized").absoluteString,
                "format": "text"
            ])
        }

        let errorText = try extractToolErrorText(response)
        XCTAssertTrue(errorText.contains("50 MB"), "Unexpected error: \(errorText)")
    }

    func testToolCallRejectsOversizedBase64Input() throws {
        let oversizedData = Data(repeating: 0, count: 50 * 1024 * 1024 + 1)
        let response = try callTool(arguments: [
            "base64": oversizedData.base64EncodedString(),
            "format": "text"
        ])

        let errorText = try extractToolErrorText(response)
        XCTAssertTrue(errorText.contains("50 MB"), "Unexpected error: \(errorText)")
    }

    func testToolCallRejectsOversizedLocalFile() throws {
        let imageURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("png")
        XCTAssertTrue(FileManager.default.createFile(atPath: imageURL.path, contents: nil))
        let file = try FileHandle(forWritingTo: imageURL)
        try file.truncate(atOffset: UInt64(50 * 1024 * 1024 + 1))
        try file.close()
        defer { try? FileManager.default.removeItem(at: imageURL) }

        let response = try callTool(arguments: [
            "image_path": imageURL.path,
            "format": "text"
        ])

        let errorText = try extractToolErrorText(response)
        XCTAssertTrue(errorText.contains("50 MB"), "Unexpected error: \(errorText)")
    }

    func testToolCallRecognizesBase64ImageInput() throws {
        let imageURL = try makeTestImage(text: "HELLO")
        defer { try? FileManager.default.removeItem(at: imageURL) }

        let imageData = try Data(contentsOf: imageURL)
        let response = try callTool(arguments: [
            "base64": imageData.base64EncodedString(),
            "format": "structured",
            "lang": "en"
        ])

        let toolText = try extractToolText(response)
        let structuredPayload = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(toolText.utf8)) as? [String: Any]
        )
        let lines = try XCTUnwrap(structuredPayload["lines"] as? [[String: Any]])
        let recognizedText = lines
            .compactMap { $0["text"] as? String }
            .joined(separator: " ")

        XCTAssertFalse(lines.isEmpty)
        XCTAssertTrue(normalized(recognizedText).contains("HELLO"), "Unexpected OCR output: \(recognizedText)")
    }

    private func callTool(arguments: [String: Any]) throws -> [String: Any] {
        var server = makeInitializedServer()
        let line = try jsonString([
            "jsonrpc": "2.0",
            "id": 2,
            "method": "tools/call",
            "params": [
                "name": "ocr_extract_text",
                "arguments": arguments
            ]
        ])

        let responseText = try XCTUnwrap(server.handleLine(line))
        return try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(responseText.utf8)) as? [String: Any]
        )
    }

    private func send(
        to server: inout OCRToolMCPServer,
        method: String,
        id: Any,
        params: [String: Any] = [:]
    ) throws -> [String: Any] {
        let line = try jsonString([
            "jsonrpc": "2.0",
            "id": id,
            "method": method,
            "params": params
        ])
        let responseText = try XCTUnwrap(server.handleLine(line))
        return try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(responseText.utf8)) as? [String: Any]
        )
    }

    private func sendModern(
        to server: inout OCRToolMCPServer,
        method: String,
        id: Any,
        protocolVersion: String = "2026-07-28",
        params: [String: Any] = [:]
    ) throws -> [String: Any] {
        var modernParams = params
        modernParams["_meta"] = [
            "io.modelcontextprotocol/protocolVersion": protocolVersion,
            "io.modelcontextprotocol/clientInfo": [
                "name": "modern-test",
                "version": "1.0"
            ],
            "io.modelcontextprotocol/clientCapabilities": [:]
        ]
        return try send(to: &server, method: method, id: id, params: modernParams)
    }

    private func makeInitializedServer() -> OCRToolMCPServer {
        var server = OCRToolMCPServer()
        _ = server.handleLine(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"test","version":"1.0.4"}}}"#)
        _ = server.handleLine(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
        return server
    }

    private func extractToolText(_ response: [String: Any]) throws -> String {
        let result = try XCTUnwrap(response["result"] as? [String: Any])
        XCTAssertEqual(result["isError"] as? Bool, false)
        let content = try XCTUnwrap(result["content"] as? [[String: Any]])
        return try XCTUnwrap(content.first?["text"] as? String)
    }

    private func extractToolErrorText(_ response: [String: Any]) throws -> String {
        let result = try XCTUnwrap(response["result"] as? [String: Any])
        XCTAssertEqual(result["isError"] as? Bool, true)
        let content = try XCTUnwrap(result["content"] as? [[String: Any]])
        return try XCTUnwrap(content.first?["text"] as? String)
    }

    private func withRemoteOptIns<T>(_ body: () throws -> T) rethrows -> T {
        try withEnvironment([
            "OCRTOOL_MCP_ALLOW_HTTP": "1",
            "OCRTOOL_MCP_ALLOW_PRIVATE_URLS": "1"
        ], body)
    }

    private func withEnvironment<T>(_ values: [String: String?], _ body: () throws -> T) rethrows -> T {
        let previous = Dictionary(uniqueKeysWithValues: values.keys.map { key in
            (key, getenv(key).map { String(cString: $0) })
        })

        for (key, value) in values {
            if let value {
                setenv(key, value, 1)
            } else {
                unsetenv(key)
            }
        }

        defer {
            for (key, value) in previous {
                if let value {
                    setenv(key, value, 1)
                } else {
                    unsetenv(key)
                }
            }
        }

        return try body()
    }

    private func makeTestImage(text: String) throws -> URL {
        let size = NSSize(width: 720, height: 240)
        let image = NSImage(size: size)
        image.lockFocus()

        NSColor.white.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = .center

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 120, weight: .bold),
            .foregroundColor: NSColor.black,
            .paragraphStyle: paragraphStyle
        ]

        let textRect = NSRect(x: 40, y: 60, width: size.width - 80, height: 140)
        (text as NSString).draw(in: textRect, withAttributes: attributes)
        image.unlockFocus()

        guard
            let tiffData = image.tiffRepresentation,
            let bitmap = NSBitmapImageRep(data: tiffData),
            let pngData = bitmap.representation(using: .png, properties: [:])
        else {
            XCTFail("Failed to generate PNG test image.")
            throw NSError(domain: "OCRToolMCPServerTests", code: 1)
        }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("png")
        try pngData.write(to: url)
        return url
    }

    private func normalized(_ text: String) -> String {
        text.uppercased().replacingOccurrences(of: " ", with: "")
    }

    private func jsonString(_ object: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object, options: [])
        return try XCTUnwrap(String(data: data, encoding: .utf8))
    }
}

private final class LocalHTTPServer {
    private let process: Process
    private let port: Int

    init(rootDirectory: URL) throws {
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        let script = """
import functools
import http.server
import pathlib
import sys
import time

root = pathlib.Path(sys.argv[1])
handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(root))

class TestHandler(handler.func):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(root), **kwargs)

    def do_GET(self):
        if self.path == "/status-404":
            self.send_response(404)
            self.send_header("Content-Type", "image/png")
            self.end_headers()
            self.wfile.write(b"not found")
            return
        if self.path == "/text-response":
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.end_headers()
            self.wfile.write(b"not an image")
            return
        if self.path == "/oversized":
            self.send_response(200)
            self.send_header("Content-Type", "image/png")
            self.send_header("Content-Length", str(50 * 1024 * 1024 + 1))
            self.end_headers()
            self.wfile.write(b"0" * 4096)
            self.wfile.flush()
            time.sleep(2)
            return
        super().do_GET()

    def log_message(self, format, *args):
        pass

server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), TestHandler)
print(server.server_address[1], flush=True)
server.serve_forever()
"""

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = ["-c", script, rootDirectory.path]
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        try process.run()

        self.process = process
        self.port = try LocalHTTPServer.readPort(from: stdoutPipe.fileHandleForReading)
    }

    func url(for pathComponent: String) -> URL {
        URL(string: "http://127.0.0.1:\(port)/\(pathComponent)")!
    }

    func stop() {
        guard process.isRunning else { return }
        process.terminate()
        process.waitUntilExit()
    }

    private static func readPort(from fileHandle: FileHandle) throws -> Int {
        var data = Data()
        let deadline = Date().addingTimeInterval(5)

        while Date() < deadline {
            if let chunk = try fileHandle.read(upToCount: 1), !chunk.isEmpty {
                if chunk == Data([0x0A]) {
                    break
                }
                data.append(chunk)
            } else {
                usleep(50_000)
            }
        }

        guard
            let string = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            let port = Int(string)
        else {
            throw NSError(domain: "LocalHTTPServer", code: 1)
        }

        return port
    }
}

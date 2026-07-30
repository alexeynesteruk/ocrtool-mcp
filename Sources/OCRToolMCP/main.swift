import Foundation
import OCRToolMCPCore

private func showHelpAndExit() -> Never {
    let helpText = """
    OCRToolMCP Help

    Transport:
      stdio with newline-delimited JSON-RPC 2.0 / MCP messages

    Lifecycle:
      Initialize-era 2024-11-05, 2025-06-18, and 2025-11-25:
        1. initialize
        2. notifications/initialized
        3. tools/list or tools/call

      Modern 2026-07-28:
        Send per-request _meta with protocolVersion and clientCapabilities.
        Use server/discover, tools/list, or tools/call directly.

    Tool:
      ocr_extract_text

    Example initialize request:
    {"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"example-client","version":"0.1.0"}}}

    Example tool call:
    {"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"ocr_extract_text","arguments":{"image_path":"./test.jpg","lang":"en","format":"markdown"}}}

    Example modern discovery request:
    {"jsonrpc":"2.0","id":3,"method":"server/discover","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientInfo":{"name":"example-client","version":"0.1.0"},"io.modelcontextprotocol/clientCapabilities":{}}}}

    Modern tool results keep text content for compatibility and also include structuredContent.
    """
    print(helpText)
    exit(0)
}

if CommandLine.arguments.contains("--help") {
    showHelpAndExit()
}

var server = OCRToolMCPServer()

while let line = readLine(strippingNewline: true) {
    if let response = server.handleLine(line) {
        fputs(response + "\n", stdout)
        fflush(stdout)
    }
}

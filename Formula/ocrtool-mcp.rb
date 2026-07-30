require "json"

class OcrtoolMcp < Formula
  desc "macOS native OCR MCP server powered by the Vision framework"
  homepage "https://github.com/alexeynesteruk/ocrtool-mcp"
  url "https://github.com/ihugang/ocrtool-mcp/releases/download/v1.0.6/ocrtool-mcp-v1.0.6-universal-macos.tar.gz"
  sha256 "acabe911d786ec6feefe7331da74673ef52747a8c7bf6f0222e60e1ca75735ea"
  license "MIT"

  depends_on :macos => :monterey

  def install
    bin.install "ocrtool-mcp-v1.0.6-universal" => "ocrtool-mcp"
  end

  test do
    input = <<~JSON
      {"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"homebrew-test","version":"1.0"}}}
      {"jsonrpc":"2.0","method":"notifications/initialized"}
      {"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}
    JSON
    responses = pipe_output("#{bin}/ocrtool-mcp", input, 0).lines.map { |line| JSON.parse(line) }
    tool_names = responses.last.fetch("result").fetch("tools").map { |tool| tool.fetch("name") }

    assert_equal 2, responses.length
    assert_includes tool_names, "ocr_extract_text"
  end
end

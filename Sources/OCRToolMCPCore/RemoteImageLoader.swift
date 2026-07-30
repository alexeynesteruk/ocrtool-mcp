import Darwin
import Foundation

struct OCRRuntimePolicy {
    static let maxImageBytes = 50 * 1024 * 1024
    static let downloadTimeout: TimeInterval = 30

    let allowHTTP: Bool
    let allowPrivateURLs: Bool

    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        allowHTTP = Self.isEnabled(environment["OCRTOOL_MCP_ALLOW_HTTP"])
        allowPrivateURLs = Self.isEnabled(environment["OCRTOOL_MCP_ALLOW_PRIVATE_URLS"])
    }

    func validateRemoteURL(_ url: URL) throws {
        guard !url.isFileURL else {
            throw OCRExecutionError.invalidArguments("Remote URL redirects cannot target local files.")
        }

        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
            throw OCRExecutionError.invalidArguments("Only HTTPS remote URLs are allowed.")
        }

        if scheme == "http" && !allowHTTP {
            throw OCRExecutionError.invalidArguments(
                "Only HTTPS remote URLs are allowed. Set OCRTOOL_MCP_ALLOW_HTTP=1 to explicitly permit HTTP."
            )
        }

        guard let host = url.host?.lowercased(), !host.isEmpty else {
            throw OCRExecutionError.invalidArguments("Remote URL must include a host.")
        }

        guard url.user == nil else {
            throw OCRExecutionError.invalidArguments("Remote URLs with embedded credentials are not allowed.")
        }

        guard !allowPrivateURLs else { return }

        if Self.isLocalHostName(host) || Self.isNonPublicIPAddress(host) {
            throw OCRExecutionError.invalidArguments(
                "Remote URL resolves to a private or local destination. Set OCRTOOL_MCP_ALLOW_PRIVATE_URLS=1 to explicitly permit it."
            )
        }

        let addresses = try Self.resolveAddresses(for: host)
        if addresses.contains(where: Self.isNonPublicIPAddress) {
            throw OCRExecutionError.invalidArguments(
                "Remote URL resolves to a private or local destination. Set OCRTOOL_MCP_ALLOW_PRIVATE_URLS=1 to explicitly permit it."
            )
        }
    }

    private static func isEnabled(_ value: String?) -> Bool {
        guard let value else { return false }
        return ["1", "true", "yes", "on"].contains(value.lowercased())
    }

    private static func isLocalHostName(_ host: String) -> Bool {
        let normalized = host.hasSuffix(".") ? String(host.dropLast()) : host
        return normalized == "localhost"
            || normalized.hasSuffix(".localhost")
            || normalized.hasSuffix(".local")
            || normalized.hasSuffix(".internal")
            || normalized.hasSuffix(".home")
            || normalized.hasSuffix(".lan")
    }

    private static func resolveAddresses(for hostName: String) throws -> [String] {
        let host = CFHostCreateWithName(nil, hostName as CFString).takeRetainedValue()
        var streamError = CFStreamError()
        guard CFHostStartInfoResolution(host, .addresses, &streamError) else {
            throw OCRExecutionError.invalidArguments("Could not verify that remote host '\(hostName)' is public.")
        }

        var resolved = DarwinBoolean(false)
        guard
            let values = CFHostGetAddressing(host, &resolved)?.takeUnretainedValue() as? [Data],
            resolved.boolValue
        else {
            throw OCRExecutionError.invalidArguments("Could not verify that remote host '\(hostName)' is public.")
        }

        return values.compactMap { data in
            data.withUnsafeBytes { rawBuffer -> String? in
                guard let address = rawBuffer.bindMemory(to: sockaddr.self).baseAddress else { return nil }
                var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let result = getnameinfo(
                    address,
                    socklen_t(data.count),
                    &hostBuffer,
                    socklen_t(hostBuffer.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                )
                guard result == 0 else { return nil }
                let bytes = hostBuffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
                return String(decoding: bytes, as: UTF8.self)
            }
        }
    }

    private static func isNonPublicIPAddress(_ address: String) -> Bool {
        if let octets = ipv4Octets(address) {
            return isNonPublicIPv4(octets)
        }

        var ipv6 = in6_addr()
        guard inet_pton(AF_INET6, address, &ipv6) == 1 else { return false }
        let bytes = withUnsafeBytes(of: &ipv6) { Array($0) }

        if bytes.prefix(10).allSatisfy({ $0 == 0 }), bytes[10] == 0xff, bytes[11] == 0xff {
            return isNonPublicIPv4(Array(bytes[12...15]))
        }

        let isUnspecified = bytes.allSatisfy { $0 == 0 }
        let isLoopback = bytes.dropLast().allSatisfy { $0 == 0 } && bytes.last == 1
        let isUniqueLocal = bytes[0] & 0xfe == 0xfc
        let isLinkLocal = bytes[0] == 0xfe && bytes[1] & 0xc0 == 0x80
        let isSiteLocal = bytes[0] == 0xfe && bytes[1] & 0xc0 == 0xc0
        let isMulticast = bytes[0] == 0xff

        return isUnspecified || isLoopback || isUniqueLocal || isLinkLocal || isSiteLocal || isMulticast
    }

    private static func ipv4Octets(_ address: String) -> [UInt8]? {
        let parts = address.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        let octets = parts.compactMap { UInt8($0) }
        return octets.count == 4 ? octets : nil
    }

    private static func isNonPublicIPv4(_ octets: [UInt8]) -> Bool {
        guard octets.count == 4 else { return true }
        let first = octets[0]
        let second = octets[1]

        return first == 0
            || first == 10
            || first == 127
            || (first == 100 && (64...127).contains(second))
            || (first == 169 && second == 254)
            || (first == 172 && (16...31).contains(second))
            || (first == 192 && second == 0 && octets[2] == 0)
            || (first == 192 && second == 168)
            || (first == 198 && (18...19).contains(second))
            || first >= 224
    }
}

final class BoundedImageDownloader: NSObject, URLSessionDataDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    private let policy: OCRRuntimePolicy
    private let completion = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var receivedData = Data()
    private var failure: OCRExecutionError?

    init(policy: OCRRuntimePolicy) {
        self.policy = policy
    }

    func download(from url: URL) throws -> Data {
        try policy.validateRemoteURL(url)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = OCRRuntimePolicy.downloadTimeout
        configuration.timeoutIntervalForResource = OCRRuntimePolicy.downloadTimeout
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData

        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        let task = session.dataTask(with: url)
        task.resume()

        let deadline = DispatchTime.now() + OCRRuntimePolicy.downloadTimeout + 1
        guard completion.wait(timeout: deadline) == .success else {
            task.cancel()
            session.invalidateAndCancel()
            throw OCRExecutionError.downloadFailed("Failed to download image from URL: request timed out.")
        }

        session.finishTasksAndInvalidate()
        return try result()
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let httpResponse = response as? HTTPURLResponse else {
            recordFailure(.downloadFailed("Remote URL did not return an HTTP response."))
            completionHandler(.cancel)
            return
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            recordFailure(.downloadFailed("Remote URL returned HTTP status \(httpResponse.statusCode)."))
            completionHandler(.cancel)
            return
        }

        guard let mimeType = httpResponse.mimeType?.lowercased(), mimeType.hasPrefix("image/") else {
            recordFailure(.downloadFailed("Remote URL must return an image MIME type."))
            completionHandler(.cancel)
            return
        }

        if response.expectedContentLength > Int64(OCRRuntimePolicy.maxImageBytes) {
            recordFailure(.downloadFailed("Remote image exceeds the maximum allowed size of 50 MB."))
            completionHandler(.cancel)
            return
        }

        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        defer { lock.unlock() }

        guard failure == nil else { return }
        guard data.count <= OCRRuntimePolicy.maxImageBytes - receivedData.count else {
            failure = .downloadFailed("Remote image exceeds the maximum allowed size of 50 MB.")
            dataTask.cancel()
            return
        }

        receivedData.append(data)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let redirectURL = request.url else {
            recordFailure(.downloadFailed("Redirect destination is not allowed: missing URL."))
            completionHandler(nil)
            return
        }

        do {
            try policy.validateRemoteURL(redirectURL)
            completionHandler(request)
        } catch let error as OCRExecutionError {
            recordFailure(.downloadFailed("Redirect destination is not allowed: \(error.message)"))
            completionHandler(nil)
        } catch {
            recordFailure(.downloadFailed("Redirect destination is not allowed."))
            completionHandler(nil)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            lock.lock()
            if failure == nil {
                failure = .downloadFailed("Failed to download image from URL: \(error.localizedDescription)")
            }
            lock.unlock()
        }
        completion.signal()
    }

    private func recordFailure(_ error: OCRExecutionError) {
        lock.lock()
        if failure == nil {
            failure = error
        }
        lock.unlock()
    }

    private func result() throws -> Data {
        lock.lock()
        defer { lock.unlock() }

        if let failure {
            throw failure
        }
        return receivedData
    }

}

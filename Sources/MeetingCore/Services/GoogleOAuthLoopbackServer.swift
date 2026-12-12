import CryptoKit
import Foundation
import Network
import Security

public struct PKCEPair: Sendable {
    public let codeVerifier: String
    public let codeChallenge: String

    public static func generate() -> PKCEPair {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let verifier = base64URLEncode(Data(bytes))
        let digest = SHA256.hash(data: Data(verifier.utf8))
        let challenge = base64URLEncode(Data(digest))
        return PKCEPair(codeVerifier: verifier, codeChallenge: challenge)
    }

    public static func randomState() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64URLEncode(Data(bytes))
    }

    public static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

public struct OAuthCallbackResult: Sendable {
    public let code: String?
    public let state: String?
    public let error: String?
    public let errorDescription: String?

    public static func parse(requestLinePath: String) -> OAuthCallbackResult {
        guard let components = URLComponents(string: "http://127.0.0.1\(requestLinePath)") else {
            return OAuthCallbackResult(code: nil, state: nil, error: nil, errorDescription: nil)
        }
        let items = components.queryItems ?? []
        let map = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        return OAuthCallbackResult(
            code: map["code"].flatMap { $0.isEmpty ? nil : $0 },
            state: map["state"].flatMap { $0.isEmpty ? nil : $0 },
            error: map["error"].flatMap { $0.isEmpty ? nil : $0 },
            errorDescription: map["error_description"].flatMap { $0.isEmpty ? nil : $0 }
        )
    }
}

public final class GoogleOAuthLoopbackServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.meetinglivetranslator.oauth.loopback")
    private let lock = NSLock()
    private var listener: NWListener?
    private var readyContinuation: CheckedContinuation<UInt16, Error>?
    private var callbackContinuation: CheckedContinuation<OAuthCallbackResult, Error>?
    private var timeoutWorkItem: DispatchWorkItem?
    private var isStopped = false

    public private(set) var port: UInt16 = 0

    public var redirectURI: String {
        "http://127.0.0.1:\(port)/callback"
    }

    public init() {}

    public func start() async throws -> UInt16 {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)

        let nwListener = try NWListener(using: params)
        self.listener = nwListener

        return try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            readyContinuation = continuation
            lock.unlock()

            nwListener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    let boundPort = nwListener.port?.rawValue ?? 0
                    self.port = boundPort
                    self.lock.lock()
                    let cont = self.readyContinuation
                    self.readyContinuation = nil
                    self.lock.unlock()
                    if boundPort > 0 {
                        cont?.resume(returning: boundPort)
                    } else {
                        cont?.resume(throwing: GoogleDriveError.invalidResponse)
                    }
                case let .failed(err):
                    self.lock.lock()
                    let cont = self.readyContinuation
                    self.readyContinuation = nil
                    self.lock.unlock()
                    cont?.resume(throwing: err)
                    self.finishCallback(with: .failure(err))
                case .cancelled:
                    self.lock.lock()
                    let cont = self.readyContinuation
                    self.readyContinuation = nil
                    self.lock.unlock()
                    cont?.resume(throwing: GoogleDriveError.cancelled)
                default:
                    break
                }
            }

            nwListener.newConnectionHandler = { [weak self] connection in
                self?.handleIncomingConnection(connection)
            }

            nwListener.start(queue: queue)
        }
    }

    public func waitForCallback(timeoutSeconds: TimeInterval = 180) async throws -> OAuthCallbackResult {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            if isStopped {
                lock.unlock()
                continuation.resume(throwing: GoogleDriveError.cancelled)
                return
            }
            callbackContinuation = continuation
            let work = DispatchWorkItem { [weak self] in
                self?.finishCallback(with: .failure(GoogleDriveError.timedOut))
            }
            timeoutWorkItem = work
            lock.unlock()

            queue.asyncAfter(deadline: .now() + timeoutSeconds, execute: work)
        }
    }

    public func stop() {
        finishCallback(with: .failure(GoogleDriveError.cancelled))
    }

    private func handleIncomingConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, error in
            guard let self else {
                connection.cancel()
                return
            }
            if let error {
                connection.cancel()
                let _ = error
                return
            }
            guard let data, let requestText = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }

            let firstLine = requestText.components(separatedBy: "\r\n").first ?? ""
            let parts = firstLine.split(separator: " ")
            let path = parts.count >= 2 ? String(parts[1]) : "/"

            // Ignore browser favicon requests without resolving OAuth wait
            if path.hasPrefix("/favicon.ico") {
                let emptyResp = "HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(emptyResp.utf8), completion: .contentProcessed { _ in
                    connection.cancel()
                })
                return
            }

            let parsed = OAuthCallbackResult.parse(requestLinePath: path)
            let isSuccess = parsed.code != nil && parsed.error == nil
            let html = Self.makeResultHTML(success: isSuccess, errorText: parsed.errorDescription ?? parsed.error)
            let bodyData = Data(html.utf8)
            let header = """
            HTTP/1.1 200 OK\r
            Content-Type: text/html; charset=utf-8\r
            Content-Length: \(bodyData.count)\r
            Connection: close\r
            \r\n
            """
            var responseData = Data(header.utf8)
            responseData.append(bodyData)

            connection.send(content: responseData, completion: .contentProcessed { [weak self] _ in
                connection.cancel()
                self?.finishCallback(with: .success(parsed))
            })
        }
    }

    private func finishCallback(with result: Result<OAuthCallbackResult, Error>) {
        lock.lock()
        isStopped = true
        let cont = callbackContinuation
        callbackContinuation = nil
        let work = timeoutWorkItem
        timeoutWorkItem = nil
        let activeListener = listener
        listener = nil
        lock.unlock()

        work?.cancel()
        activeListener?.cancel()
        cont?.resume(with: result)
    }

    private static func makeResultHTML(success: Bool, errorText: String?) -> String {
        let title = success ? "Google Drive Connected" : "Google Drive Authorization Failed"
        let heading = success
            ? "Đã kết nối Google Drive thành công"
            : "Xác thực Google Drive không thành công"
        let detail = success
            ? "Bạn có thể đóng tab trình duyệt này và quay lại Meeting Live Translator."
            : "Lỗi: \((errorText ?? "Cancelled").replacingOccurrences(of: "<", with: "&lt;"))"
        let accent = success ? "#10b981" : "#ef4444"
        return """
        <!DOCTYPE html>
        <html lang="vi">
        <head><meta charset="utf-8"><title>\(title)</title></head>
        <body style="font-family:-apple-system,BlinkMacSystemFont,Segoe UI,sans-serif;background:#0f1218;color:#e5e7eb;display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0;">
          <div style="background:#161b24;border:1px solid \(accent);border-radius:12px;padding:28px 34px;max-width:460px;text-align:center;">
            <h2 style="margin:0 0 10px 0;color:\(accent);">\(heading)</h2>
            <p style="margin:0;color:#cbd5e1;line-height:1.5;">\(detail)</p>
          </div>
        </body>
        </html>
        """
    }
}

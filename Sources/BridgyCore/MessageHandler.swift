import Foundation

/// Speaks the message protocol the EasyInvoice web page expects from a local signing tool.
public final class MessageHandler {
    private let token: TokenSigning
    private let chooser: CertificateChoosing
    private let approver: SignApproving
    private let history: HistoryRecording
    private let now: () -> Date
    /// Far above any real batch; keeps one request from flooding the dialog and the history.
    static let maxDigestsPerRequest = 1000

    public init(token: TokenSigning, chooser: CertificateChoosing, approver: SignApproving,
                history: HistoryRecording, now: @escaping () -> Date = Date.init) {
        self.token = token
        self.chooser = chooser
        self.approver = approver
        self.history = history
        self.now = now
    }

    /// What is known about the request so far, for the history entry.
    private struct Trace {
        var kind: HistoryEntry.Kind
        var certificate: TokenCertificate?
        var digests: [Data] = []
    }

    /// Returns the JSON reply, or nil for a request that gets no reply.
    /// `origin` is the web page that sent the message; it is shown to the user and recorded.
    /// `isConnected` says whether that page is still there; nothing is shown or signed for one that left.
    public func handle(_ message: String, origin: String, isConnected: () -> Bool = { true }) -> String? {
        if message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        guard message.contains("type"), message.contains("nonce") else {
            return failure(nonce: "", result: "invalid_argument", message: "Khong co gia tri.")
        }
        // Every backslash is deleted before parsing (callers escape "/" in base64).
        let cleaned = message.replacingOccurrences(of: "\\", with: "")
        guard let request = (try? JSONSerialization.jsonObject(with: Data(cleaned.utf8))) as? [String: Any],
              let type = request["type"] as? String,
              let nonce = request["nonce"], nonce is String || nonce is NSNumber else {
            return failure(nonce: "", result: "invalid_argument", message: "Khong co gia tri.")
        }

        let isCertificateRequest = type.contains("CERT")
        if !isCertificateRequest {
            guard let hashtype = (request["hashtype"] as? String)?.lowercased(),
                  hashtype == "xml" || hashtype == "xmlwithcert" else { return nil }
        }
        var trace = Trace(kind: isCertificateRequest ? .certificate : .sign)
        var result = "ok"
        var message: String?
        defer {
            history.record(HistoryEntry(
                date: now(), kind: trace.kind, origin: origin,
                certificateSerial: trace.certificate?.serialHex, certificateSubject: trace.certificate?.subject,
                digests: trace.digests.map { $0.map { String(format: "%02x", $0) }.joined() },
                result: result, message: message))
        }
        do {
            return isCertificateRequest
                ? try selectCertificate(nonce: nonce, trace: &trace)
                : try sign(request: request, nonce: nonce, origin: origin, isConnected: isConnected, trace: &trace)
        } catch SigningError.userCancelled {
            (result, message) = ("user_cancelled", "Huy ky so.")
        } catch SigningError.technical(let reason) {
            (result, message) = ("technical_error", reason)
        } catch {
            (result, message) = ("technical_error", "Loi ky so:\(error.localizedDescription)")
        }
        return failure(nonce: nonce, result: result, message: message ?? "")
    }

    /// The reply for a request that arrives while another one is still being handled.
    public static func busyReply(to message: String) -> String? {
        if message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        let cleaned = message.replacingOccurrences(of: "\\", with: "")
        let request = (try? JSONSerialization.jsonObject(with: Data(cleaned.utf8))) as? [String: Any]
        let nonce = request?["nonce"]
        return json(["api": 1, "nonce": (nonce is String || nonce is NSNumber) ? nonce! : "", "result": "technical_error",
                     "message": "Loi ky so:Bridgy dang xu ly mot yeu cau khac. Hay thu lai sau."])
    }

    private func selectCertificate(nonce: Any, trace: inout Trace) throws -> String {
        let certificates = try token.certificates()
        guard !certificates.isEmpty else {
            throw SigningError.technical("Khong tim thay chung thu con han tren USB.")
        }
        let chosen = try chooser.choose(from: certificates)
        trace.certificate = chosen
        return success(nonce: nonce, fields: ["cert": chosen.der.base64EncodedString(), "serial": chosen.serialHex])
    }

    private func sign(request: [String: Any], nonce: Any, origin: String, isConnected: () -> Bool,
                      trace: inout Trace) throws -> String {
        guard let certText = request["cert"] as? String,
              let certDER = Self.decodeBase64(certText),
              let requested = TokenCertificate(der: certDER) else {
            throw SigningError.technical("Loi ky so:Chung thu trong yeu cau khong hop le.")
        }
        trace.certificate = requested
        // Match the whole certificate, not just its serial: the reply vouches for these exact bytes.
        guard let certificate = try token.certificates().first(where: { $0.der == requested.der }) else {
            throw SigningError.technical("Loi ky so:Khong tim thay chung thu nay tren USB (co the da het han).")
        }

        // Validate everything and get the user's consent before the token is touched,
        // so a bad entry or a refusal signs nothing.
        let isBatch = request["hash"] is [Any]
        let values = (request["hash"] as? [Any]) ?? [request["hash"] as Any]
        guard !values.isEmpty else { throw SigningError.technical("Loi ky so:Yeu cau khong co ma bam nao.") }
        guard values.count <= Self.maxDigestsPerRequest else {
            throw SigningError.technical("Loi ky so:Qua nhieu tai lieu trong mot yeu cau (\(values.count)).")
        }
        let digests = try values.map { try digest(from: $0) }
        let inputs = try digests.map { try digestInfo(for: $0) }
        // Only digests that passed validation reach the history.
        trace.digests = digests
        let gone = SigningError.technical("Loi ky so:Trang web da dong ket noi truoc khi ky.")
        guard isConnected() else { throw gone }
        try approver.approve(SignApprovalRequest(origin: origin, certificate: certificate, digests: digests))
        // The page may have been closed or reloaded while the confirmation was open.
        guard isConnected() else { throw gone }
        let signatures = try inputs.map { try signOne($0, certificate) }
        let signature: Any = isBatch ? signatures : signatures[0]
        return success(nonce: nonce, fields: ["signature": signature, "cert": certText, "serial": certificate.serialHex])
    }

    private func digest(from value: Any) throws -> Data {
        guard let text = value as? String, let digest = Self.decodeBase64(text) else {
            throw SigningError.technical("Loi ky so:Ma bam khong phai base64.")
        }
        return digest
    }

    private func digestInfo(for digest: Data) throws -> Data {
        guard let algorithm = HashAlgorithm(digestLength: digest.count) else {
            throw SigningError.technical("Loi ky so:Do dai ma bam khong ho tro (\(digest.count) byte).")
        }
        return algorithm.digestInfoPrefix + digest
    }

    private func signOne(_ digestInfo: Data, _ certificate: TokenCertificate) throws -> String {
        do {
            return try token.sign(digestInfo: digestInfo, certificate: certificate).base64EncodedString()
        } catch SigningError.technical(let reason) {
            throw SigningError.technical(reason.hasPrefix("Loi ky so:") ? reason : "Loi ky so:\(reason)")
        }
    }

    private func success(nonce: Any, fields: [String: Any]) -> String {
        var reply: [String: Any] = ["api": 1, "nonce": nonce, "result": "ok"]
        reply.merge(fields) { _, new in new }
        return Self.json(reply)
    }

    private func failure(nonce: Any, result: String, message: String) -> String {
        Self.json(["api": 1, "nonce": nonce, "result": result, "message": message])
    }

    /// Strict base64, except that whitespace anywhere is ignored (as .NET's decoder does).
    private static func decodeBase64(_ text: String) -> Data? {
        Data(base64Encoded: text.components(separatedBy: .whitespacesAndNewlines).joined())
    }

    private static func json(_ object: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes])) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}

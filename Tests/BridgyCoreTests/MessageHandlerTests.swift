import BridgyCore
import CryptoKit
import XCTest

final class MessageHandlerTests: XCTestCase {
    private var token: SoftToken!
    private var handler: MessageHandler!
    private var approver: RecordingApprover!
    private var history: MemoryHistory!
    private let origin = "https://demo.easyinvoice.vn"
    private let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        token = SoftToken()
        approver = RecordingApprover()
        history = MemoryHistory()
        handler = makeHandler(chooser: FirstChooser())
    }

    private func makeHandler(chooser: CertificateChoosing) -> MessageHandler {
        MessageHandler(token: token, chooser: chooser, approver: approver, history: history, now: { [fixedNow] in fixedNow })
    }

    private func reply(_ message: String, file: StaticString = #filePath, line: UInt = #line) -> [String: Any] {
        guard let text = handler.handle(message, origin: origin),
              let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
            XCTFail("no JSON reply", file: file, line: line)
            return [:]
        }
        return object
    }

    private func request(_ fields: [String: Any]) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: fields), as: UTF8.self)
    }

    private func signRequest(hash: Any, cert: String = Fixtures.certA, hashtype: String = "xml") -> String {
        request(["type": "SIGN", "nonce": "n2", "hashtype": hashtype, "cert": cert, "hash": hash])
    }

    private func sha256(_ text: String) -> Data { Data(SHA256.hash(data: Data(text.utf8))) }
    private func sha1(_ text: String) -> Data { Data(Insecure.SHA1.hash(data: Data(text.utf8))) }

    private func verify(_ signatureBase64: Any?, digest: Data, _ algorithm: SecKeyAlgorithm) -> Bool {
        guard let text = signatureBase64 as? String, let signature = Data(base64Encoded: text) else { return false }
        return SecKeyVerifySignature(Fixtures.publicKey(Fixtures.certA), algorithm, digest as CFData, signature as CFData, nil)
    }

    func testEmptyMessageReturnsNil() {
        XCTAssertNil(handler.handle("", origin: origin))
        XCTAssertNil(handler.handle("  \n", origin: origin))
    }

    func testMissingNonceIsInvalidArgument() {
        let r = reply(#"{"type":"SIGN"}"#)
        XCTAssertEqual(r["result"] as? String, "invalid_argument")
        XCTAssertEqual(r["message"] as? String, "Khong co gia tri.")
        XCTAssertEqual(r["api"] as? Int, 1)
    }

    func testCertRequestReturnsCertAndSerial() {
        let r = reply(#"{"type":"SERIAL_CERT","nonce":"n1"}"#)
        XCTAssertEqual(r["result"] as? String, "ok")
        XCTAssertEqual(r["nonce"] as? String, "n1")
        XCTAssertEqual(r["api"] as? Int, 1)
        XCTAssertEqual(Data(base64Encoded: r["cert"] as? String ?? ""), Data(base64Encoded: Fixtures.certA))
        let serial = r["serial"] as? String ?? ""
        XCTAssertTrue(serial.hasSuffix("C0FFEE01"), serial)
        XCTAssertEqual(serial, serial.uppercased())
    }

    func testCertRequestUserCancelled() {
        handler = makeHandler(chooser: CancellingChooser())
        let r = reply(#"{"type":"CERT","nonce":"n1"}"#)
        XCTAssertEqual(r["result"] as? String, "user_cancelled")
        XCTAssertEqual(r["message"] as? String, "Huy ky so.")
        XCTAssertEqual(r["nonce"] as? String, "n1")
    }

    func testCertRequestNoValidCertificates() {
        token.available = []
        let r = reply(#"{"type":"CERT","nonce":"n1"}"#)
        XCTAssertEqual(r["result"] as? String, "technical_error")
        XCTAssertEqual(r["message"] as? String, "Khong tim thay chung thu con han tren USB.")
    }

    func testSignSingleSha256Hash() {
        let digest = sha256("invoice-1")
        let r = reply(signRequest(hash: digest.base64EncodedString()))
        XCTAssertEqual(r["result"] as? String, "ok")
        XCTAssertEqual(r["nonce"] as? String, "n2")
        XCTAssertEqual(r["cert"] as? String, Fixtures.certA)
        XCTAssertTrue((r["serial"] as? String ?? "").hasSuffix("C0FFEE01"))
        XCTAssertTrue(verify(r["signature"], digest: digest, .rsaSignatureDigestPKCS1v15SHA256))
    }

    func testSignArrayPreservesOrder() {
        let digests = ["a", "b", "c"].map(sha1)
        let r = reply(signRequest(hash: digests.map { $0.base64EncodedString() }, hashtype: "XmlWithCert"))
        XCTAssertEqual(r["result"] as? String, "ok")
        let signatures = r["signature"] as? [String] ?? []
        XCTAssertEqual(signatures.count, 3)
        for (signature, digest) in zip(signatures, digests) {
            XCTAssertTrue(verify(signature, digest: digest, .rsaSignatureDigestPKCS1v15SHA1))
        }
    }

    func testBackslashesAreStripped() {
        // 0xFF bytes encode to '/' characters, which some JSON encoders escape as "\/".
        let digest = Data(repeating: 0xFF, count: 32)
        let escaped = digest.base64EncodedString().replacingOccurrences(of: "/", with: "\\/")
        XCTAssertTrue(escaped.contains("\\/"))
        let message = "{\"type\":\"SIGN\",\"nonce\":\"n2\",\"hashtype\":\"xml\",\"cert\":\"\(Fixtures.certA.replacingOccurrences(of: "/", with: "\\/"))\",\"hash\":\"\(escaped)\"}"
        let r = reply(message)
        XCTAssertEqual(r["result"] as? String, "ok")
        XCTAssertTrue(verify(r["signature"], digest: digest, .rsaSignatureDigestPKCS1v15SHA256))
    }

    func testUnknownCertificateIsTechnicalError() {
        let r = reply(signRequest(hash: sha256("x").base64EncodedString(), cert: Fixtures.certB))
        XCTAssertEqual(r["result"] as? String, "technical_error")
        XCTAssertNil(r["signature"])
        XCTAssertEqual(token.signCallCount, 0)
    }

    func testOddDigestLengthIsTechnicalError() {
        let r = reply(signRequest(hash: Data(repeating: 1, count: 16).base64EncodedString()))
        XCTAssertEqual(r["result"] as? String, "technical_error")
        XCTAssertEqual(token.signCallCount, 0)
    }

    func testNonBase64HashIsTechnicalError() {
        let r = reply(signRequest(hash: "not base64 !!"))
        XCTAssertEqual(r["result"] as? String, "technical_error")
        XCTAssertEqual(token.signCallCount, 0)
    }

    func testFailureMidArrayFailsWholeRequest() {
        token.failOnCall = 2
        let r = reply(signRequest(hash: ["a", "b", "c"].map { sha256($0).base64EncodedString() }))
        XCTAssertEqual(r["result"] as? String, "technical_error")
        XCTAssertNil(r["signature"])
        XCTAssertTrue((r["message"] as? String ?? "").hasPrefix("Loi ky so:"))
    }

    func testUserCancelDuringSignIsUserCancelled() {
        token.failOnCall = 1
        token.failure = .userCancelled
        let r = reply(signRequest(hash: sha256("x").base64EncodedString()))
        XCTAssertEqual(r["result"] as? String, "user_cancelled")
        XCTAssertEqual(r["message"] as? String, "Huy ky so.")
    }

    func testOtherHashtypeReturnsNil() {
        XCTAssertNil(handler.handle(signRequest(hash: sha256("x").base64EncodedString(), hashtype: "pdf"), origin: origin))
    }

    func testMalformedJSONIsInvalidArgument() {
        let r = reply("type nonce {{{")
        XCTAssertEqual(r["result"] as? String, "invalid_argument")
    }

    // MARK: Confirmation before signing

    func testApproverSeesOriginCertificateAndDigests() {
        let digests = ["a", "b"].map(sha256)
        _ = reply(signRequest(hash: digests.map { $0.base64EncodedString() }))
        XCTAssertEqual(approver.requests.count, 1)
        XCTAssertEqual(approver.requests.first?.origin, origin)
        XCTAssertEqual(approver.requests.first?.certificate, Fixtures.certificate(Fixtures.certA))
        XCTAssertEqual(approver.requests.first?.digests, digests)
    }

    func testDeclinedApprovalSignsNothing() {
        approver.decline = true
        let r = reply(signRequest(hash: ["a", "b"].map { sha256($0).base64EncodedString() }))
        XCTAssertEqual(r["result"] as? String, "user_cancelled")
        XCTAssertNil(r["signature"])
        XCTAssertEqual(token.signCallCount, 0)
    }

    func testInvalidRequestNeverAsksForApproval() {
        _ = reply(signRequest(hash: "not base64 !!"))
        _ = reply(signRequest(hash: sha256("x").base64EncodedString(), cert: Fixtures.certB))
        XCTAssertTrue(approver.requests.isEmpty)
    }

    // MARK: History

    func testSuccessfulSignIsRecorded() {
        let digests = ["a", "b"].map(sha256)
        _ = reply(signRequest(hash: digests.map { $0.base64EncodedString() }))
        XCTAssertEqual(history.entries.count, 1)
        let entry = history.entries[0]
        XCTAssertEqual(entry.kind, .sign)
        XCTAssertEqual(entry.date, fixedNow)
        XCTAssertEqual(entry.origin, origin)
        XCTAssertEqual(entry.result, "ok")
        XCTAssertTrue(entry.certificateSerial?.hasSuffix("C0FFEE01") ?? false)
        XCTAssertEqual(entry.certificateSubject, "Bridgy Test a")
        XCTAssertEqual(entry.digests, digests.map { $0.map { String(format: "%02x", $0) }.joined() })
    }

    func testDeclinedSignIsRecorded() {
        approver.decline = true
        _ = reply(signRequest(hash: sha256("x").base64EncodedString()))
        XCTAssertEqual(history.entries.map(\.result), ["user_cancelled"])
        XCTAssertEqual(history.entries.first?.digests.count, 1)
    }

    func testFailedSignIsRecordedWithMessage() {
        token.failOnCall = 1
        _ = reply(signRequest(hash: sha256("x").base64EncodedString()))
        XCTAssertEqual(history.entries.map(\.result), ["technical_error"])
        XCTAssertEqual(history.entries.first?.message, "Loi ky so:token removed")
    }

    func testRejectedCertificateRequestIsRecorded() {
        _ = reply(signRequest(hash: sha256("x").base64EncodedString(), cert: Fixtures.certB))
        XCTAssertEqual(history.entries.map(\.result), ["technical_error"])
        XCTAssertTrue(history.entries.first?.certificateSerial?.hasSuffix("C0FFEE02") ?? false)
    }

    func testCertificateRequestIsRecorded() {
        _ = reply(#"{"type":"CERT","nonce":"n1"}"#)
        XCTAssertEqual(history.entries.count, 1)
        XCTAssertEqual(history.entries[0].kind, .certificate)
        XCTAssertEqual(history.entries[0].result, "ok")
        XCTAssertEqual(history.entries[0].origin, origin)
        XCTAssertTrue(history.entries[0].digests.isEmpty)
    }

    // MARK: Requests whose page has gone away

    func testRequestFromClosedConnectionIsNotShownOrSigned() {
        let text = handler.handle(signRequest(hash: sha256("x").base64EncodedString()), origin: origin, isConnected: { false })
        XCTAssertNotNil(text)
        XCTAssertTrue(approver.requests.isEmpty)
        XCTAssertEqual(token.signCallCount, 0)
        XCTAssertEqual(history.entries.map(\.result), ["technical_error"])
    }

    func testConnectionClosedWhileConfirmingSignsNothing() {
        var connected = true
        approver.onApprove = { connected = false }
        let text = handler.handle(signRequest(hash: sha256("x").base64EncodedString()), origin: origin, isConnected: { connected })
        XCTAssertNotNil(text)
        XCTAssertEqual(approver.requests.count, 1)
        XCTAssertEqual(token.signCallCount, 0)
        XCTAssertEqual(history.entries.map(\.result), ["technical_error"])
    }

    func testBusyReplyEchoesNonce() throws {
        let text = try XCTUnwrap(MessageHandler.busyReply(to: signRequest(hash: sha256("x").base64EncodedString())))
        let r = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        XCTAssertEqual(r["nonce"] as? String, "n2")
        XCTAssertEqual(r["result"] as? String, "technical_error")
        XCTAssertNil(MessageHandler.busyReply(to: "   "))
    }

    // MARK: Hardening

    func testCertificateWithSameSerialButDifferentContentIsRejected() {
        let r = reply(signRequest(hash: sha256("x").base64EncodedString(), cert: Fixtures.certSameSerialAsA))
        XCTAssertEqual(r["result"] as? String, "technical_error")
        XCTAssertTrue(approver.requests.isEmpty)
        XCTAssertEqual(token.signCallCount, 0)
    }

    func testEmptyHashArrayIsRejectedWithoutAsking() {
        let r = reply(signRequest(hash: [String]()))
        XCTAssertEqual(r["result"] as? String, "technical_error")
        XCTAssertTrue(approver.requests.isEmpty)
    }

    func testTooManyHashesAreRejectedWithoutAsking() {
        let one = sha256("x").base64EncodedString()
        let r = reply(signRequest(hash: [String](repeating: one, count: 1001)))
        XCTAssertEqual(r["result"] as? String, "technical_error")
        XCTAssertTrue(approver.requests.isEmpty)
        XCTAssertEqual(history.entries.first?.digests.count, 0)
    }

    func testInvalidDigestsAreNotWrittenToHistory() {
        _ = reply(signRequest(hash: Data(repeating: 1, count: 5000).base64EncodedString()))
        XCTAssertEqual(history.entries.count, 1)
        XCTAssertEqual(history.entries.first?.digests, [])
    }

    func testNumericNonceIsEchoedAsANumber() {
        let r = reply(#"{"type":"CERT","nonce":42}"#)
        XCTAssertEqual(r["result"] as? String, "ok")
        XCTAssertEqual(r["nonce"] as? Int, 42)
        XCTAssertNil(r["nonce"] as? String)
    }

    func testBase64WithEmbeddedWhitespaceIsAccepted() {
        let digest = sha256("invoice-1")
        var text = digest.base64EncodedString()
        // Spaces only: escaped whitespace ("\n") loses its backslash before parsing.
        text.insert(contentsOf: "   ", at: text.index(text.startIndex, offsetBy: 10))
        let r = reply(request(["type": "SIGN", "nonce": "n2", "hashtype": "xml", "cert": Fixtures.certA, "hash": text]))
        XCTAssertEqual(r["result"] as? String, "ok")
        XCTAssertTrue(verify(r["signature"], digest: digest, .rsaSignatureDigestPKCS1v15SHA256))
    }
}

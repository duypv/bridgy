import BridgyCore
@testable import BridgyToken
import CBridgyShim
import XCTest

/// A scripted stand-in for the vendor driver, so the PIN rules can be tested without hardware.
final class FakeDriver {
    var present = true
    var flags: CK_ULONG = 0
    var flagsAfterWrongPIN: CK_ULONG?
    var correctPIN = "1234"
    var loginCalls = 0
    var loggedIn = false
    var signCalls = 0
    var failSignOnCall: Int?
    var openSessions = 0
    var findClass: CK_ULONG = 0
    var findDone = false
    /// Sessions opened before the last re-insertion are dead, as on real hardware.
    var firstLiveSession = 1
    var slotCount = 1

    func reinsert() {
        firstLiveSession = openSessions + 1
        loggedIn = false
    }
    let certificate = Data(base64Encoded: "MIIDOjCCAiKgAwIBAgIFAMD/7gEwDQYJKoZIhvcNAQELBQAwNDEWMBQGA1UEAwwNQnJpZGd5IFRlc3QgYTENMAsGA1UECgwEVGVzdDELMAkGA1UEBhMCVk4wHhcNMjYxMTI3MDMzNTA2WhcNMzYxMTI0MDMzNTA2WjA0MRYwFAYDVQQDDA1CcmlkZ3kgVGVzdCBhMQ0wCwYDVQQKDARUZXN0MQswCQYDVQQGEwJWTjCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBAM9Xta97EvVGlwWUhahIcTJa7CbUJK43yN926QiVhurt0MCwD3rOtplcb5Mf3LHlRlTrgfIZ6+5tOZO6nc63sBOl3GJVgLVbrFJGxP9kVnUQpFcAblMVIgSmlTSpsjngLEM6vmpH3O+0W8LF7DfhDHLZ3HRAk9uOaprf3/VLQQlvY245MOyvTzsVKDK0dNvkp4BSi58xwNdleeKL5mo2MOMRtKLjussEppoN8gewdjH0OzBL7XPv8JhvlGmH1CAfPvgcSKnh7ZSaliwJ6MoOnFzu52dc3AxoX6X/jHMIwgvx7kZpGGLCSB2PWMXAQTjuFe53nlSjzEnjpNu9r0PkvoECAwEAAaNTMFEwHQYDVR0OBBYEFL5gGqX99u+wGpiiCAhcXul6zLVQMB8GA1UdIwQYMBaAFL5gGqX99u+wGpiiCAhcXul6zLVQMA8GA1UdEwEB/wQFMAMBAf8wDQYJKoZIhvcNAQELBQADggEBAAcl6Na0drGoYlYTc0w5Rd3xN6mEwQj343ziSLClvbt1g8SuZLiFeSgg3ITp0ysZXred4tTD5l9Y845zp6DmBIqXmLgeKC6slDuAPEROhRLPeqRH5wrXkLGKzooY3EOHphL1BOOMjOBiSdWOgda+hjYJ/H+UsGZPEzHs3EJ9frbkvyPFacoVBwKuR/1h3Vlx6wN8K5KWWYykdzPc9waH6SHUE47ANNCwzOl11hmNyHTt5xNzBQTVqlia7sPDXpbFYJQ7SgQbfdbI7o+z9osd9fNTu3KeeC8k493sHt8PHHdkTsYbXJPylv06dRd8Oi4D9qVc71vJUeQ9k/bRviOYutk=")!
}

nonisolated(unsafe) private var driver = FakeDriver()

private func makeFake() -> bridgy_p11 {
    var p11 = bridgy_p11()
    p11.C_Initialize = { _ in 0 }
    p11.C_Finalize = { _ in 0 }
    p11.C_GetSlotList = { _, slots, count in
        guard driver.present else { count?.pointee = 0; return 0 }
        if let slots {
            guard Int(count?.pointee ?? 0) >= driver.slotCount else { return 0x150 }   // CKR_BUFFER_TOO_SMALL
            for index in 0..<driver.slotCount { slots[index] = CK_SLOT_ID(index + 1) }
        }
        count?.pointee = CK_ULONG(driver.slotCount)
        return 0
    }
    p11.C_GetTokenInfo = { _, info in
        guard driver.present, let info else { return 0xE0 }
        info.pointee = CK_TOKEN_INFO()
        withUnsafeMutableBytes(of: &info.pointee.label) { $0.copyBytes(from: Array("Fake Token".utf8)) }
        info.pointee.flags = driver.flags
        return 0
    }
    p11.C_OpenSession = { _, _, _, _, handle in
        driver.openSessions += 1
        handle?.pointee = CK_SESSION_HANDLE(driver.openSessions)
        return 0
    }
    p11.C_CloseSession = { _ in driver.loggedIn = false; return 0 }
    p11.C_Login = { _, _, pin, length in
        driver.loginCalls += 1
        let typed = String(decoding: UnsafeBufferPointer(start: pin, count: Int(length)), as: UTF8.self)
        if typed == driver.correctPIN { driver.loggedIn = true; return 0 }
        if let flags = driver.flagsAfterWrongPIN { driver.flags = flags }
        return CK_RV(CKR_PIN_INCORRECT)
    }
    p11.C_Logout = { _ in driver.loggedIn = false; return 0 }
    p11.C_FindObjectsInit = { session, template, _ in
        guard Int(session) >= driver.firstLiveSession else { return 0xB3 }   // CKR_SESSION_HANDLE_INVALID
        driver.findClass = template!.pointee.pValue!.load(as: CK_ULONG.self)
        driver.findDone = false
        return 0
    }
    p11.C_FindObjects = { _, objects, _, count in
        let visible = driver.findClass == CKO_CERTIFICATE || (driver.findClass == CKO_PRIVATE_KEY && driver.loggedIn)
        if visible, !driver.findDone {
            objects?.pointee = driver.findClass
            count?.pointee = 1
        } else {
            count?.pointee = 0
        }
        driver.findDone = true
        return 0
    }
    p11.C_FindObjectsFinal = { _ in 0 }
    p11.C_GetAttributeValue = { _, _, attribute, _ in
        guard let attribute else { return 5 }
        let value = attribute.pointee.type == CKA_VALUE ? driver.certificate : Data([0x01])
        if let buffer = attribute.pointee.pValue { value.copyBytes(to: buffer.assumingMemoryBound(to: UInt8.self), count: value.count) }
        attribute.pointee.ulValueLen = CK_ULONG(value.count)
        return 0
    }
    p11.C_SignInit = { _, _, _ in driver.present ? 0 : 0x32 }
    p11.C_Sign = { _, _, _, signature, length in
        driver.signCalls += 1
        if driver.signCalls == driver.failSignOnCall { return 0x30 }
        signature?.pointee = 0xAB
        length?.pointee = 1
        return 0
    }
    return p11
}

final class ScriptedPIN: PINProviding {
    var pins: [String] = ["1234"]
    var requests: [PINRequest] = []
    var cancel = false

    func requestPIN(_ request: PINRequest) throws -> String {
        requests.append(request)
        if cancel { throw SigningError.userCancelled }
        return pins.isEmpty ? "1234" : pins.removeFirst()
    }
}

final class PKCS11TokenTests: XCTestCase {
    private var pin: ScriptedPIN!
    private var token: PKCS11Token!
    private var certificate: TokenCertificate!
    private let digestInfo = HashAlgorithm.sha256.digestInfoPrefix + Data(repeating: 1, count: 32)

    override func setUpWithError() throws {
        driver = FakeDriver()
        pin = ScriptedPIN()
        token = try PKCS11Token(p11: makeFake(), pinProvider: pin)
        certificate = try XCTUnwrap(try token.certificates().first)
    }

    private func technical(_ body: @autoclosure () throws -> Data, file: StaticString = #filePath, line: UInt = #line) -> String {
        do {
            _ = try body()
            XCTFail("expected an error", file: file, line: line)
        } catch SigningError.technical(let reason) {
            return reason
        } catch {
            XCTFail("unexpected \(error)", file: file, line: line)
        }
        return ""
    }

    func testListingCertificatesNeverAsksForThePIN() throws {
        XCTAssertEqual(try token.certificates().count, 1)
        XCTAssertTrue(pin.requests.isEmpty)
        XCTAssertEqual(driver.loginCalls, 0)
    }

    func testSignsAfterOneLoginAndStaysLoggedIn() throws {
        XCTAssertEqual(try token.sign(digestInfo: digestInfo, certificate: certificate), Data([0xAB]))
        XCTAssertEqual(try token.sign(digestInfo: digestInfo, certificate: certificate), Data([0xAB]))
        XCTAssertEqual(pin.requests.count, 1)
        XCTAssertEqual(driver.loginCalls, 1)
    }

    func testLockedTokenIsNeverSentAPIN() {
        driver.flags = CK_ULONG(CKF_USER_PIN_LOCKED)
        let reason = technical(try token.sign(digestInfo: digestInfo, certificate: certificate))
        XCTAssertTrue(reason.contains("khoa"), reason)
        XCTAssertTrue(pin.requests.isEmpty)
        XCTAssertEqual(driver.loginCalls, 0)
    }

    func testWrongPINIsTriedExactlyOnce() {
        pin.pins = ["0000"]
        XCTAssertEqual(technical(try token.sign(digestInfo: digestInfo, certificate: certificate)), "Sai ma PIN.")
        XCTAssertEqual(driver.loginCalls, 1)
        XCTAssertEqual(pin.requests.count, 1)
        XCTAssertEqual(driver.signCalls, 0)
    }

    func testWrongPINReportsWhenOneTryIsLeft() {
        pin.pins = ["0000"]
        driver.flagsAfterWrongPIN = CK_ULONG(CKF_USER_PIN_COUNT_LOW | CKF_USER_PIN_FINAL_TRY)
        let reason = technical(try token.sign(digestInfo: digestInfo, certificate: certificate))
        XCTAssertEqual(reason, "Sai ma PIN. Chi con 1 lan thu, nhap sai nua se khoa USB.")
    }

    func testWrongPINReportsWhenTokenIsNowLocked() {
        pin.pins = ["0000"]
        driver.flagsAfterWrongPIN = CK_ULONG(CKF_USER_PIN_LOCKED)
        let reason = technical(try token.sign(digestInfo: digestInfo, certificate: certificate))
        XCTAssertEqual(reason, "Sai ma PIN. USB da bi khoa, lien he Viettel-CA de mo khoa.")
    }

    func testWrongPINReportsWhenFewTriesAreLeft() {
        pin.pins = ["0000"]
        driver.flagsAfterWrongPIN = CK_ULONG(CKF_USER_PIN_COUNT_LOW)
        XCTAssertEqual(technical(try token.sign(digestInfo: digestInfo, certificate: certificate)),
                       "Sai ma PIN. So lan thu con lai rat it.")
    }

    func testPromptIsToldAboutLowAndFinalTries() throws {
        driver.flags = CK_ULONG(CKF_USER_PIN_COUNT_LOW | CKF_USER_PIN_FINAL_TRY)
        _ = try token.sign(digestInfo: digestInfo, certificate: certificate)
        XCTAssertEqual(pin.requests.first?.finalTry, true)
        XCTAssertEqual(pin.requests.first?.countLow, true)
        XCTAssertEqual(pin.requests.first?.tokenLabel, "Fake Token")
    }

    func testCancellingThePINPromptSendsNothingToTheToken() {
        pin.cancel = true
        XCTAssertThrowsError(try token.sign(digestInfo: digestInfo, certificate: certificate)) {
            XCTAssertEqual($0 as? SigningError, .userCancelled)
        }
        XCTAssertEqual(driver.loginCalls, 0)
    }

    func testAfterAWrongPINTheNextSignatureAsksAgain() throws {
        pin.pins = ["0000", "1234"]
        _ = technical(try token.sign(digestInfo: digestInfo, certificate: certificate))
        XCTAssertEqual(try token.sign(digestInfo: digestInfo, certificate: certificate), Data([0xAB]))
        XCTAssertEqual(driver.loginCalls, 2)
        XCTAssertEqual(pin.requests.count, 2)
    }

    func testRemovingTheTokenForgetsTheLogin() throws {
        _ = try token.sign(digestInfo: digestInfo, certificate: certificate)
        driver.present = false
        XCTAssertFalse(token.isTokenPresent)
        XCTAssertTrue(technical(try token.sign(digestInfo: digestInfo, certificate: certificate)).contains("Chua cam USB"))
        driver.present = true
        _ = try token.sign(digestInfo: digestInfo, certificate: certificate)
        XCTAssertEqual(pin.requests.count, 2)
        XCTAssertEqual(driver.loginCalls, 2)
    }

    func testForgetPINLogsOut() throws {
        _ = try token.sign(digestInfo: digestInfo, certificate: certificate)
        token.forgetPIN()
        XCTAssertFalse(driver.loggedIn)
        _ = try token.sign(digestInfo: digestInfo, certificate: certificate)
        XCTAssertEqual(pin.requests.count, 2)
    }

    func testFailedSignatureDropsTheSession() throws {
        driver.failSignOnCall = 2
        _ = try token.sign(digestInfo: digestInfo, certificate: certificate)
        _ = technical(try token.sign(digestInfo: digestInfo, certificate: certificate))
        XCTAssertFalse(driver.loggedIn)
        _ = try token.sign(digestInfo: digestInfo, certificate: certificate)
        XCTAssertEqual(pin.requests.count, 2)
    }

    func testReinsertedTokenIsPickedUpWithoutASpuriousError() throws {
        _ = try token.sign(digestInfo: digestInfo, certificate: certificate)
        driver.reinsert()   // removed and put back before anything noticed
        XCTAssertEqual(try token.sign(digestInfo: digestInfo, certificate: certificate), Data([0xAB]))
        XCTAssertEqual(pin.requests.count, 2)
        XCTAssertEqual(driver.loginCalls, 2)
    }

    func testListingCertificatesSurvivesReinsertion() throws {
        driver.reinsert()
        XCTAssertEqual(try token.certificates().count, 1)
    }

    func testManySlotsStillFindTheToken() throws {
        driver.slotCount = 12
        XCTAssertTrue(token.isTokenPresent)
        XCTAssertEqual(try token.certificates().count, 1)
    }
}

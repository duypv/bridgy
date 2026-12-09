import BridgyCore
import CBridgyShim
import Foundation

public struct PINRequest {
    public let tokenLabel: String
    /// True when few tries are left before the token locks.
    public let countLow: Bool
    /// True when one more wrong PIN will lock the token.
    public let finalTry: Bool
}

public protocol PINProviding {
    /// Throws `SigningError.userCancelled` when the user dismisses the prompt.
    func requestPIN(_ request: PINRequest) throws -> String
}

/// The Viettel-CA USB token, reached through the vendor's PKCS#11 driver.
///
/// The PIN is never stored: it is handed to the token once and the token's
/// logged-in session carries the authorisation until logout or removal.
public final class PKCS11Token: TokenSigning {
    private var p11: bridgy_p11
    private let pinProvider: PINProviding
    private let queue = DispatchQueue(label: "vn.hanphuc.bridgy.token")
    private var slot: CK_SLOT_ID = 0
    private var session: CK_SESSION_HANDLE?
    private var loggedIn = false
    /// CKA_ID of each certificate read in the current session, by serial.
    private var keyIDs: [String: Data] = [:]

    public convenience init(driverPath: String, pinProvider: PINProviding) throws {
        var p11 = bridgy_p11()
        var err: UnsafePointer<CChar>?
        guard bridgy_p11_load(driverPath, &p11, &err) == 0 else {
            throw SigningError.technical("Khong nap duoc driver Viettel-CA: \(err.map { String(cString: $0) } ?? "?")")
        }
        try self.init(p11: p11, pinProvider: pinProvider)
    }

    /// Uses an already-resolved driver; tests pass a scripted one.
    init(p11: bridgy_p11, pinProvider: PINProviding) throws {
        self.p11 = p11
        self.pinProvider = pinProvider
        let rv = p11.C_Initialize(nil)
        guard rv == CKR_OK else { throw SigningError.technical("Driver Viettel-CA khong khoi tao duoc (\(Self.code(rv))).") }
    }

    public var isTokenPresent: Bool {
        queue.sync {
            if currentSlot() == nil {
                reset()
                return false
            }
            return true
        }
    }

    /// Logs out of the token, so the next signature asks for the PIN again.
    public func forgetPIN() {
        queue.sync { reset() }
    }

    public func certificates() throws -> [TokenCertificate] {
        try queue.sync {
            try retryingOnDeadSession { try readCertificates() }.filter { $0.notAfter > Date() }
        }
    }

    public func sign(digestInfo: Data, certificate: TokenCertificate) throws -> Data {
        try queue.sync {
            do {
                return try retryingOnDeadSession { try signLocked(digestInfo: digestInfo, certificate: certificate) }
            } catch SigningError.userCancelled {
                throw SigningError.userCancelled
            } catch {
                // Whatever went wrong, do not reuse a session in an unknown state.
                reset()
                throw error
            }
        }
    }

    // MARK: - Everything below runs on `queue`

    /// The session died under us: the token was removed and put back before the next poll noticed.
    private struct DeadSession: Error {}

    /// Runs `body`; if it finds the session dead, opens a new one and runs it once more.
    /// The retry never reuses a PIN: a dead session is detected before login is attempted.
    private func retryingOnDeadSession<T>(_ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch is DeadSession {
            reset()
            do { return try body() } catch is DeadSession {
                throw SigningError.technical("Khong doc duoc USB. Hay rut ra va cam lai.")
            }
        }
    }

    private static let deadSessionCodes: Set<CK_RV> = [0x30, 0x32, 0xB0, 0xB3, 0xE0]
        // DEVICE_ERROR, DEVICE_REMOVED, SESSION_CLOSED, SESSION_HANDLE_INVALID, TOKEN_NOT_PRESENT

    private func signLocked(digestInfo: Data, certificate: TokenCertificate) throws -> Data {
        let session = try openSession()
        // Always re-read: this also proves the session is alive before any PIN is asked for.
        _ = try readCertificates()
        guard let keyID = keyIDs[certificate.serialHex] else {
            throw SigningError.technical("Khong tim thay chung thu nay tren USB.")
        }
        try login(session)
        guard let key = try findObjects(session, class: CKO_PRIVATE_KEY, id: keyID).first else {
            throw SigningError.technical("USB khong co khoa rieng cho chung thu nay.")
        }
        var mechanism = CK_MECHANISM(mechanism: CKM_RSA_PKCS, pParameter: nil, ulParameterLen: 0)
        var rv = p11.C_SignInit(session, &mechanism, key)
        guard rv == CKR_OK else { throw SigningError.technical("USB tu choi ky (\(Self.code(rv))).") }
        var signature = [UInt8](repeating: 0, count: 1024)
        var length = CK_ULONG(signature.count)
        rv = digestInfo.withUnsafeBytes {
            p11.C_Sign(session, $0.bindMemory(to: UInt8.self).baseAddress, CK_ULONG(digestInfo.count), &signature, &length)
        }
        guard rv == CKR_OK else { throw SigningError.technical("USB ky that bai (\(Self.code(rv))).") }
        return Data(signature.prefix(Int(length)))
    }

    private func login(_ session: CK_SESSION_HANDLE) throws {
        if loggedIn { return }
        var info = CK_TOKEN_INFO()
        let infoRV = p11.C_GetTokenInfo(slot, &info)
        guard infoRV == CKR_OK else { throw SigningError.technical("Khong doc duoc USB (\(Self.code(infoRV))).") }
        if info.flags & CKF_USER_PIN_LOCKED != 0 {
            throw SigningError.technical("USB da bi khoa PIN. Lien he Viettel-CA de mo khoa.")
        }
        let label = withUnsafeBytes(of: info.label) {
            // PKCS#11 pads the label with spaces; some drivers pad with NULs instead.
            String(decoding: $0, as: UTF8.self).trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\0")))
        }
        // Exactly one C_Login per PIN the user types: a wrong PIN is reported, never retried.
        var pin = Array(try pinProvider.requestPIN(
            PINRequest(tokenLabel: label, countLow: info.flags & CKF_USER_PIN_COUNT_LOW != 0,
                       finalTry: info.flags & CKF_USER_PIN_FINAL_TRY != 0)).utf8)
        let rv = p11.C_Login(session, CKU_USER, pin, CK_ULONG(pin.count))
        // Best effort: wipe our copy. (The dialog's own string is outside our control.)
        pin.withUnsafeMutableBytes { _ = memset_s($0.baseAddress, $0.count, 0, $0.count) }
        switch rv {
        case CKR_OK, CKR_USER_ALREADY_LOGGED_IN: loggedIn = true
        case CKR_PIN_INCORRECT: throw SigningError.technical(wrongPINMessage())
        case CKR_PIN_LOCKED: throw SigningError.technical("USB da bi khoa PIN. Lien he Viettel-CA de mo khoa.")
        default: throw SigningError.technical("Dang nhap USB that bai (\(Self.code(rv))).")
        }
    }

    /// Says how close the token now is to locking, so the user knows before trying again.
    private func wrongPINMessage() -> String {
        var info = CK_TOKEN_INFO()
        guard p11.C_GetTokenInfo(slot, &info) == CKR_OK else { return "Sai ma PIN." }
        if info.flags & CKF_USER_PIN_LOCKED != 0 { return "Sai ma PIN. USB da bi khoa, lien he Viettel-CA de mo khoa." }
        if info.flags & CKF_USER_PIN_FINAL_TRY != 0 { return "Sai ma PIN. Chi con 1 lan thu, nhap sai nua se khoa USB." }
        if info.flags & CKF_USER_PIN_COUNT_LOW != 0 { return "Sai ma PIN. So lan thu con lai rat it." }
        return "Sai ma PIN."
    }

    private func readCertificates() throws -> [TokenCertificate] {
        let session = try openSession()
        var result: [TokenCertificate] = []
        for object in try findObjects(session, class: CKO_CERTIFICATE, id: nil) {
            guard let der = attribute(session, object, CKA_VALUE), let certificate = TokenCertificate(der: der) else { continue }
            if let id = attribute(session, object, CKA_ID) { keyIDs[certificate.serialHex] = id }
            result.append(certificate)
        }
        return result
    }

    /// The first slot that has a token in it.
    private func currentSlot() -> CK_SLOT_ID? {
        var count: CK_ULONG = 0
        guard p11.C_GetSlotList(1, nil, &count) == CKR_OK, count > 0, count < 1024 else { return nil }
        var slots = [CK_SLOT_ID](repeating: 0, count: Int(count))
        guard p11.C_GetSlotList(1, &slots, &count) == CKR_OK, count > 0 else { return nil }
        return slots[0]
    }

    private func openSession() throws -> CK_SESSION_HANDLE {
        guard let present = currentSlot() else {
            reset()
            throw SigningError.technical("Chua cam USB ky so Viettel-CA.")
        }
        if let session, present == slot { return session }
        reset()
        var handle: CK_SESSION_HANDLE = 0
        let rv = p11.C_OpenSession(present, CKF_SERIAL_SESSION, nil, nil, &handle)
        guard rv == CKR_OK else { throw SigningError.technical("Khong mo duoc USB (\(Self.code(rv))).") }
        slot = present
        session = handle
        return handle
    }

    private func reset() {
        if let session {
            if loggedIn { _ = p11.C_Logout(session) }
            _ = p11.C_CloseSession(session)
        }
        session = nil
        loggedIn = false
        keyIDs = [:]
    }

    private func findObjects(_ session: CK_SESSION_HANDLE, class objectClass: CK_ULONG, id: Data?) throws -> [CK_OBJECT_HANDLE] {
        var cls = objectClass
        var idBytes = id.map { [UInt8]($0) } ?? []
        return try withUnsafeMutablePointer(to: &cls) { clsPointer in
            try idBytes.withUnsafeMutableBytes { idPointer in
                var template = [CK_ATTRIBUTE(type: CKA_CLASS, pValue: clsPointer,
                                             ulValueLen: CK_ULONG(MemoryLayout<CK_ULONG>.size))]
                if id != nil {
                    template.append(CK_ATTRIBUTE(type: CKA_ID, pValue: idPointer.baseAddress,
                                                 ulValueLen: CK_ULONG(idPointer.count)))
                }
                let rv = p11.C_FindObjectsInit(session, &template, CK_ULONG(template.count))
                if Self.deadSessionCodes.contains(rv) { throw DeadSession() }
                guard rv == CKR_OK else { throw SigningError.technical("Khong doc duoc USB (\(Self.code(rv))).") }
                defer { _ = p11.C_FindObjectsFinal(session) }
                var handles = [CK_OBJECT_HANDLE](repeating: 0, count: 64)
                var found: CK_ULONG = 0
                let findRV = p11.C_FindObjects(session, &handles, CK_ULONG(handles.count), &found)
                guard findRV == CKR_OK else { throw SigningError.technical("Khong doc duoc USB (\(Self.code(findRV))).") }
                return Array(handles.prefix(Int(found)))
            }
        }
    }

    private func attribute(_ session: CK_SESSION_HANDLE, _ object: CK_OBJECT_HANDLE, _ type: CK_ULONG) -> Data? {
        var attr = CK_ATTRIBUTE(type: type, pValue: nil, ulValueLen: 0)
        guard p11.C_GetAttributeValue(session, object, &attr, 1) == CKR_OK, attr.ulValueLen > 0,
              attr.ulValueLen < 1 << 20 else { return nil }
        var data = Data(count: Int(attr.ulValueLen))
        let rv: CK_RV = data.withUnsafeMutableBytes {
            attr.pValue = $0.baseAddress
            return p11.C_GetAttributeValue(session, object, &attr, 1)
        }
        return rv == CKR_OK ? data.prefix(Int(attr.ulValueLen)) : nil
    }

    private static func code(_ rv: CK_RV) -> String { "ma loi 0x" + String(rv, radix: 16) }
}

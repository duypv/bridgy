import BridgyCore
import BridgyToken
import Foundation

/// The token as the rest of the app sees it: present once Viettel's driver is installed.
final class TokenBox: TokenSigning {
    private let pinProvider: PINProviding
    private let integrity: DriverIntegrity
    private let lock = NSLock()
    private var token: PKCS11Token?

    init(pinProvider: PINProviding, integrity: DriverIntegrity) {
        self.pinProvider = pinProvider
        self.integrity = integrity
    }

    var isDriverInstalled: Bool { FileManager.default.fileExists(atPath: DriverInstaller.installedDriverURL.path) }

    var isDriverLoaded: Bool { current() != nil }

    /// Loads the installed driver if it is not loaded yet. Throws when it is missing or unusable.
    func loadDriver() throws {
        lock.lock()
        defer { lock.unlock() }
        if token != nil { return }
        let url = DriverInstaller.installedDriverURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw SigningError.technical("Chua cai driver Viettel-CA cho Bridgy.")
        }
        // The driver sees the PIN: refuse a file that is not the one the user accepted.
        guard integrity.isUnchanged(url) else {
            throw SigningError.technical("Tep driver Viettel-CA da bi thay doi ke tu luc cai. Hay cai lai driver tu tep .dmg cua Viettel-CA.")
        }
        token = try PKCS11Token(driverPath: url.path, pinProvider: pinProvider)
    }

    var isTokenPresent: Bool { current()?.isTokenPresent ?? false }

    func forgetPIN() { current()?.forgetPIN() }

    func certificates() throws -> [TokenCertificate] { try loaded().certificates() }

    func sign(digestInfo: Data, certificate: TokenCertificate) throws -> Data {
        try loaded().sign(digestInfo: digestInfo, certificate: certificate)
    }

    private func current() -> PKCS11Token? {
        lock.lock()
        defer { lock.unlock() }
        return token
    }

    private func loaded() throws -> PKCS11Token {
        try loadDriver()
        guard let token = current() else { throw SigningError.technical("Chua cai driver Viettel-CA cho Bridgy.") }
        return token
    }
}

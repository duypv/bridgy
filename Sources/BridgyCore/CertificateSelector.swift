import Foundation

public struct CertificatePick {
    public let certificate: TokenCertificate
    public let makeDefault: Bool

    public init(certificate: TokenCertificate, makeDefault: Bool) {
        self.certificate = certificate
        self.makeDefault = makeDefault
    }
}

public protocol CertificatePrompting {
    /// Shows the list; throws `SigningError.userCancelled` when dismissed.
    func pick(from certificates: [TokenCertificate], currentDefault: String?) throws -> CertificatePick
}

/// Picks the certificate to sign with, remembering the user's default.
public final class CertificateSelector: CertificateChoosing {
    private static let key = "defaultCertificateSerial"
    private let defaults: UserDefaults
    private let prompt: CertificatePrompting

    public init(defaults: UserDefaults, prompt: CertificatePrompting) {
        self.defaults = defaults
        self.prompt = prompt
    }

    /// Serial of the default certificate, if the user set one.
    public var defaultSerial: String? {
        get { defaults.string(forKey: Self.key) }
        set { defaults.set(newValue, forKey: Self.key) }
    }

    /// Uses the default when it is on the token, a lone certificate without asking, otherwise asks.
    public func choose(from certificates: [TokenCertificate]) throws -> TokenCertificate {
        if let serial = defaultSerial, let match = certificates.first(where: { $0.serialHex == serial }) {
            return match
        }
        if certificates.count == 1 { return certificates[0] }
        return try chooseInteractively(from: certificates)
    }

    /// Always asks. The answer replaces the default: set when ticked, cleared when not.
    public func chooseInteractively(from certificates: [TokenCertificate]) throws -> TokenCertificate {
        let pick = try prompt.pick(from: certificates, currentDefault: defaultSerial)
        defaultSerial = pick.makeDefault ? pick.certificate.serialHex : nil
        return pick.certificate
    }
}

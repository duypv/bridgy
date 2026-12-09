import Foundation
import Security

public struct TokenCertificate: Sendable, Equatable {
    public let der: Data
    /// Upper-case hex of the serial number, as encoded in the certificate.
    public let serialHex: String
    public let subject: String
    public let notAfter: Date

    public init?(der: Data) {
        guard let certificate = SecCertificateCreateWithData(nil, der as CFData),
              let serial = SecCertificateCopySerialNumberData(certificate, nil) as Data?,
              let values = SecCertificateCopyValues(certificate, [kSecOIDX509V1ValidityNotAfter] as CFArray, nil)
                as? [CFString: Any],
              let entry = values[kSecOIDX509V1ValidityNotAfter] as? [CFString: Any],
              let seconds = entry[kSecPropertyKeyValue] as? Double else { return nil }
        self.der = der
        self.serialHex = serial.map { String(format: "%02X", $0) }.joined()
        self.subject = SecCertificateCopySubjectSummary(certificate) as String? ?? ""
        self.notAfter = Date(timeIntervalSinceReferenceDate: seconds)
    }
}

public enum SigningError: Error, Equatable {
    case userCancelled
    /// The message is shown to the user and sent to the web page; never put a PIN in it.
    case technical(String)
}

/// The signing device. Implemented by the USB token; tests use a software key.
public protocol TokenSigning {
    /// Certificates on the device that are still valid.
    func certificates() throws -> [TokenCertificate]
    /// RSA PKCS#1 v1.5 signature over an already-built DigestInfo.
    func sign(digestInfo: Data, certificate: TokenCertificate) throws -> Data
}

public protocol CertificateChoosing {
    /// Throws `SigningError.userCancelled` when the user dismisses the choice.
    func choose(from certificates: [TokenCertificate]) throws -> TokenCertificate
}

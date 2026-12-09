import Foundation

/// The digest algorithms EasyInvoice sends. The protocol does not name the
/// algorithm; it is inferred from the digest's length.
public enum HashAlgorithm: Sendable, Equatable {
    case sha1, sha256, sha512

    public init?(digestLength: Int) {
        switch digestLength {
        case 20: self = .sha1
        case 32: self = .sha256
        case 64: self = .sha512
        default: return nil
        }
    }

    /// DER prefix of the PKCS#1 v1.5 DigestInfo; the digest is appended to it.
    public var digestInfoPrefix: Data {
        switch self {
        case .sha1:
            return Data([0x30, 0x21, 0x30, 0x09, 0x06, 0x05, 0x2B, 0x0E, 0x03, 0x02, 0x1A, 0x05, 0x00, 0x04, 0x14])
        case .sha256:
            return Data([0x30, 0x31, 0x30, 0x0D, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01,
                         0x05, 0x00, 0x04, 0x20])
        case .sha512:
            return Data([0x30, 0x51, 0x30, 0x0D, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x03,
                         0x05, 0x00, 0x04, 0x40])
        }
    }
}

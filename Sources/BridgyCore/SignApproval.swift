import Foundation

/// What the user is asked to confirm before anything is signed.
public struct SignApprovalRequest: Equatable {
    public let origin: String
    public let certificate: TokenCertificate
    public let digests: [Data]

    public init(origin: String, certificate: TokenCertificate, digests: [Data]) {
        self.origin = origin
        self.certificate = certificate
        self.digests = digests
    }
}

public protocol SignApproving {
    /// Returns when the user agrees; throws `SigningError.userCancelled` when they decline.
    func approve(_ request: SignApprovalRequest) throws
}

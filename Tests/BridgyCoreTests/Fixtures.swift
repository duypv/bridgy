import BridgyCore
import Foundation
import Security

// Throwaway self-signed RSA-2048 certificates generated for these tests only.
enum Fixtures {
    static let certA = "MIIDOjCCAiKgAwIBAgIFAMD/7gEwDQYJKoZIhvcNAQELBQAwNDEWMBQGA1UEAwwNQnJpZGd5IFRlc3QgYTENMAsGA1UECgwEVGVzdDELMAkGA1UEBhMCVk4wHhcNMjYxMTI3MDMzNTA2WhcNMzYxMTI0MDMzNTA2WjA0MRYwFAYDVQQDDA1CcmlkZ3kgVGVzdCBhMQ0wCwYDVQQKDARUZXN0MQswCQYDVQQGEwJWTjCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBAM9Xta97EvVGlwWUhahIcTJa7CbUJK43yN926QiVhurt0MCwD3rOtplcb5Mf3LHlRlTrgfIZ6+5tOZO6nc63sBOl3GJVgLVbrFJGxP9kVnUQpFcAblMVIgSmlTSpsjngLEM6vmpH3O+0W8LF7DfhDHLZ3HRAk9uOaprf3/VLQQlvY245MOyvTzsVKDK0dNvkp4BSi58xwNdleeKL5mo2MOMRtKLjussEppoN8gewdjH0OzBL7XPv8JhvlGmH1CAfPvgcSKnh7ZSaliwJ6MoOnFzu52dc3AxoX6X/jHMIwgvx7kZpGGLCSB2PWMXAQTjuFe53nlSjzEnjpNu9r0PkvoECAwEAAaNTMFEwHQYDVR0OBBYEFL5gGqX99u+wGpiiCAhcXul6zLVQMB8GA1UdIwQYMBaAFL5gGqX99u+wGpiiCAhcXul6zLVQMA8GA1UdEwEB/wQFMAMBAf8wDQYJKoZIhvcNAQELBQADggEBAAcl6Na0drGoYlYTc0w5Rd3xN6mEwQj343ziSLClvbt1g8SuZLiFeSgg3ITp0ysZXred4tTD5l9Y845zp6DmBIqXmLgeKC6slDuAPEROhRLPeqRH5wrXkLGKzooY3EOHphL1BOOMjOBiSdWOgda+hjYJ/H+UsGZPEzHs3EJ9frbkvyPFacoVBwKuR/1h3Vlx6wN8K5KWWYykdzPc9waH6SHUE47ANNCwzOl11hmNyHTt5xNzBQTVqlia7sPDXpbFYJQ7SgQbfdbI7o+z9osd9fNTu3KeeC8k493sHt8PHHdkTsYbXJPylv06dRd8Oi4D9qVc71vJUeQ9k/bRviOYutk="
    static let keyA = "MIIEowIBAAKCAQEAz1e1r3sS9UaXBZSFqEhxMlrsJtQkrjfI33bpCJWG6u3QwLAPes62mVxvkx/cseVGVOuB8hnr7m05k7qdzrewE6XcYlWAtVusUkbE/2RWdRCkVwBuUxUiBKaVNKmyOeAsQzq+akfc77RbwsXsN+EMctncdECT245qmt/f9UtBCW9jbjkw7K9POxUoMrR02+SngFKLnzHA12V54ovmajYw4xG0ouO6ywSmmg3yB7B2MfQ7MEvtc+/wmG+UaYfUIB8++BxIqeHtlJqWLAnoyg6cXO7nZ1zcDGhfpf+McwjCC/HuRmkYYsJIHY9YxcBBOO4V7neeVKPMSeOk272vQ+S+gQIDAQABAoIBACE5xu2V5VXUuAK26CwtX6ZYF5upRy971P6qSXGMtJAVB+y4yeI+Gdi9jUugQXdobDrTeoFXUg1lB2L69qrXmKmtXIGNfhCR3i1ZFdxvMcOUpSEj+onpywe/wg0sXFkV6UHkufrCBU+MMWAm41GZCKum6cLfTlJSoharZXIjWwqtuuwNkyrt/7aPWbb4cO1nr5eU0sPD4xP9qeynrUnLhKqodtooYW/zrikzj5UG4FhQBrQCAziANj04GZh/A2QRvvxvSZDxMbgUizfg5TlyqEQxo2vUADJfjxqgau4cjmbm77SFDdhGa8as+pkCvi32VLkVYWHwqORKH6IuatQS4iECgYEA8mVNAuOxz8ACoPkpIowPxcmdA7mLGhTX1EFvBo4/CCWPPe7ulS/PfmNuYW5Zf1YfrsT/qKMzVPxITtnNxIuBSM8x9ecSKxDH5N25gnK5xy/dwNuw7VCXwDykYy8CQY82hcLMIhJd2ss3FX8hvKA+9lbp5HuxLn9YkDQp0qtyuPUCgYEA2vrFrysjKwcQYFxygknFc5lyiUvrB+DPg4silHOp+PVaQTTH3ZcuxIqhfu+rXtGuQMEVyD1rkB5EEI2EoXiCACZTJDJWydhzfu8la/zyaHxXUKHRw5QWZoNBYcHR1iimYY5FfbdmbLW7o2qQ4w/SsjSVUexmI8n7dRRw4ade590CgYAovm5bdfqFeTj35enMLM7Z6DHEVoPTNn2w5+7Jo09lBys0tdzUptyx2fTL28ifZtKchfCTYBtYxa9B0cqMpwZsPqefNeAP7RosljiAfNhNavZTXJo4ybs4TPk00soGSxRXF49Iit3L0SzJKD17f1QWBDX8ee4marFwS9Rb3QXDoQKBgGlkRHyYMGbnEXSvSdV3F/cZJUz7IvU5t+ZBsrTsLiRKQdQcSQ1XVAT4C94CD+Kk3E8CHy+uj/Re/LdSxUDJtRfJWj6Tk7211XCEPOiKZ0jufz+pgkG1JkrUZUVdeVavXdSaGsv01vD/Tn3KLk16MhfewvcY5dfXwJSK8AFLApxpAoGBAItvshEWbAYzuJL6fKepBPbJeofOx7hBjFnKA5y5RxAlbk/13bFdU8GEfxo+rqJlRHjDhwrzO9MUl+6AWUq/htIvSxono89ToBTUowd55XJEOWp1aNybuh9qBKOSSA7jwiuVhuaV/tbId7J/yaA5AqpBogNXMLxl6UoOKft5FCv0"
    /// Same serial number as certA, different key: an impostor.
    static let certSameSerialAsA = "MIIDOjCCAiKgAwIBAgIFAMD/7gEwDQYJKoZIhvcNAQELBQAwNDEWMBQGA1UEAwwNQnJpZGd5IFRlc3QgYzENMAsGA1UECgwEVGVzdDELMAkGA1UEBhMCVk4wHhcNMjYxMTI3MDQwODI4WhcNMzYxMTI0MDQwODI4WjA0MRYwFAYDVQQDDA1CcmlkZ3kgVGVzdCBjMQ0wCwYDVQQKDARUZXN0MQswCQYDVQQGEwJWTjCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBAJGrYHv2Frbv8hI0tT9CwAflB0/fwyylNLGYNb4herXMB1y/uKHbACSGAKr2lfBRIF1iZ3ncEetkI5uM7hTgAKbPPwbnTxoASbYzcyKohOZdmGlNpQUl1c2L3cAM3gxTGCDQpLutASDA+Npcr393oNTgXxXrAWNnQa6WrMgapKyt+RRAz/oihbSAaFWAZVVlrrnFNOZJKxC1eGWAtiMVS/j/ifAjqcMojKNDTOpcXzfGqfd3c3OU1JDJwD3FWNJtdOkUbCuglNVe494xnJV1ePUrMyPdlkeqbBdIpwZ9wqs9p8FbPfu6j+yzVBZOhV8P5nxa4utXRn7A7OKZoljXxGUCAwEAAaNTMFEwHQYDVR0OBBYEFAQv6foC9OEl+V3Kii+r17U1rbxjMB8GA1UdIwQYMBaAFAQv6foC9OEl+V3Kii+r17U1rbxjMA8GA1UdEwEB/wQFMAMBAf8wDQYJKoZIhvcNAQELBQADggEBACEAVyx6A9fBpMHXS74L+znzQA6bqAVxKPifAzYABI0OS7gGfYB82li+LXsrI3f0KM1CYlqtclk61g4ntIcVBAr1cphmzuEVU752JqnPjHNiOGJEYajHSAwknDZYBn1W3kk8hBvr6w1ysPkk6mYXQq33GcgZsZLsu1EPRk4/OE9RlOboZBeqH/6kaGyII1N0OvoOK9+Ioi8nKarsr1FOXKdNu+OJoOQXRQARAWD17NyEr+OPLv781pY426e+u8JtL7XBnh4OSijKljVzDOwE+d5OoysNMydXaPz7K+MYOJYWCHuZhEyNQft4HtIDfQLmirPqBJeUEOHz5AVgP8lVZgM="
    static let certB = "MIIDOjCCAiKgAwIBAgIFAMD/7gIwDQYJKoZIhvcNAQELBQAwNDEWMBQGA1UEAwwNQnJpZGd5IFRlc3QgYjENMAsGA1UECgwEVGVzdDELMAkGA1UEBhMCVk4wHhcNMjYxMTI3MDMzNTA2WhcNMzYxMTI0MDMzNTA2WjA0MRYwFAYDVQQDDA1CcmlkZ3kgVGVzdCBiMQ0wCwYDVQQKDARUZXN0MQswCQYDVQQGEwJWTjCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBAMJBz+zSILPcc1BvXAU1MDQkC5iSVKm3VrLxnj0iKpRTtIr1P9kYue+hYkT/fVCvnmWMTSvrM30Ydtyn4k+0QW1RLcvMr0PhyAGn42A1PlQBEO2VM54eyjK5J0sfMrESbMlX/mTcxGtzjm7uAvtf4ElVX72dA4/iBEq/3gKn4q1P77MF7Ijqb48T4oKXRPwb/yGGM6Z1DMUbDvXDhjdDP6te65d88/JFI25xSIqUl9HYtTWPyhJodJGL5FzM/adL2/S8kC5ch9SKpX70mwxhtHSbx2TryvYXHlxC4eQISAk1RYksZVXFKD0NkILwkSTxDUkqvFg7Gn74XiLzU1NAo8cCAwEAAaNTMFEwHQYDVR0OBBYEFC09hTdEosOreGsP4fUGNO0ZICdLMB8GA1UdIwQYMBaAFC09hTdEosOreGsP4fUGNO0ZICdLMA8GA1UdEwEB/wQFMAMBAf8wDQYJKoZIhvcNAQELBQADggEBAAFpvUoXviMX/A/euOQ0mh+YgKepKjybCAUDMhLkpt89bBDYathmFl762/0idesIPXZiW8YndePvPs/uHMVEcmatqBvI+a58Y4ShGVRXQjyQY/YzbYOErnaDuO6E1oQeXL0Ghn35JWb5Jwgnk3iRtL9VHlYhdHDsEPFwPvDj7ebFGDX7cCeETlbm79/zK7Rp9MAopAb1cwkOZmBxlAJtZ1/eY9dyYAxrLqrLLxaqEh6GJEehD8Z5CSFW7FlSxJ3TI02bI/PTrxcwPDTgDiuKnUT8SlS3qW0XyLHEFn7q7skQdxV3q+/jMpp8oduixClHVqUgBrhU0SRuPUE/MB+zxmI="
    static let keyB = "MIIEowIBAAKCAQEAwkHP7NIgs9xzUG9cBTUwNCQLmJJUqbdWsvGePSIqlFO0ivU/2Ri576FiRP99UK+eZYxNK+szfRh23KfiT7RBbVEty8yvQ+HIAafjYDU+VAEQ7ZUznh7KMrknSx8ysRJsyVf+ZNzEa3OObu4C+1/gSVVfvZ0Dj+IESr/eAqfirU/vswXsiOpvjxPigpdE/Bv/IYYzpnUMxRsO9cOGN0M/q17rl3zz8kUjbnFIipSX0di1NY/KEmh0kYvkXMz9p0vb9LyQLlyH1IqlfvSbDGG0dJvHZOvK9hceXELh5AhICTVFiSxlVcUoPQ2QgvCRJPENSSq8WDsafvheIvNTU0CjxwIDAQABAoIBADitHO4ajKINcrOIGhAG6a58yclVAFCYBjqlVia9/jBSj71vOparqSwqKNK6vCQ7aPp1ydpDgD1CUwOkE9pvXBt58OOiL4ydpk4dXrCmOC4oNXkr6+h5UUMlVDqNuquBFa5U9wsUglZbW7YvyTzwRy7+MrXOxshHCDuK6UpbEz6/LenYMGomaKTIRI1r9mQHmeBgOAhlCra47cJsZOoF3G1JRZP8zO98p3lPwxzH9iyCv+j+LNhFOolhSlFcUebBctxlvkW1SQjbRiJ5aRySuQ2kJMDi00ZpieIHu0dY2KWb8mjVTthdQIShdfytxuCoDB0/QfIk9G/m8/PWFklu4QECgYEA+JiT3fabVYNDeUmFzWlS3//o9a0cGR7qrQat0o3ryr54HqcdYhgrWzHcl8eqZF/KfshkgDEvCEw9pfuvegyx8G6aHVPPzqVUTcckQAY1tHV+ULDKkFh3WMYHXTDEwiwGsx1EGU1+xHnhEuhjaeYy77+Yw6Dx3TYPsACi/QOnjYECgYEAyArtTqhIIQ8it/N0dq0soCfkYfeejoQlo3qae9ATzIz21Atz+Yctpq+LRdIfg6Y0VlI0I/igVDQeAl0d88+ugM6SO6WvS7SVZorZKETRihfeHib3yiZZYouKUYdVrXzUtWiM+phOaTMdWnvoj96rF+/klsLJvz+EtfgWEbA05UcCgYEAxN4v24u8H9A/0wFCkRVjqDjFiCl7Ivm05ylu5lu1621DOyMkxdZWH3YxN5HLgonJlvWjgVFx6aRW/ed/Y6xCDiHIsoj4/LE5Pg8CyiEgzrRtQAGBqSYl/Yt1sXs5lnu/IoF+uHsCdR3//DVE5UyD8hFNLT97yq9RZRRb/vqx6gECgYBHC/p0cTgM5b9C7ehzLdYnm4N1d+iMXUqw4R500tX1VCtl7BtoiCYiiT5BsfsXWrRD5DY4gFkRDuGJnWDB8wTbIoK1RIcZsC1Pmgi+UJLLJObydoyS80PTyBN8GUDIuQki1NsdNXLD0i+er1tNnZvOiJj7IntcvUZ5Cn9sENT4iQKBgHW4iOlRRWeT1B7iGdRL4fMtnoXzwFuHQ4L3mtipWlsA5bJ3F1LOlJS4OqIR8UlEnLYPPJ8Z4LP5NOlr5qzDPQqJWrJ292VsAct4hcZf1BN1bS8JDVczdTsfDZbwpVepWPa+TG2WDaOUz/0xQdPzE/GsYchrrfulpnwjvNNSyzPv"

    static func certificate(_ base64: String) -> TokenCertificate {
        TokenCertificate(der: Data(base64Encoded: base64)!)!
    }

    static func privateKey(_ base64: String) -> SecKey {
        let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPrivate]
        return SecKeyCreateWithData(Data(base64Encoded: base64)! as CFData, attributes as CFDictionary, nil)!
    }

    static func publicKey(_ certBase64: String) -> SecKey {
        SecCertificateCopyKey(SecCertificateCreateWithData(nil, Data(base64Encoded: certBase64)! as CFData)!)!
    }
}

/// A software stand-in for the USB token: real RSA signatures, no hardware.
final class SoftToken: TokenSigning {
    var available: [TokenCertificate] = [Fixtures.certificate(Fixtures.certA)]
    var signCallCount = 0
    var failOnCall: Int?
    var failure: SigningError = .technical("token removed")

    func certificates() throws -> [TokenCertificate] { available }

    func sign(digestInfo: Data, certificate: TokenCertificate) throws -> Data {
        signCallCount += 1
        if signCallCount == failOnCall { throw failure }
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(Fixtures.privateKey(Fixtures.keyA), .rsaSignatureDigestPKCS1v15Raw,
                                                    digestInfo as CFData, &error) else {
            throw SigningError.technical("soft sign failed")
        }
        return signature as Data
    }
}

struct FirstChooser: CertificateChoosing {
    func choose(from certificates: [TokenCertificate]) throws -> TokenCertificate { certificates[0] }
}

struct CancellingChooser: CertificateChoosing {
    func choose(from certificates: [TokenCertificate]) throws -> TokenCertificate { throw SigningError.userCancelled }
}

final class RecordingApprover: SignApproving {
    var requests: [SignApprovalRequest] = []
    var decline = false
    var onApprove: (() -> Void)?

    func approve(_ request: SignApprovalRequest) throws {
        requests.append(request)
        onApprove?()
        if decline { throw SigningError.userCancelled }
    }
}

final class MemoryHistory: HistoryRecording {
    var entries: [HistoryEntry] = []
    func record(_ entry: HistoryEntry) { entries.append(entry) }
}

final class ScriptedPrompt: CertificatePrompting {
    var pickIndex = 0
    var makeDefault = false
    var cancel = false
    var calls: [(count: Int, currentDefault: String?)] = []

    func pick(from certificates: [TokenCertificate], currentDefault: String?) throws -> CertificatePick {
        calls.append((certificates.count, currentDefault))
        if cancel { throw SigningError.userCancelled }
        return CertificatePick(certificate: certificates[pickIndex], makeDefault: makeDefault)
    }
}

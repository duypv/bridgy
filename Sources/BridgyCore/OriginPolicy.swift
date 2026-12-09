import Foundation

public enum OriginDecision: Equatable { case allow, deny, ask }

/// A page outside the trusted domains that the user answered a question about.
public struct RememberedOrigin: Equatable {
    public let origin: String
    public let allowed: Bool

    public init(origin: String, allowed: Bool) {
        self.origin = origin
        self.allowed = allowed
    }
}

/// Decides which web pages may ask the token to sign.
public final class OriginPolicy {
    /// EasyInvoice's own domains: the trusted list until the user changes it.
    public static let defaultTrustedDomains = ["easyinvoice.vn", "easyinvoice.com.vn"]

    private static let trustedKey = "trustedDomains"
    private static let approvedKey = "approvedOrigins"
    private static let deniedKey = "deniedOrigins"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) { self.defaults = defaults }

    public func decision(for origin: String?) -> OriginDecision {
        guard let normalized = Self.normalizedOrigin(origin), let host = URLComponents(string: normalized)?.host else {
            return .deny
        }
        if trustedDomains.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return .allow }
        if stored(Self.deniedKey).contains(normalized) { return .deny }
        if stored(Self.approvedKey).contains(normalized) { return .allow }
        return .ask
    }

    public func remember(origin: String, allowed: Bool) {
        guard let normalized = Self.normalizedOrigin(origin) else { return }
        var approved = stored(Self.approvedKey), denied = stored(Self.deniedKey)
        approved.remove(normalized)
        denied.remove(normalized)
        if allowed { approved.insert(normalized) } else { denied.insert(normalized) }
        defaults.set(approved.sorted(), forKey: Self.approvedKey)
        defaults.set(denied.sorted(), forKey: Self.deniedKey)
    }

    // MARK: Trusted domains

    /// Pages on these domains, and on their subdomains, may ask for signatures without the
    /// "allow this page?" question. Every signature still needs the user's confirmation.
    public var trustedDomains: [String] {
        defaults.stringArray(forKey: Self.trustedKey) ?? Self.defaultTrustedDomains
    }

    /// Adds a domain such as "hoadon.example.vn". Returns false when it is not a plain
    /// domain name with at least two labels, or is already listed.
    @discardableResult
    public func addTrustedDomain(_ text: String) -> Bool {
        let domain = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
        guard labels.count >= 2, domain.count <= 253,
              labels.allSatisfy({ !$0.isEmpty && $0.count <= 63 && !$0.hasPrefix("-") && !$0.hasSuffix("-")
                  && $0.unicodeScalars.allSatisfy(allowed.contains) }),
              !trustedDomains.contains(domain) else { return false }
        defaults.set(trustedDomains + [domain], forKey: Self.trustedKey)
        return true
    }

    public func removeTrustedDomain(_ domain: String) {
        defaults.set(trustedDomains.filter { $0 != domain.lowercased() }, forKey: Self.trustedKey)
    }

    public func resetTrustedDomains() {
        defaults.removeObject(forKey: Self.trustedKey)
    }

    // MARK: Remembered answers

    /// Sorted by origin.
    public func rememberedOrigins() -> [RememberedOrigin] {
        (stored(Self.approvedKey).map { RememberedOrigin(origin: $0, allowed: true) }
            + stored(Self.deniedKey).map { RememberedOrigin(origin: $0, allowed: false) })
            .sorted { $0.origin < $1.origin }
    }

    public func forget(origin: String) {
        defaults.set(stored(Self.approvedKey).subtracting([origin]).sorted(), forKey: Self.approvedKey)
        defaults.set(stored(Self.deniedKey).subtracting([origin]).sorted(), forKey: Self.deniedKey)
    }

    /// Forgets every remembered answer. Trusted domains are kept.
    public func forgetAll() {
        defaults.removeObject(forKey: Self.approvedKey)
        defaults.removeObject(forKey: Self.deniedKey)
    }

    private func stored(_ key: String) -> Set<String> { Set(defaults.stringArray(forKey: key) ?? []) }

    /// Lower-cased "https://host[:port]", or nil when the text is not exactly an https web origin.
    /// Anything a browser would not send as an Origin (user info, path, query, stray characters) is refused.
    public static func normalizedOrigin(_ origin: String?) -> String? {
        guard let origin, let components = URLComponents(string: origin.lowercased()),
              components.scheme == "https", let host = components.host, !host.isEmpty else { return nil }
        let normalized = "https://" + host + (components.port.map { ":\($0)" } ?? "")
        return normalized == origin.lowercased() ? normalized : nil
    }
}

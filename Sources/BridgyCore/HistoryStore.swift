import Foundation

/// One request the bridge received, whatever its outcome. Never contains a PIN.
public struct HistoryEntry: Codable, Equatable {
    public enum Kind: String, Codable { case certificate, sign }

    public let date: Date
    public let kind: Kind
    public let origin: String
    public let certificateSerial: String?
    public let certificateSubject: String?
    /// Lower-case hex of each digest the page asked to sign.
    public let digests: [String]
    /// "ok", "user_cancelled" or "technical_error".
    public let result: String
    public let message: String?

    public init(date: Date, kind: Kind, origin: String, certificateSerial: String?, certificateSubject: String?,
                digests: [String], result: String, message: String?) {
        self.date = date
        self.kind = kind
        self.origin = origin
        self.certificateSerial = certificateSerial
        self.certificateSubject = certificateSubject
        self.digests = digests
        self.result = result
        self.message = message
    }
}

public protocol HistoryRecording {
    func record(_ entry: HistoryEntry)
}

/// Append-only history kept as one JSON object per line, readable by the owner only.
public final class HistoryStore: HistoryRecording {
    /// Posted (object: the store) after each recorded entry, on the recording thread.
    public static let didChange = Notification.Name("vn.hanphuc.bridgy.historyDidChange")

    private let fileURL: URL
    private let lock = NSLock()

    public init(fileURL: URL) { self.fileURL = fileURL }

    public func record(_ entry: HistoryEntry) {
        append(entry)
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    private func append(_ entry: HistoryEntry) {
        lock.lock()
        defer { lock.unlock() }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard var line = try? encoder.encode(entry) else { return }
        line.append(0x0A)
        let manager = FileManager.default
        try? manager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !manager.fileExists(atPath: fileURL.path) {
            manager.createFile(atPath: fileURL.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        guard let handle = try? FileHandle(forWritingTo: fileURL) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: line)
    }

    /// Newest first. Lines that cannot be decoded are skipped.
    public func entries() -> [HistoryEntry] {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return data.split(separator: 0x0A).compactMap { try? decoder.decode(HistoryEntry.self, from: $0) }.reversed()
    }
}

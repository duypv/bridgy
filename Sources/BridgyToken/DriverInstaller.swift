import CryptoKit
import Foundation

/// Copies Viettel's PKCS#11 driver out of the installer image the user downloaded.
/// The driver is proprietary, so it is never shipped with Bridgy.
public enum DriverInstaller {
    /// The driver inside viettel-ca_v6_installer.dmg (June 2021) that Bridgy was tested with.
    public static let expectedSHA256 = "100835f418898cb25c29a580f910a18f580333a56c04ad67aaa42c79a0d7bf58"

    public enum InstallError: Error, Equatable {
        case cannotOpenImage(String)
        case driverNotFound
        /// The driver has no code for this Mac's processor (an Intel-only build on Apple silicon).
        case wrongArchitecture
    }

    public static var supportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Bridgy", isDirectory: true)
    }

    public static var installedDriverURL: URL { supportDirectory.appendingPathComponent("viettel-ca_v6.dylib") }

    public static func checksumMatches(_ url: URL) -> Bool { sha256(of: url) == expectedSHA256 }

    static func sha256(of url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    @discardableResult
    public static func install(fromDMG dmg: URL) throws -> URL {
        let manager = FileManager.default
        let work = manager.temporaryDirectory.appendingPathComponent("bridgy-driver-\(UUID().uuidString)")
        let mount = work.appendingPathComponent("mount")
        let expanded = work.appendingPathComponent("pkg")
        try manager.createDirectory(at: mount, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: work) }

        let attach = run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-mountpoint", mount.path, dmg.path])
        guard attach.status == 0 else { throw InstallError.cannotOpenImage(attach.output) }
        defer { _ = run("/usr/bin/hdiutil", ["detach", mount.path, "-force"]) }

        let package = mount.appendingPathComponent("viettel-ca_v6.pkg")
        guard manager.fileExists(atPath: package.path),
              run("/usr/sbin/pkgutil", ["--expand-full", package.path, expanded.path]).status == 0 else {
            throw InstallError.driverNotFound
        }
        let driver = expanded.appendingPathComponent("viettelcav6-1.pkg/Payload/viettel-ca_v6.dylib")
        guard let data = try? Data(contentsOf: driver) else { throw InstallError.driverNotFound }
        guard hasSlice(data, cpuType: hostCPUType) else { throw InstallError.wrongArchitecture }

        try manager.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        try data.write(to: installedDriverURL, options: .atomic)
        return installedDriverURL
    }

    static let cpuTypeARM64: UInt32 = 0x0100_000C
    static let cpuTypeX86_64: UInt32 = 0x0100_0007

    /// The processor this copy of Bridgy runs as; the driver must have code for it.
    static var hostCPUType: UInt32 {
        #if arch(arm64)
        cpuTypeARM64
        #else
        cpuTypeX86_64
        #endif
    }

    /// True for a thin 64-bit Mach-O of `cpuType`, or a universal binary containing it.
    static func hasSlice(_ data: Data, cpuType: UInt32) -> Bool {
        func word(_ offset: Int, bigEndian: Bool) -> UInt32? {
            guard offset + 4 <= data.count else { return nil }
            let value = data.subdata(in: offset..<offset + 4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
            return bigEndian ? UInt32(bigEndian: value) : UInt32(littleEndian: value)
        }
        if word(0, bigEndian: false) == 0xFEED_FACF { return word(4, bigEndian: false) == cpuType }
        guard word(0, bigEndian: true) == 0xCAFE_BABE, let count = word(4, bigEndian: true), count < 16 else { return false }
        return (0..<Int(count)).contains { word(8 + $0 * 20, bigEndian: true) == cpuType }
    }

    private static func run(_ tool: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { return (-1, error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

/// Remembers which driver file the user accepted, so a file swapped later is noticed
/// before it is loaded (the driver sees the PIN).
public struct DriverIntegrity {
    private static let key = "acceptedDriverSHA256"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) { self.defaults = defaults }

    /// Call when the user installs, or knowingly keeps, the driver at `url`.
    public func record(_ url: URL) {
        defaults.set(DriverInstaller.sha256(of: url), forKey: Self.key)
    }

    /// True when the file is the one recorded, or, with nothing recorded, the build Bridgy was tested with.
    public func isUnchanged(_ url: URL) -> Bool {
        guard let actual = DriverInstaller.sha256(of: url) else { return false }
        return actual == (defaults.string(forKey: Self.key) ?? DriverInstaller.expectedSHA256)
    }
}

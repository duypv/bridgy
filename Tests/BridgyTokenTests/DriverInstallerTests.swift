@testable import BridgyToken
import XCTest

final class DriverInstallerTests: XCTestCase {
    private func bytes(_ words: [UInt32], bigEndian: Bool) -> Data {
        var data = Data()
        for word in words {
            withUnsafeBytes(of: bigEndian ? word.bigEndian : word.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }

    private let arm = DriverInstaller.cpuTypeARM64
    private let intel = DriverInstaller.cpuTypeX86_64

    func testThinArm64IsAccepted() {
        XCTAssertTrue(DriverInstaller.hasSlice(bytes([0xFEED_FACF, 0x0100_000C, 0, 6], bigEndian: false), cpuType: arm))
    }

    func testThinIntelIsRejected() {
        XCTAssertFalse(DriverInstaller.hasSlice(bytes([0xFEED_FACF, 0x0100_0007, 3, 6], bigEndian: false), cpuType: arm))
    }

    func testUniversalWithArm64IsAccepted() {
        let fat = bytes([0xCAFE_BABE, 2,
                         0x0100_0007, 3, 0x4000, 0x1000, 14,
                         0x0100_000C, 0, 0x8000, 0x1000, 14], bigEndian: true)
        XCTAssertTrue(DriverInstaller.hasSlice(fat, cpuType: arm))
    }

    func testUniversalIntelOnlyIsRejected() {
        let fat = bytes([0xCAFE_BABE, 1, 0x0100_0007, 3, 0x4000, 0x1000, 14], bigEndian: true)
        XCTAssertFalse(DriverInstaller.hasSlice(fat, cpuType: arm))
    }

    func testIntelSliceIsFoundForIntel() {
        XCTAssertTrue(DriverInstaller.hasSlice(bytes([0xFEED_FACF, 0x0100_0007, 3, 6], bigEndian: false), cpuType: intel))
        let fat = bytes([0xCAFE_BABE, 2,
                         0x0100_0007, 3, 0x4000, 0x1000, 14,
                         0x0100_000C, 0, 0x8000, 0x1000, 14], bigEndian: true)
        XCTAssertTrue(DriverInstaller.hasSlice(fat, cpuType: intel))
        XCTAssertFalse(DriverInstaller.hasSlice(bytes([0xFEED_FACF, 0x0100_000C, 0, 6], bigEndian: false), cpuType: intel))
    }

    func testGarbageAndTruncatedInputAreRejected() {
        XCTAssertFalse(DriverInstaller.hasSlice(Data(), cpuType: arm))
        XCTAssertFalse(DriverInstaller.hasSlice(Data("hello world, not a binary".utf8), cpuType: arm))
        XCTAssertFalse(DriverInstaller.hasSlice(bytes([0xCAFE_BABE, 3, 0x0100_0007], bigEndian: true), cpuType: arm))
    }

    func testMissingImageReportsCannotOpen() {
        XCTAssertThrowsError(try DriverInstaller.install(fromDMG: URL(fileURLWithPath: "/nonexistent/x.dmg"))) { error in
            guard case DriverInstaller.InstallError.cannotOpenImage = error else { return XCTFail("\(error)") }
        }
    }

    // MARK: Integrity of the installed driver

    private func temporaryFile(_ contents: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bridgy-driver-test-\(UUID().uuidString)")
        try Data(contents.utf8).write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func freshDefaults() -> UserDefaults {
        let suite = "bridgy.tests.integrity.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return UserDefaults(suiteName: suite)!
    }

    func testRecordedDriverVerifiesUntilItChanges() throws {
        let url = try temporaryFile("driver v1")
        let integrity = DriverIntegrity(defaults: freshDefaults())
        integrity.record(url)
        XCTAssertTrue(integrity.isUnchanged(url))
        try Data("driver v2".utf8).write(to: url)
        XCTAssertFalse(integrity.isUnchanged(url))
    }

    func testUnrecordedDriverMustBeTheTestedBuild() throws {
        let url = try temporaryFile("some other driver")
        XCTAssertFalse(DriverIntegrity(defaults: freshDefaults()).isUnchanged(url))
    }

    func testMissingDriverIsNotUnchanged() {
        XCTAssertFalse(DriverIntegrity(defaults: freshDefaults()).isUnchanged(URL(fileURLWithPath: "/nonexistent/driver")))
    }
}

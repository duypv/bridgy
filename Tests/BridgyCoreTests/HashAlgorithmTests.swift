import BridgyCore
import XCTest

final class HashAlgorithmTests: XCTestCase {
    private func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }

    func testAlgorithmIsChosenByDigestLength() {
        XCTAssertEqual(HashAlgorithm(digestLength: 20), .sha1)
        XCTAssertEqual(HashAlgorithm(digestLength: 32), .sha256)
        XCTAssertEqual(HashAlgorithm(digestLength: 64), .sha512)
    }

    func testOtherDigestLengthsAreRejected() {
        for length in [0, 16, 48] { XCTAssertNil(HashAlgorithm(digestLength: length), "\(length)") }
    }

    func testDigestInfoPrefixes() {
        XCTAssertEqual(hex(HashAlgorithm.sha1.digestInfoPrefix), "3021300906052b0e03021a05000414")
        XCTAssertEqual(hex(HashAlgorithm.sha256.digestInfoPrefix), "3031300d060960864801650304020105000420")
        XCTAssertEqual(hex(HashAlgorithm.sha512.digestInfoPrefix), "3051300d060960864801650304020305000440")
    }
}

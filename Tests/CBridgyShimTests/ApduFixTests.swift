import XCTest
import CBridgyShim

final class ApduFixTests: XCTestCase {
    // Captured from the Viettel driver: Lc = 0x0E followed by a two-byte Le "00 EF".
    private let bad: [UInt8] = [0x0C, 0xB0, 0x00, 0x00, 0x0E,
                                0x97, 0x02, 0x00, 0xEF, 0x8E, 0x08, 1, 2, 3, 4, 5, 6, 7, 8,
                                0x00, 0xEF]

    func testRewritesShortLcWithTwoByteLe() {
        var out = [UInt8](repeating: 0, count: 64)
        let n = bridgy_fix_apdu(bad, bad.count, &out, out.count)
        XCTAssertEqual(n, 23)
        XCTAssertEqual(Array(out[0..<23]),
                       [0x0C, 0xB0, 0x00, 0x00, 0x00, 0x00, 0x0E,
                        0x97, 0x02, 0x00, 0xEF, 0x8E, 0x08, 1, 2, 3, 4, 5, 6, 7, 8,
                        0x00, 0xEF])
    }

    func testLeavesValidApdusAlone() {
        let cases: [[UInt8]] = [
            [0x00, 0xCA, 0x01, 0x86, 0x00],                   // short case 2
            [0x0C, 0xCA, 0x01, 0x84, 0x02, 0xAA, 0xBB, 0x00], // short case 4
            [0x00, 0xB0, 0x00, 0x00, 0x00, 0x01, 0x00],       // extended case 2 (7 bytes)
            [0x00, 0xA4, 0x00, 0x00, 0x02, 0x3F, 0x00],       // short case 3
        ]
        var out = [UInt8](repeating: 0, count: 64)
        for c in cases {
            XCTAssertEqual(bridgy_fix_apdu(c, c.count, &out, out.count), 0, "\(c)")
        }
    }

    func testReturnsZeroWhenOutputTooSmall() {
        var out = [UInt8](repeating: 0, count: 22)
        XCTAssertEqual(bridgy_fix_apdu(bad, bad.count, &out, out.count), 0)
    }
}

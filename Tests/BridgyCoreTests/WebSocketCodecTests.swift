import BridgyCore
import XCTest

final class WebSocketCodecTests: XCTestCase {
    private func request(_ headers: [String]) -> Data {
        Data((["GET / HTTP/1.1", "Host: 127.0.0.1:8139"] + headers + ["", ""]).joined(separator: "\r\n").utf8)
    }

    private let upgrade = ["Upgrade: websocket", "Connection: keep-alive, Upgrade", "Sec-WebSocket-Version: 13",
                           "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ=="]

    // MARK: Handshake

    func testHandshakeExtractsOriginAndKey() {
        let data = request(upgrade + ["Origin: https://demo.easyinvoice.vn"]) + Data([0x81])
        guard case .request(let origin, let key, let consumed) = WebSocketCodec.parseRequest(data) else {
            return XCTFail("expected a request")
        }
        XCTAssertEqual(origin, "https://demo.easyinvoice.vn")
        XCTAssertEqual(key, "dGhlIHNhbXBsZSBub25jZQ==")
        XCTAssertEqual(consumed, data.count - 1)
    }

    func testHandshakeHeaderNamesAreCaseInsensitive() {
        let data = request(["upgrade: WebSocket", "connection: Upgrade", "sec-websocket-version: 13",
                            "sec-websocket-key: dGhlIHNhbXBsZSBub25jZQ==", "origin: https://a.easyinvoice.vn"])
        guard case .request(let origin, _, _) = WebSocketCodec.parseRequest(data) else { return XCTFail() }
        XCTAssertEqual(origin, "https://a.easyinvoice.vn")
    }

    func testHandshakeWithoutOriginHasNilOrigin() {
        guard case .request(let origin, _, _) = WebSocketCodec.parseRequest(request(upgrade)) else { return XCTFail() }
        XCTAssertNil(origin)
    }

    func testPartialHandshakeIsIncomplete() {
        XCTAssertEqual(WebSocketCodec.parseRequest(Data("GET / HTTP/1.1\r\nHost: x\r\n".utf8)), .incomplete)
    }

    func testPlainHttpRequestIsInvalid() {
        XCTAssertEqual(WebSocketCodec.parseRequest(request(["Origin: https://demo.easyinvoice.vn"])), .invalid)
    }

    func testOversizedHandshakeIsInvalid() {
        XCTAssertEqual(WebSocketCodec.parseRequest(Data(repeating: 0x41, count: 20_000)), .invalid)
    }

    func testAcceptResponseUsesRfc6455Key() {
        let response = String(decoding: WebSocketCodec.acceptResponse(key: "dGhlIHNhbXBsZSBub25jZQ=="), as: UTF8.self)
        XCTAssertTrue(response.hasPrefix("HTTP/1.1 101 "))
        XCTAssertTrue(response.contains("Sec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=\r\n"))
        XCTAssertTrue(response.hasSuffix("\r\n\r\n"))
    }

    func testRejectResponseIs403() {
        XCTAssertTrue(String(decoding: WebSocketCodec.rejectResponse(), as: UTF8.self).hasPrefix("HTTP/1.1 403 "))
    }

    // MARK: Frames

    func testDecodesMaskedTextFrame() throws {
        var decoder = WebSocketDecoder()
        decoder.append(Data([0x81, 0x85, 0x37, 0xFA, 0x21, 0x3D, 0x7F, 0x9F, 0x4D, 0x51, 0x58]))
        XCTAssertEqual(try decoder.next(), .text("Hello"))
        XCTAssertNil(try decoder.next())
    }

    func testFrameSplitAcrossReadsWaitsForTheRest() throws {
        var decoder = WebSocketDecoder()
        decoder.append(Data([0x81, 0x85, 0x37, 0xFA, 0x21]))
        XCTAssertNil(try decoder.next())
        decoder.append(Data([0x3D, 0x7F, 0x9F, 0x4D, 0x51, 0x58]))
        XCTAssertEqual(try decoder.next(), .text("Hello"))
    }

    private func masked(_ opcode: UInt8, _ payload: Data, fin: Bool = true) -> Data {
        var frame = Data([(fin ? 0x80 : 0) | opcode])
        if payload.count < 126 {
            frame.append(0x80 | UInt8(payload.count))
        } else if payload.count <= 0xFFFF {
            frame.append(contentsOf: [0x80 | 126, UInt8(payload.count >> 8), UInt8(payload.count & 0xFF)])
        } else {
            frame.append(0x80 | 127)
            frame.append(contentsOf: (0..<8).reversed().map { UInt8((payload.count >> ($0 * 8)) & 0xFF) })
        }
        let mask: [UInt8] = [1, 2, 3, 4]
        frame.append(contentsOf: mask)
        frame.append(contentsOf: payload.enumerated().map { $1 ^ mask[$0 % 4] })
        return frame
    }

    func testDecodesMediumAndLargePayloads() throws {
        for size in [300, 70_000] {
            let text = String(repeating: "a", count: size)
            var decoder = WebSocketDecoder()
            decoder.append(masked(1, Data(text.utf8)))
            XCTAssertEqual(try decoder.next(), .text(text), "\(size)")
        }
    }

    func testFragmentedMessageIsReassembled() throws {
        var decoder = WebSocketDecoder()
        decoder.append(masked(1, Data("Hel".utf8), fin: false) + masked(9, Data("p".utf8)) + masked(0, Data("lo".utf8)))
        XCTAssertEqual(try decoder.next(), .ping(Data("p".utf8)))
        XCTAssertEqual(try decoder.next(), .text("Hello"))
    }

    func testTwoFramesInOneRead() throws {
        var decoder = WebSocketDecoder()
        decoder.append(masked(1, Data("a".utf8)) + masked(8, Data()))
        XCTAssertEqual(try decoder.next(), .text("a"))
        XCTAssertEqual(try decoder.next(), .close)
    }

    func testUnmaskedClientFrameIsAProtocolError() {
        var decoder = WebSocketDecoder()
        decoder.append(Data([0x81, 0x05, 0x48, 0x65, 0x6C, 0x6C, 0x6F]))
        XCTAssertThrowsError(try decoder.next())
    }

    func testOversizedFrameIsAProtocolError() {
        var decoder = WebSocketDecoder()
        decoder.append(Data([0x81, 0x80 | 127, 0, 0, 0, 0, 0x7F, 0xFF, 0xFF, 0xFF, 1, 2, 3, 4]))
        XCTAssertThrowsError(try decoder.next())
    }

    func testInvalidUtf8TextIsAProtocolError() {
        var decoder = WebSocketDecoder()
        decoder.append(masked(1, Data([0xFF, 0xFE])))
        XCTAssertThrowsError(try decoder.next())
    }

    func testEncodesServerFramesUnmasked() {
        XCTAssertEqual(WebSocketCodec.encode(.text("Hello")), Data([0x81, 0x05, 0x48, 0x65, 0x6C, 0x6C, 0x6F]))
        XCTAssertEqual(WebSocketCodec.encode(.pong(Data([1]))), Data([0x8A, 0x01, 0x01]))
        XCTAssertEqual(WebSocketCodec.encode(.close), Data([0x88, 0x00]))
        let medium = WebSocketCodec.encode(.text(String(repeating: "a", count: 300)))
        XCTAssertEqual(Array(medium.prefix(4)), [0x81, 126, 0x01, 0x2C])
        let large = WebSocketCodec.encode(.text(String(repeating: "a", count: 70_000)))
        XCTAssertEqual(Array(large.prefix(10)), [0x81, 127, 0, 0, 0, 0, 0, 0x01, 0x11, 0x70])
    }

    func testOversizedControlFrameIsAProtocolError() {
        var decoder = WebSocketDecoder()
        decoder.append(masked(9, Data(repeating: 0x61, count: 126)))
        XCTAssertThrowsError(try decoder.next())
    }

    func testFragmentedControlFrameIsAProtocolError() {
        var decoder = WebSocketDecoder()
        decoder.append(masked(9, Data("p".utf8), fin: false))
        XCTAssertThrowsError(try decoder.next())
    }

    func testMessageOverOneMegabyteIsAProtocolError() {
        var decoder = WebSocketDecoder()
        decoder.append(masked(1, Data(repeating: 0x61, count: 1_048_577)))
        XCTAssertThrowsError(try decoder.next())
    }
}

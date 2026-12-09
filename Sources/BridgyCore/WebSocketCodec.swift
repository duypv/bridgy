import CryptoKit
import Foundation

/// The parts of RFC 6455 the signing server needs: the opening handshake and
/// text, ping, pong and close frames. Kept free of networking so it can be tested.
public enum WebSocketFrame: Equatable {
    case text(String)
    case ping(Data)
    case pong(Data)
    case close
}

public enum WebSocketRequest: Equatable {
    /// More bytes are needed.
    case incomplete
    /// Not a WebSocket upgrade request.
    case invalid
    /// `consumed` is the length of the HTTP request; frames may follow it in the same buffer.
    case request(origin: String?, key: String, consumed: Int)
}

public struct WebSocketProtocolError: Error, Equatable {
    public let reason: String
}

public enum WebSocketCodec {
    static let maxRequestSize = 16 * 1024
    /// A batch of invoices is a few kilobytes; anything near this is not EasyInvoice.
    static let maxMessageSize = 1024 * 1024

    public static func parseRequest(_ buffer: Data) -> WebSocketRequest {
        let terminator = Data("\r\n\r\n".utf8)
        guard let end = buffer.range(of: terminator) else {
            return buffer.count > maxRequestSize ? .invalid : .incomplete
        }
        guard end.upperBound - buffer.startIndex <= maxRequestSize,
              let head = String(data: buffer[buffer.startIndex..<end.lowerBound], encoding: .utf8) else { return .invalid }
        var lines = head.components(separatedBy: "\r\n")
        guard lines.removeFirst().hasPrefix("GET ") else { return .invalid }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard headers["upgrade"]?.lowercased() == "websocket",
              headers["connection"]?.lowercased().contains("upgrade") == true,
              headers["sec-websocket-version"] == "13",
              let key = headers["sec-websocket-key"], !key.isEmpty else { return .invalid }
        return .request(origin: headers["origin"], key: key, consumed: end.upperBound - buffer.startIndex)
    }

    public static func acceptResponse(key: String) -> Data {
        let digest = Insecure.SHA1.hash(data: Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8))
        let accept = Data(digest).base64EncodedString()
        return Data(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
            + "Sec-WebSocket-Accept: \(accept)\r\n\r\n").utf8)
    }

    public static func rejectResponse() -> Data {
        Data("HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
    }

    /// Server-to-client frames are never masked.
    public static func encode(_ frame: WebSocketFrame) -> Data {
        let opcode: UInt8
        let payload: Data
        switch frame {
        case .text(let text): (opcode, payload) = (0x1, Data(text.utf8))
        case .ping(let data): (opcode, payload) = (0x9, data)
        case .pong(let data): (opcode, payload) = (0xA, data)
        case .close: (opcode, payload) = (0x8, Data())
        }
        var out = Data([0x80 | opcode])
        if payload.count < 126 {
            out.append(UInt8(payload.count))
        } else if payload.count <= 0xFFFF {
            out.append(contentsOf: [126, UInt8(payload.count >> 8), UInt8(payload.count & 0xFF)])
        } else {
            out.append(127)
            out.append(contentsOf: (0..<8).reversed().map { UInt8((UInt64(payload.count) >> (UInt64($0) * 8)) & 0xFF) })
        }
        out.append(payload)
        return out
    }
}

/// Turns the bytes a browser sends into frames, reassembling fragmented messages.
public struct WebSocketDecoder {
    private var buffer = Data()
    private var fragments: Data?

    public init() {}

    public mutating func append(_ data: Data) { buffer.append(data) }

    /// The next complete frame, or nil when more bytes are needed.
    public mutating func next() throws -> WebSocketFrame? {
        while true {
            let bytes = [UInt8](buffer.prefix(14))
            guard bytes.count >= 2 else { return nil }
            let fin = bytes[0] & 0x80 != 0
            let opcode = bytes[0] & 0x0F
            guard bytes[0] & 0x70 == 0 else { throw WebSocketProtocolError(reason: "reserved bits set") }
            guard bytes[1] & 0x80 != 0 else { throw WebSocketProtocolError(reason: "client frame is not masked") }
            var length = UInt64(bytes[1] & 0x7F)
            var header = 2
            if length == 126 {
                guard bytes.count >= 4 else { return nil }
                length = UInt64(bytes[2]) << 8 | UInt64(bytes[3])
                header = 4
            } else if length == 127 {
                guard bytes.count >= 10 else { return nil }
                length = bytes[2..<10].reduce(0) { $0 << 8 | UInt64($1) }
                header = 10
            }
            guard length <= UInt64(WebSocketCodec.maxMessageSize) else {
                throw WebSocketProtocolError(reason: "frame too large")
            }
            if opcode >= 0x8, length > 125 || !fin {
                throw WebSocketProtocolError(reason: "malformed control frame")
            }
            let total = header + 4 + Int(length)
            guard buffer.count >= total else { return nil }
            let frame = [UInt8](buffer.prefix(total))
            buffer.removeFirst(total)
            let mask = frame[header..<header + 4]
            let payload = Data(frame[(header + 4)...].enumerated().map { $1 ^ mask[mask.startIndex + $0 % 4] })

            switch opcode {
            case 0x8: return .close
            case 0x9: return .ping(payload)
            case 0xA: return .pong(payload)
            case 0x0, 0x1:
                if opcode == 0x0, fragments == nil { throw WebSocketProtocolError(reason: "unexpected continuation") }
                if opcode == 0x1, fragments != nil { throw WebSocketProtocolError(reason: "message interleaved") }
                var message = fragments ?? Data()
                message.append(payload)
                guard message.count <= WebSocketCodec.maxMessageSize else {
                    throw WebSocketProtocolError(reason: "message too large")
                }
                if !fin {
                    fragments = message
                    continue
                }
                fragments = nil
                guard let text = String(data: message, encoding: .utf8) else {
                    throw WebSocketProtocolError(reason: "text is not UTF-8")
                }
                return .text(text)
            default:
                throw WebSocketProtocolError(reason: "unsupported opcode \(opcode)")
            }
        }
    }
}

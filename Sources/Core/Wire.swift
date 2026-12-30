import Foundation

public enum WireError: Error, LocalizedError {
    case invalid(String)
    public var errorDescription: String? { switch self { case let .invalid(message): return message } }
}

public struct WireWriter {
    public private(set) var data = Data()
    public init() {}
    public mutating func byte(_ n: UInt8) { data.append(n) }
    public mutating func bool(_ value: Bool) { byte(value ? 1 : 0) }
    public mutating func int(_ n: Int) { integer(UInt32(truncatingIfNeeded: n), bytes: 4) }
    public mutating func short(_ n: Int) { integer(UInt16(truncatingIfNeeded: n), bytes: 2) }
    public mutating func long(_ n: UInt64) { integer(n, bytes: 8) }
    public mutating func string(_ s: String) { let b = Data(s.utf8); int(b.count); data.append(b) }
    private mutating func integer<T: FixedWidthInteger>(_ value: T, bytes: Int) { for i in 0..<bytes { data.append(UInt8(truncatingIfNeeded: value >> (i * 8))) } }
}

public struct WireReader {
    public let data: Data
    public private(set) var offset = 0
    public init(_ data: Data) { self.data = Data(data) }
    public mutating func take(_ count: Int) throws -> Data {
        guard count >= 0, count <= data.count - offset else { throw WireError.invalid("Dữ liệu máy chủ chưa đầy đủ.") }
        defer { offset += count }; return Data(data[offset..<offset + count])
    }
    public mutating func unsigned(_ count: Int) throws -> UInt64 { guard (1...8).contains(count) else { throw WireError.invalid("Kích thước số nguyên không hợp lệ.") }; let b = try take(count); return b.enumerated().reduce(0) { $0 | UInt64($1.element) << ($1.offset * 8) } }
    public mutating func int() throws -> Int { Int(Int32(bitPattern: UInt32(try unsigned(4)))) }
    public mutating func short() throws -> Int { Int(try unsigned(2)) }
    public mutating func byte() throws -> Int { Int(try unsigned(1)) }
    public mutating func long() throws -> UInt64 { try unsigned(8) }
    public mutating func bool() throws -> Bool { let n = try byte(); guard n <= 1 else { throw WireError.invalid("Cờ giao thức không hợp lệ.") }; return n == 1 }
    public mutating func string() throws -> String { let n = try int(); guard let s = String(data: try take(n), encoding: .utf8) else { throw WireError.invalid("Chuỗi máy chủ không hợp lệ.") }; return s }
    public mutating func count(max: Int = 10000) throws -> Int { let n = try int(); guard n >= 0, n <= max else { throw WireError.invalid("Số phần tử giao thức không hợp lệ.") }; return n }
    public func end() throws { guard offset == data.count else { throw WireError.invalid("Giao thức máy chủ khác phiên bản.") }; }
}

public struct WireFrame { public let opcode: Int; public let payload: Data }
public enum Wire {
    public static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xffffffff
        for byte in data { crc ^= UInt32(byte); for _ in 0..<8 { crc = (crc >> 1) ^ ((crc & 1) == 1 ? 0xedb88320 : 0) } }
        return crc ^ 0xffffffff
    }
    public static func clientPacket(opcode: Int, payload: Data, sequence: UInt64) throws -> Data {
        guard payload.count <= 65516, sequence > 0 else { throw WireError.invalid("Gói tin vượt giới hạn.") }
        var w = WireWriter(); w.int(20 + payload.count); w.int(opcode)
        var packet = w.data; packet.append(payload); w = WireWriter(); w.long(sequence); packet.append(w.data)
        w = WireWriter(); w.int(Int(crc32(packet))); packet.append(w.data); return packet
    }
}
public struct FrameDecoder {
    private var buffer = Data()
    public init() {}
    public mutating func push(_ chunk: Data) throws -> [WireFrame] {
        buffer.append(chunk); var result: [WireFrame] = []
        while buffer.count >= 4 {
            var header = WireReader(buffer); let size = try header.int()
            guard size >= 8, size <= 65536 else { throw WireError.invalid("Khung tin vượt giới hạn.") }
            guard buffer.count >= size else { break }
            let opcode = try header.int(); result.append(WireFrame(opcode: opcode, payload: Data(buffer[8..<size])))
            buffer = Data(buffer.dropFirst(size))
        }; return result
    }
}

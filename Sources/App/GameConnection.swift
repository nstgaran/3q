import Foundation
import Network

@MainActor final class GameConnection {
    var onFrame: ((WireFrame) throws -> Void)?
    var onDisconnect: ((Error) -> Void)?
    var onRuleError: ((String) -> Void)?
    private var connection: NWConnection?
    private var decoder = FrameDecoder()
    private var sequence: UInt64 = 1
    private var waiting: (id: UUID, opcode: Int, continuation: CheckedContinuation<Data, Error>)?
    private var connecting: CheckedContinuation<Void, Error>?
    private var heartbeat: Task<Void, Never>?

    func connect(host: String, port: UInt16) async throws {
        close(); decoder = FrameDecoder(); sequence = 1
        let socket = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        connection = socket
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connecting = continuation
            socket.stateUpdateHandler = { [weak self, weak socket] state in
                Task { @MainActor in
                    guard let self, let socket, self.connection === socket else { return }
                    switch state {
                    case .ready:
                        guard let opening = self.connecting else { return }
                        self.connecting = nil; opening.resume(); self.receive(socket)
                        self.heartbeat = Task { [weak self] in
                            while !Task.isCancelled {
                                try? await Task.sleep(nanoseconds: 20_000_000_000)
                                guard !Task.isCancelled, let self else { return }
                                do { try self.send(opcode: 1001) } catch { self.fail(error) }
                            }
                        }
                    case let .failed(error): self.fail(error)
                    case .cancelled: self.fail(WireError.invalid("Kết nối đã đóng."))
                    default: break
                    }
                }
            }
            socket.start(queue: .global(qos: .userInitiated))
            Task { [weak self, weak socket] in
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard let self, let socket, self.connection === socket, self.connecting != nil else { return }
                self.fail(WireError.invalid("Không kết nối được máy chủ."))
            }
        }
    }
    func request(opcode: Int, payload: Data = Data(), reply: Int? = nil) async throws -> Data {
        guard waiting == nil else { throw WireError.invalid("Vui lòng đợi thao tác hiện tại.") }
        let id = UUID()
        return try await withCheckedThrowingContinuation { continuation in
            waiting = (id, reply ?? opcode, continuation)
            do { try send(opcode: opcode, payload: payload) } catch { waiting = nil; continuation.resume(throwing: error); return }
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 35_000_000_000)
                guard let self, self.waiting?.id == id else { return }
                // Close on timeout so a late reply cannot satisfy another request.
                self.fail(WireError.invalid("Máy chủ chưa phản hồi. Vui lòng đăng nhập lại."))
            }
        }
    }
    func send(opcode: Int, payload: Data = Data()) throws {
        guard let connection, connection.state == .ready else { throw WireError.invalid("Chưa kết nối máy chủ.") }
        let packet = try Wire.clientPacket(opcode: opcode, payload: payload, sequence: sequence); sequence += 1
        connection.send(content: packet, completion: .contentProcessed { [weak self, weak connection] error in
            if let error { Task { @MainActor in guard let self, let connection, self.connection === connection else { return }; self.fail(error) } }
        })
    }
    func rejectPending(opcode: Int, message: String) {
        guard let pending = waiting, pending.opcode == opcode else { return }
        waiting = nil; pending.continuation.resume(throwing: WireError.invalid(message))
    }
    private func receive(_ socket: NWConnection) {
        socket.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self, weak socket] data, _, complete, error in
            Task { @MainActor in
                guard let self, let socket, self.connection === socket else { return }
                do {
                    if let data {
                        for frame in try self.decoder.push(data) {
                            if frame.opcode == 5000006 {
                                var r = WireReader(frame.payload); let message = try r.string(); try r.end()
                                // A rejected action is not a broken connection. Keep the signed-in session.
                                if let pending = self.waiting { self.waiting = nil; pending.continuation.resume(throwing: WireError.invalid(message)) }
                                else { self.onRuleError?(message) }
                                continue
                            }
                            try self.onFrame?(frame)
                            if frame.opcode == self.waiting?.opcode, let pending = self.waiting { self.waiting = nil; pending.continuation.resume(returning: frame.payload) }
                        }
                    }
                    if let error { throw error }
                    if complete { throw WireError.invalid("Máy chủ đã ngắt kết nối.") }
                    self.receive(socket)
                } catch { self.fail(error) }
            }
        }
    }
    private func fail(_ error: Error) { let callback = onDisconnect; close(error: error); callback?(error) }
    func close(error: Error = WireError.invalid("Đã đăng xuất.")) {
        heartbeat?.cancel(); heartbeat = nil
        let socket = connection; connection = nil; socket?.stateUpdateHandler = nil; socket?.cancel()
        let pending = waiting; waiting = nil; pending?.continuation.resume(throwing: error)
        let opening = connecting; connecting = nil; opening?.resume(throwing: error)
    }
}

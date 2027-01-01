import Foundation
import Network

/// One request, one optional decision, one response. Callbacks that touch AppState
/// are serialized on the main actor, including cancellation and timeout.
@MainActor
final class LocalHTTPConnection {
    private let socket: NWConnection
    private var deadline: DispatchWorkItem?
    private var onClose: (() -> Void)?
    private var onDisconnect: (() -> Void)?
    private var responding = false

    init(_ socket: NWConnection, onClose: @escaping () -> Void) {
        self.socket = socket
        self.onClose = onClose
    }

    func start(on queue: DispatchQueue, route: @escaping @MainActor (LocalHTTPRequest) -> Void) {
        socket.stateUpdateHandler = { [weak self] state in
            if case .failed = state { DispatchQueue.main.async { self?.close() } }
        }
        socket.start(queue: queue)
        schedule(after: 10) { [weak self] in self?.close() }
        receive(socket, reader: .init(), route: route)
    }

    // Framing runs on the server's serial network queue, separately from the UI.
    private nonisolated func receive(_ socket: NWConnection, reader: LocalHTTPRequest.Reader,
                                     route: @escaping @MainActor (LocalHTTPRequest) -> Void) {
        socket.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, eof, error in
            guard let self else { return }
            guard error == nil else {
                DispatchQueue.main.async { self.close() }
                return
            }
            var reader = reader
            do {
                guard let request = try reader.read(data ?? Data(), eof: eof) else {
                    self.receive(socket, reader: reader, route: route)
                    return
                }
                DispatchQueue.main.async {
                    guard self.onClose != nil else { return }
                    route(request)
                }
            } catch {
                let status = (error as? LocalHTTPRequest.Failure ?? .badRequest).rawValue
                DispatchQueue.main.async { self.send(status, ["error": status]) }
            }
        }
    }

    func waitForApproval(timeout: TimeInterval, cancel: @escaping () -> Void) {
        onDisconnect = cancel
        schedule(after: timeout, cancel)
        socket.receive(minimumIncompleteLength: 1, maximumLength: 1) { [weak self] _, _, _, _ in
            DispatchQueue.main.async {
                guard let self, !self.responding else { return }
                self.close()
            }
        }
    }

    private func schedule(after seconds: TimeInterval, _ action: @escaping () -> Void) {
        deadline?.cancel()
        let work = DispatchWorkItem(block: action)
        deadline = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func close() {
        guard let finish = onClose else { return }
        onClose = nil
        deadline?.cancel()
        socket.cancel()
        onDisconnect?()
        onDisconnect = nil
        finish()
    }

    func send(_ payload: [String: Any]) {
        send("200 OK", payload)
    }

    func send(_ status: String, _ payload: [String: Any]) {
        guard onClose != nil, !responding else { return }
        responding = true
        onDisconnect = nil
        schedule(after: 5) { [weak self] in self?.close() }
        let body = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        socket.send(content: Data(header.utf8) + body, completion: .contentProcessed { [weak self] _ in
            DispatchQueue.main.async { self?.close() }
        })
    }
}

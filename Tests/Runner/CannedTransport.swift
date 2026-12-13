import Foundation

/// Answers each request with the next canned answer, and keeps what was sent. Safe across
/// threads: a screen drawn more than once reads from several tasks at a time, and each takes
/// its own answer.
final class CannedTransport: Transport, @unchecked Sendable {
    private let lock = NSLock()
    private var queued: [(Int, String)]
    private var made: [HTTPRequest] = []
    /// Answers by path that take no turn in the queue and aren't kept in `sent`: a read a screen makes beside the ones a
    /// test is about (`aside` lists them).
    private let fixed: [String: (Int, String)]
    private var asideMade: [HTTPRequest] = []
    init(_ answers: [(Int, String)], fixed: [String: (Int, String)] = [:]) { queued = answers; self.fixed = fixed }

    /// What was answered from `fixed`, in order.
    var aside: [HTTPRequest] {
        lock.lock(); defer { lock.unlock() }
        return asideMade
    }

    /// The answers still to give; a test can add to them.
    var answers: [(Int, String)] {
        get { lock.lock(); defer { lock.unlock() }; return queued }
        set { lock.lock(); defer { lock.unlock() }; queued = newValue }
    }

    /// What was sent, in order.
    var sent: [HTTPRequest] {
        lock.lock(); defer { lock.unlock() }
        return made
    }

    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) {
        let (status, body) = take(request)
        // A negative status is a URLError's own code (-1001 a timeout, -1009 no connection): the network failed.
        // Optional on Linux's Foundation, not on Apple's: read into an optional, so both compile with no warning.
        let code: URLError.Code? = URLError.Code(rawValue: status)
        if status < 0 { throw URLError(code ?? .unknown) }
        return (status, Data(body.utf8))
    }

    private func take(_ request: HTTPRequest) -> (Int, String) {
        lock.lock(); defer { lock.unlock() }
        if let answer = fixed[request.path] { asideMade.append(request); return answer }
        made.append(request)
        return queued.isEmpty ? (500, "") : queued.removeFirst()
    }
}

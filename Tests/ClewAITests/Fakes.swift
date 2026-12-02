import ClewAI
import Foundation

/// Recorded answers, by request path, served in order; every request is kept.
final class FakeTransport: HTTPTransport, @unchecked Sendable {
    enum Answer {
        case whole(HTTPResponse)
        case lines(Int, [String], headers: [String: String] = [:])
        case fail(Error)
    }
    private let lock = NSLock()
    private var answers: [String: [Answer]] = [:]
    private(set) var requests: [HTTPRequest] = []
    /// Waits before answering a refresh, so two callers can overlap.
    var delay: Duration = .zero

    private var gates: [String: Gate] = [:]
    /// Holds the next request to `path` until the gate is released (no sleeps in tests).
    func gate(_ path: String) -> Gate {
        let g = Gate()
        lock.withLock { gates[path] = g }
        return g
    }

    func on(_ path: String, _ answer: Answer) {
        lock.withLock { answers[path, default: []].append(answer) }
    }
    func onJSON(_ path: String, _ status: Int, _ json: String) {
        on(path, .whole(HTTPResponse(status: status, body: Data(json.utf8))))
    }
    func sent(_ path: String) -> [HTTPRequest] { lock.withLock { requests.filter { $0.url.path.hasSuffix(path) } } }

    private func next(_ request: HTTPRequest) throws -> Answer {
        try lock.withLock {
            requests.append(request)
            let key = answers.keys.first { request.url.path.hasSuffix($0) } ?? ""
            guard var queue = answers[key], !queue.isEmpty else { throw TransportError.other("no answer for \(request.url.path)") }
            let first = queue.removeFirst()
            answers[key] = queue
            return first
        }
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        try Task.checkCancellation()                                  // as URLSession does
        let answer = try next(request)
        let gate = lock.withLock { () -> Gate? in
            guard let key = gates.keys.first(where: { request.url.path.hasSuffix($0) }) else { return nil }
            return gates.removeValue(forKey: key)
        }
        await gate?.hold()
        if delay > .zero { try await Task.sleep(for: delay) }
        switch answer {
        case .whole(let r): return r
        case .lines(let status, let lines, let headers):
            return HTTPResponse(status: status, headers: headers, body: Data(lines.joined(separator: "\n").utf8))
        case .fail(let e): throw e
        }
    }

    func stream(_ request: HTTPRequest) async throws -> HTTPStream {
        switch try next(request) {
        case .whole(let r):
            let text = String(decoding: r.body, as: UTF8.self)
            return HTTPStream(status: r.status, headers: r.headers, lines: Self.lines([text]))
        case .lines(let status, let lines, let headers):
            return HTTPStream(status: status, headers: headers, lines: Self.lines(lines))
        case .fail(let e): throw e
        }
    }

    static func lines(_ lines: [String]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { c in
            for line in lines { c.yield(line) }
            c.finish()
        }
    }
}

final class MemoryStore: SessionStore, @unchecked Sendable {
    private let lock = NSLock()
    private var session: ChatGPTSession?
    private(set) var saves = 0
    init(_ session: ChatGPTSession? = nil) { self.session = session }
    private(set) var loads = 0
    func load() throws -> ChatGPTSession? { lock.withLock { loads += 1; return session } }
    /// The next save fails (the Keychain refusing).
    var failNextSave = false
    func save(_ s: ChatGPTSession) throws {
        try lock.withLock {
            if failNextSave { failNextSave = false; throw ProviderError.failed("keychain") }
            session = s
            saves += 1
        }
    }
    func clear() throws { lock.withLock { session = nil } }
}

let endpoints = ChatGPTEndpoints(
    authorization: URL(string: "https://auth.openai.com/api/accounts/authorize")!,
    token: URL(string: "https://auth.openai.com/api/accounts/oauth/token")!,
    revocation: URL(string: "https://auth.openai.com/api/accounts/oauth/revoke")!,
    jwks: URL(string: "https://auth.openai.com/.well-known/jwks.json")!)

let t0 = Date(timeIntervalSince1970: 1_800_000_000)

func session(expiresIn: TimeInterval = 3600, scopes: [String] = ChatGPT.scopes.split(separator: " ").map(String.init))
    -> ChatGPTSession {
    ChatGPTSession(clientId: "oaiapp_1", endpoints: endpoints, access: "A1", refresh: "R1", idToken: "I1",
                   expiresAt: t0.addingTimeInterval(expiresIn), scopes: scopes, account: "user-1", email: "a@b.c")
}

/// SSE lines for a completed answer.
func completed(_ deltas: [String]) -> [String] {
    deltas.map { #"data: {"type":"response.output_text.delta","delta":\#(json($0))}"# } + ["",
        #"data: {"type":"response.completed","response":{}}"#]
}

func json(_ s: String) -> String {
    String(decoding: try! JSONSerialization.data(withJSONObject: [s]), as: UTF8.self).dropFirst().dropLast().description
}

func body(_ r: HTTPRequest) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: r.body ?? Data())) as? [String: Any] ?? [:]
}


/// One request held: `entered()` returns once it is held, `release()` lets it go. Both
/// give up after a few seconds, so a broken build fails its test instead of hanging.
final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var held: CheckedContinuation<Void, Never>?
    private var isHeld = false
    private var released = false
    private var watchers: [Int: CheckedContinuation<Void, Never>] = [:]
    private var nextWatcher = 0

    func hold() async {
        Task { [self] in
            try? await Task.sleep(for: .seconds(5))
            release()
        }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let (go, waiting) = lock.withLock { () -> (Bool, [CheckedContinuation<Void, Never>]) in
                isHeld = true
                let w = Array(watchers.values)
                watchers = [:]
                if released { return (true, w) }
                held = c
                return (false, w)
            }
            waiting.forEach { $0.resume() }
            if go { c.resume() }
        }
    }

    func entered() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let id = lock.withLock { () -> Int? in
                if isHeld { return nil }
                nextWatcher += 1
                watchers[nextWatcher] = c
                return nextWatcher
            }
            guard let id else { return c.resume() }
            Task {
                try? await Task.sleep(for: .seconds(2))
                lock.withLock { watchers.removeValue(forKey: id) }?.resume()
            }
        }
    }

    func release() {
        let c = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            released = true
            defer { held = nil }
            return held
        }
        c?.resume()
    }
}

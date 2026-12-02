import Foundation

/// Where the session is kept: the Keychain in the app, memory in tests.
public protocol SessionStore: Sendable {
    func load() throws -> ChatGPTSession?
    func save(_ session: ChatGPTSession) throws
    func clear() throws
}

/// The signed-in account: hands out a valid access token, refreshing it when it is about to
/// expire. Refreshes are serialized, since each one rotates the refresh token (docs/AGENT.md §3).
public actor ChatGPTAccount {
    let store: SessionStore
    let transport: HTTPTransport
    let now: @Sendable () -> Date
    private var refreshing: Task<ChatGPTSession, Error>?
    /// While signing out, no refresh starts (its new tokens would outlive the sign-out).
    private var signingOut = false

    /// An access token this close to expiry is refreshed first.
    static let margin: TimeInterval = 60

    public init(store: SessionStore, transport: HTTPTransport, now: @escaping @Sendable () -> Date) {
        self.store = store
        self.transport = transport
        self.now = now
    }

    public func session() throws -> ChatGPTSession {
        guard let session = try store.load() else { throw ProviderError.notSignedIn }
        return session
    }

    /// A valid access token for a request that needs the plan.
    public func access() async throws -> String {
        let current = try session()
        guard current.hasPlanPermission else { throw ProviderError.noPlanPermission }
        if current.expiresAt.timeIntervalSince(now()) > Self.margin { return current.access }
        let next = try await refresh(from: current)
        // A refresh may narrow the grant (review).
        guard next.hasPlanPermission else { throw ProviderError.noPlanPermission }
        return next.access
    }

    /// Refreshes now, whatever the expiry: to confirm whether OpenAI ended the sign-in
    /// (`subscription_sharing_invalid_user`, a 401). Throws `signInEnded` if it did.
    public func confirm() async throws {
        let next = try await refresh(from: try session())
        // A refresh may narrow the grant: then AI is no longer ready (review, AI-M).
        guard next.hasPlanPermission else { throw ProviderError.noPlanPermission }
    }

    /// Sign-out and sign-in change the session here, on the actor, so a refresh already
    /// sent cannot save over them (GPT review 2026-12-02: a refresh finishing after
    /// sign-out saved its tokens back).
    public func replace(with session: ChatGPTSession) throws { try store.save(session) }

    /// Signs out: a refresh already sent finishes first (so the token revoked is the
    /// latest), none starts meanwhile, then the refresh token is revoked (a few tries on
    /// network errors or 5xx) and the session cleared either way. True if OpenAI
    /// confirmed the revocation.
    public func signOut() async -> Bool {
        signingOut = true
        defer { signingOut = false }
        if let refreshing { _ = try? await refreshing.value }
        var confirmed = true
        if let session = try? store.load() { confirmed = await revoke(session) }
        try? store.clear()
        return confirmed
    }

    /// Revokes a session's refresh token: a few tries on network errors or 5xx.
    public nonisolated func revoke(_ session: ChatGPTSession) async -> Bool {
        for attempt in 0..<3 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(attempt)) }
            guard let response = try? await transport.send(Tokens.revokeRequest(session)) else { continue }
            if response.status == 200 { return true }
            if response.status < 500 { return false }
        }
        return false
    }

    /// The session is still the one a refresh started from (not signed out, nor in again).
    private func stillCurrent(_ current: ChatGPTSession) -> Bool {
        (try? store.load())?.refresh == current.refresh
    }

    private func refresh(from current: ChatGPTSession) async throws -> ChatGPTSession {
        if let refreshing { return try await refreshing.value }
        guard !signingOut else { throw ProviderError.notSignedIn }
        let task = Task { () throws -> ChatGPTSession in
            let response: HTTPResponse
            do { response = try await transport.send(Tokens.refreshRequest(current)) } catch {
                throw ProviderError.from(transport: error)
            }
            do {
                let next = Tokens.refreshed(current, try Tokens.parse(response), now: now())
                // On the actor, with no wait between this check and the save.
                guard stillCurrent(current) else {
                    _ = try? await transport.send(Tokens.revokeRequest(next))   // nobody keeps these
                    throw ProviderError.notSignedIn
                }
                try store.save(next)
                return next
            } catch let error as TokenError {
                if error.endsSignIn {
                    if stillCurrent(current) { try? store.clear() }   // not a newer sign-in
                    throw ProviderError.signInEnded
                }
                if error.code == "invalid_client" { throw ProviderError.bug("invalid_client") }
                throw error.status >= 500 ? ProviderError.unavailable : ProviderError.failed(error.code)
            }
        }
        refreshing = task
        defer { refreshing = nil }
        return try await task.value
    }
}

extension ProviderError {
    static func from(transport error: Error) -> Error {
        if error is CancellationError { return error }
        if let error = error as? ProviderError { return error }
        switch error as? TransportError {
        case .offline: return ProviderError.offline
        case .timedOut: return ProviderError.timedOut
        case .other(let what): return ProviderError.failed(what)
        case nil: return ProviderError.failed("transport")
        }
    }
}

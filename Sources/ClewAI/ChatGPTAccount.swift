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
    /// The refresh on its way, and the session epoch it began in.
    private var refreshing: (epoch: Int, task: Task<ChatGPTSession, Error>)?
    /// Counts sign-ins and sign-outs. A refresh begun in an earlier epoch saves nothing,
    /// clears nothing and ends nothing: its new tokens are revoked (GPT and Gemini reviews
    /// 2026-12-02: a refresh finishing after sign-out saved its tokens back).
    private var epoch = 0
    /// The sign-out under way; no refresh starts meanwhile, and a second waits for it.
    private var signingOut: Task<Bool, Never>?
    var isSigningOut: Bool { signingOut != nil }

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

    /// Signs in (Clew saved nothing before): the new session replaces the old at once,
    /// any refresh on its way is left behind, and another account's latest refresh token
    /// is revoked (a few tries).
    public func signIn(_ session: ChatGPTSession) async throws {
        epoch += 1
        refreshing = nil
        let old = try? store.load()
        try store.save(session)
        if let old, old.account != session.account { _ = await revoke(old) }
    }

    /// Signs out: a refresh already sent finishes first (so the token revoked is the
    /// latest), none starts meanwhile, then the refresh token is revoked (a few tries on
    /// network errors or 5xx) and the session cleared either way, unless a sign-in came
    /// meanwhile: that one stands. True if OpenAI confirmed the revocation.
    public func signOut() async -> Bool {
        if let signingOut { return await signingOut.value }
        let task = Task { () -> Bool in
            let start = epoch
            if let refreshing { _ = try? await refreshing.task.value }
            guard epoch == start else { return true }      // signed in again: nothing to end
            epoch += 1
            let mine = epoch
            var confirmed = true
            if let session = try? store.load() { confirmed = await revoke(session) }
            if epoch == mine { try? store.clear() }
            return confirmed
        }
        signingOut = task
        let confirmed = await task.value
        signingOut = nil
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

    private func refresh(from current: ChatGPTSession) async throws -> ChatGPTSession {
        if let refreshing { return try await refreshing.task.value }   // a sign-in detaches it
        guard signingOut == nil else { throw ProviderError.notSignedIn }
        let began = epoch
        let task = Task { () throws -> ChatGPTSession in
            let response: HTTPResponse
            do { response = try await transport.send(Tokens.refreshRequest(current)) } catch {
                throw ProviderError.from(transport: error)
            }
            do {
                let next = Tokens.refreshed(current, try Tokens.parse(response), now: now())
                // On the actor, with no wait between this check and the save.
                guard epoch == began else {
                    _ = await revoke(next)                     // nobody keeps these
                    throw ProviderError.notSignedIn
                }
                do { try store.save(next) } catch {
                    _ = await revoke(next)
                    throw error
                }
                return next
            } catch let error as TokenError {
                // Ending an earlier sign-in says nothing about the one now.
                guard epoch == began else { throw ProviderError.notSignedIn }
                if error.endsSignIn {
                    try? store.clear()
                    throw ProviderError.signInEnded
                }
                if error.code == "invalid_client" { throw ProviderError.bug("invalid_client") }
                throw error.status >= 500 ? ProviderError.unavailable : ProviderError.failed(error.code)
            }
        }
        refreshing = (began, task)
        defer { if refreshing?.epoch == began { refreshing = nil } }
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

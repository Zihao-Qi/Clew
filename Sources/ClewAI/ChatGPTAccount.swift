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
    /// 2026-12-02: a refresh finishing after sign-out saved its tokens back). Sign-in and
    /// sign-out change the session in one step, with no wait inside, so nothing can come
    /// between; revocation comes after.
    private var epoch = 0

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

    /// Signs in: the new session replaces the old in one step (if saving fails, nothing
    /// changes and the new session is revoked), a refresh on its way is left behind, and
    /// then another account's latest refresh token is revoked (a few tries; cancelling the
    /// sign-in does not stop it).
    public func signIn(_ session: ChatGPTSession) async throws {
        let old = try? store.load()
        do { try store.save(session) } catch {
            _ = await Self.unstoppable { await self.revoke(session) }   // nobody keeps it
            throw error
        }
        epoch += 1
        refreshing = nil
        if let old, old.account != session.account { _ = await Self.unstoppable { await self.revoke(old) } }
    }

    /// Signs out: the session is cleared in one step (a refresh on its way then revokes its
    /// own new token), then its refresh token is revoked (a few tries on network errors or
    /// 5xx). True if OpenAI confirmed the revocation, or there was nothing to revoke.
    public func signOut() async -> Bool {
        let session = try? store.load()
        try? store.clear()
        epoch += 1
        refreshing = nil
        guard let session else { return true }
        return await Self.unstoppable { await self.revoke(session) }
    }

    /// Runs `work` in its own task, so cancelling the caller does not cut it short.
    private static func unstoppable(_ work: @escaping @Sendable () async -> Bool) async -> Bool {
        await Task { await work() }.value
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
        if let refreshing { return try await refreshing.task.value }   // sign-in and sign-out detach it
        let began = epoch
        let task = Task { () throws -> ChatGPTSession in
            let response: HTTPResponse
            do { response = try await transport.send(Tokens.refreshRequest(current)) } catch {
                throw ProviderError.from(transport: error)
            }
            do {
                let next = Tokens.refreshed(current, try Tokens.parse(response), now: now())
                // Only a new refresh token is ours to revoke; an unrotated one is the old.
                let rotated = next.refresh != current.refresh
                // On the actor, with no wait between this check and the save.
                guard epoch == began else {
                    if rotated { _ = await Self.unstoppable { await self.revoke(next) } }   // nobody keeps these
                    throw ProviderError.notSignedIn
                }
                do { try store.save(next) } catch {
                    if rotated { _ = await Self.unstoppable { await self.revoke(next) } }   // the stored one stays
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

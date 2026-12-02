@testable import ClewAI
import Foundation
import Testing

/// docs/AGENT.md §3: tokens, refresh (rotating, serialized), revocation, the ID token.
@Suite struct TokenTests {
    @Test func tokenErrorsKeepOnlyTheCode() {
        let flat = HTTPResponse(status: 400, body: Data(#"{"error":"invalid_grant","error_description":"secret"}"#.utf8))
        #expect(throws: TokenError(code: "invalid_grant", status: 400)) { try Tokens.parse(flat) }
        let nested = HTTPResponse(status: 401, body: Data(#"{"error":{"code":"refresh_token_reused"}}"#.utf8))
        #expect(throws: TokenError(code: "refresh_token_reused", status: 401)) { try Tokens.parse(nested) }
        #expect(throws: TokenError(code: "http_502", status: 502)) { try Tokens.parse(HTTPResponse(status: 502)) }
    }

    @Test func endingCodesAreExactlyOpenAIsList() {
        for code in ["invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired",
                     "refresh_token_invalidated", "refresh_token_reused"] {
            #expect(TokenError(code: code, status: 400).endsSignIn, "\(code)")
        }
        #expect(!TokenError(code: "invalid_client", status: 400).endsSignIn)
        #expect(!TokenError(code: "http_503", status: 503).endsSignIn)
    }

    @Test func refreshSendsNoScopeAndReplacesEverythingTogether() throws {
        let r = Tokens.refreshRequest(session())
        #expect(r.formFields == ["grant_type": "refresh_token", "client_id": "oaiapp_1", "refresh_token": "R1",
                                 "resource": "https://api.openai.com/v1"])
        let answer = try Tokens.parse(HTTPResponse(status: 200, body: Data(
            #"{"access_token":"A2","refresh_token":"R2","expires_in":1800,"scope":"openid email"}"#.utf8)))
        let next = Tokens.refreshed(session(), answer, now: t0)
        #expect(next.access == "A2" && next.refresh == "R2" && next.idToken == "I1")
        #expect(next.expiresAt == t0.addingTimeInterval(1800))
        #expect(next.scopes == ["openid", "email"] && !next.hasPlanPermission)
        let newId = Tokens.refreshed(session(), TokenAnswer(access: "A2", refresh: "R2", idToken: "I2", expiresIn: 60,
                                                            scopes: nil), now: t0)
        #expect(newId.idToken == "I2")
        let noRotation = Tokens.refreshed(session(), TokenAnswer(access: "A3", refresh: nil, idToken: nil,
                                                                 expiresIn: 60, scopes: nil), now: t0)
        #expect(noRotation.refresh == "R1" && noRotation.scopes == session().scopes)
    }

    @Test func revokeSendsTheRefreshToken() {
        let r = Tokens.revokeRequest(session())
        #expect(r.url == endpoints.revocation)
        #expect(r.formFields == ["token": "R1", "token_type_hint": "refresh_token", "client_id": "oaiapp_1"])
    }

    @Test func aFreshTokenIsUsedWithoutARefresh() async throws {
        let transport = FakeTransport()
        let account = ChatGPTAccount(store: MemoryStore(session(expiresIn: 61)), transport: transport, now: { t0 })
        #expect(try await account.access() == "A1")
        #expect(transport.requests.isEmpty)
    }

    @Test func anExpiringTokenIsRefreshedOnceForTwoCallers() async throws {
        let transport = FakeTransport()
        transport.delay = .milliseconds(50)
        transport.onJSON("/token", 200, #"{"access_token":"A2","refresh_token":"R2","expires_in":3600}"#)
        let store = MemoryStore(session(expiresIn: 59))
        let account = ChatGPTAccount(store: store, transport: transport, now: { t0 })
        async let one = account.access()
        async let two = account.access()
        #expect(try await [one, two] == ["A2", "A2"])
        #expect(transport.sent("/token").count == 1)
        #expect(try store.load()?.refresh == "R2" && store.saves == 1)
    }

    // MARK: Sign-in, sign-out and a refresh at once (GPT and Gemini reviews 2026-12-02)

    private func revoked(_ transport: FakeTransport) -> [String?] {
        transport.sent("/revoke").map { $0.formFields["token"] }
    }
    private func other(_ refresh: String = "S1", account: String = "acct_2") -> ChatGPTSession {
        var s = session()
        s.refresh = refresh
        s.account = account
        return s
    }
    /// Lets other tasks run until `done` holds (bounded: a broken build fails, not hangs).
    private func until(_ done: () -> Bool) async {
        for _ in 0..<10_000 where !done() { await Task.yield() }
    }

    /// Signing out while a refresh is on its way: nothing is left saved, and both the
    /// old refresh token and the refresh's new one are revoked.
    @Test func signingOutDuringARefreshLeavesNothing() async throws {
        let transport = FakeTransport()
        transport.onJSON("/token", 200, #"{"access_token":"A2","refresh_token":"R2","expires_in":3600}"#)
        transport.onJSON("/revoke", 200, "{}")
        transport.onJSON("/revoke", 200, "{}")
        let gate = transport.gate("/token")
        let store = MemoryStore(session(expiresIn: 0))
        let account = ChatGPTAccount(store: store, transport: transport, now: { t0 })
        let using = Task { try await account.access() }
        await gate.entered()                                          // the refresh has been sent
        #expect(await account.signOut())                              // done before it answers
        gate.release()
        await #expect(throws: ProviderError.notSignedIn) { try await using.value }
        #expect(try store.load() == nil)
        #expect(Set(revoked(transport)) == ["R1", "R2"])
    }

    /// No refresh after signing out, even while the revocation is still on its way.
    @Test func noRefreshOnceSignedOut() async throws {
        let transport = FakeTransport()
        transport.onJSON("/revoke", 200, "{}")
        let gate = transport.gate("/revoke")
        let store = MemoryStore(session(expiresIn: 0))
        let account = ChatGPTAccount(store: store, transport: transport, now: { t0 })
        let out = Task { await account.signOut() }
        await gate.entered()                                          // revoking now
        await #expect(throws: ProviderError.notSignedIn) { try await account.access() }
        gate.release()
        _ = await out.value
        #expect(try transport.sent("/token").isEmpty && store.load() == nil)
    }

    /// Two sign-outs: one revocation; the second finds nothing to revoke.
    @Test func aSecondSignOutRevokesNothing() async throws {
        let transport = FakeTransport()
        transport.onJSON("/revoke", 200, "{}")
        let gate = transport.gate("/revoke")
        let store = MemoryStore(session())
        let account = ChatGPTAccount(store: store, transport: transport, now: { t0 })
        let first = Task { await account.signOut() }
        await gate.entered()                                          // the first is revoking
        #expect(await account.signOut())
        gate.release()
        #expect(await first.value)
        #expect(try revoked(transport) == ["R1"] && store.load() == nil)
    }

    /// Signed in again while the sign-out's revocation is on its way: the new one stands.
    @Test func aSignInDuringSignOutStands() async throws {
        let transport = FakeTransport()
        transport.onJSON("/revoke", 200, "{}")
        let gate = transport.gate("/revoke")
        let store = MemoryStore(session())
        let account = ChatGPTAccount(store: store, transport: transport, now: { t0 })
        let out = Task { await account.signOut() }
        await gate.entered()                                          // revoking R1
        try await account.signIn(other(account: session().account))
        gate.release()
        _ = await out.value
        #expect(try store.load()?.refresh == "S1" && revoked(transport) == ["R1"])
    }

    /// Another account: the old account's latest token is revoked, after the new one is
    /// saved; the same account again revokes nothing.
    @Test func signingInAsAnotherAccountRevokesTheOldOne() async throws {
        let transport = FakeTransport()
        transport.onJSON("/revoke", 200, "{}")
        var stored = session()
        stored.refresh = "R9"                                         // rotated since sign-in
        let store = MemoryStore(stored)
        let account = ChatGPTAccount(store: store, transport: transport, now: { t0 })
        try await account.signIn(other("S1"))                         // another account
        #expect(try revoked(transport) == ["R9"] && store.load()?.refresh == "S1")
        try await account.signIn(other("S2"))                         // the same one again
        #expect(try revoked(transport) == ["R9"] && store.load()?.refresh == "S2")
    }

    /// Cancelling a sign-out (or sign-in) does not cut its revocation's retries short.
    @Test func cancellingSignOutStillRevokes() async throws {
        let transport = FakeTransport()
        transport.onJSON("/revoke", 503, "{}")
        transport.onJSON("/revoke", 200, "{}")
        let gate = transport.gate("/revoke")
        let account = ChatGPTAccount(store: MemoryStore(session()), transport: transport, now: { t0 })
        let out = Task { await account.signOut() }
        await gate.entered()
        out.cancel()
        gate.release()
        #expect(await out.value)
        #expect(revoked(transport) == ["R1", "R1"])
    }

    /// A refresh left behind finishing does not drop the newer one: a third caller joins it.
    @Test func anOldRefreshLeavesTheNewOneShared() async throws {
        let transport = FakeTransport()
        transport.onJSON("/token", 200, #"{"access_token":"A2","refresh_token":"R2","expires_in":3600}"#)
        transport.onJSON("/token", 200, #"{"access_token":"B2","refresh_token":"S2","expires_in":3600}"#)
        transport.onJSON("/revoke", 200, "{}")
        let old = transport.gate("/token")
        let store = MemoryStore(session(expiresIn: 0))
        let account = ChatGPTAccount(store: store, transport: transport, now: { t0 })
        let using = Task { try await account.access() }
        await old.entered()
        var newer = other(account: session().account)
        newer.expiresAt = t0
        try await account.signIn(newer)
        let new = transport.gate("/token")
        let fresh = Task { try await account.access() }
        await new.entered()
        old.release()
        await #expect(throws: ProviderError.notSignedIn) { try await using.value }
        let before = store.loads
        let third = Task { try await account.access() }
        // Once it has read the (expired) session, it reaches the refresh with no wait.
        await until { store.loads > before }
        #expect(store.loads > before)
        new.release()
        let a = try await fresh.value, b = try await third.value
        #expect(a == "B2" && b == "B2" && transport.sent("/token").count == 2)
    }

    /// A refresh whose save fails revokes its new token, never the stored one; nor does a
    /// refresh left behind that got no new token.
    @Test func onlyANewRefreshTokenIsRevoked() async throws {
        let transport = FakeTransport()
        transport.onJSON("/token", 200, #"{"access_token":"A2","refresh_token":"R2","expires_in":3600}"#)
        transport.onJSON("/token", 200, #"{"access_token":"A3","expires_in":3600}"#)
        transport.onJSON("/token", 200, #"{"access_token":"A4","expires_in":3600}"#)
        transport.onJSON("/revoke", 200, "{}")
        let store = MemoryStore(session(expiresIn: 0))
        let account = ChatGPTAccount(store: store, transport: transport, now: { t0 })
        store.failNextSave = true
        await #expect(throws: ProviderError.failed("keychain")) { try await account.access() }
        #expect(revoked(transport) == ["R2"])
        store.failNextSave = true                                     // unrotated: R1 stays stored
        await #expect(throws: ProviderError.failed("keychain")) { try await account.access() }
        #expect(try revoked(transport) == ["R2"] && store.load()?.refresh == "R1")
        let gate = transport.gate("/token")                           // left behind, unrotated
        let using = Task { try await account.access() }
        await gate.entered()
        try await account.signIn(other(account: session().account))
        gate.release()
        await #expect(throws: ProviderError.notSignedIn) { try await using.value }
        #expect(revoked(transport) == ["R2"])
    }

    /// A sign-in whose save fails changes nothing: a refresh on its way still saves.
    @Test func aFailedSignInChangesNothing() async throws {
        let transport = FakeTransport()
        transport.onJSON("/token", 200, #"{"access_token":"A2","refresh_token":"R2","expires_in":3600}"#)
        let gate = transport.gate("/token")
        let store = MemoryStore(session(expiresIn: 0))
        let account = ChatGPTAccount(store: store, transport: transport, now: { t0 })
        let using = Task { try await account.access() }
        await gate.entered()
        transport.onJSON("/revoke", 200, "{}")
        store.failNextSave = true
        await #expect(throws: ProviderError.failed("keychain")) { try await account.signIn(other()) }
        gate.release()
        #expect(try await using.value == "A2")
        #expect(try store.load()?.refresh == "R2" && revoked(transport) == ["S1"])   // the new one, unkept
    }

    /// Signed in again while a refresh was on its way: the refresh saves nothing over it
    /// and revokes its own new token; a new caller refreshes the new sign-in.
    @Test func aRefreshNeverSavesOverANewerSignIn() async throws {
        let transport = FakeTransport()
        transport.onJSON("/token", 200, #"{"access_token":"A2","refresh_token":"R2","expires_in":3600}"#)
        transport.onJSON("/token", 200, #"{"access_token":"B2","refresh_token":"S2","expires_in":3600}"#)
        transport.onJSON("/revoke", 200, "{}")
        let gate = transport.gate("/token")
        let store = MemoryStore(session(expiresIn: 0))
        let account = ChatGPTAccount(store: store, transport: transport, now: { t0 })
        let using = Task { try await account.access() }
        await gate.entered()
        var newer = other(account: session().account)
        newer.expiresAt = t0                                          // expiring too
        try await account.signIn(newer)
        let fresh = Task { try await account.access() }
        await until { transport.sent("/token").count == 2 }
        #expect(transport.sent("/token").count == 2)                  // its own refresh, not the old one
        gate.release()
        #expect(try await fresh.value == "B2")
        await #expect(throws: ProviderError.notSignedIn) { try await using.value }
        #expect(try store.load()?.refresh == "S2" && revoked(transport) == ["R2"])
    }

    /// A refresh that ends the old sign-in never clears, nor ends, a newer one.
    @Test func anEndingRefreshLeavesANewerSignIn() async throws {
        let transport = FakeTransport()
        transport.onJSON("/token", 400, #"{"error":"refresh_token_expired"}"#)
        let gate = transport.gate("/token")
        let store = MemoryStore(session(expiresIn: 0))
        let account = ChatGPTAccount(store: store, transport: transport, now: { t0 })
        let using = Task { try await account.access() }
        await gate.entered()
        try await account.signIn(other(account: session().account))
        gate.release()
        await #expect(throws: ProviderError.notSignedIn) { try await using.value }
        #expect(try store.load()?.refresh == "S1")
    }

    /// Revocation tries again on a server error (once a second), not on a refusal.
    @Test func revokingRetriesOnlyOnServerErrors() async throws {
        let transport = FakeTransport()
        transport.onJSON("/revoke", 503, "{}")
        transport.onJSON("/revoke", 200, "{}")
        transport.onJSON("/revoke", 400, "{}")
        let account = ChatGPTAccount(store: MemoryStore(session()), transport: transport, now: { t0 })
        #expect(await account.revoke(session()))
        #expect(await !account.revoke(session()))
        #expect(transport.sent("/revoke").count == 3)
    }

    @Test func anEndingRefreshClearsTheSignIn() async throws {
        let transport = FakeTransport()
        transport.onJSON("/token", 400, #"{"error":"refresh_token_expired"}"#)
        let store = MemoryStore(session(expiresIn: 0))
        let account = ChatGPTAccount(store: store, transport: transport, now: { t0 })
        await #expect(throws: ProviderError.signInEnded) { try await account.access() }
        #expect(try store.load() == nil)
    }

    @Test func otherRefreshFailuresKeepTheSignIn() async throws {
        let transport = FakeTransport()
        transport.onJSON("/token", 400, #"{"error":"invalid_client"}"#)
        transport.onJSON("/token", 503, "{}")
        transport.on("/token", .fail(TransportError.offline))
        let store = MemoryStore(session(expiresIn: 0))
        let account = ChatGPTAccount(store: store, transport: transport, now: { t0 })
        await #expect(throws: ProviderError.bug("invalid_client")) { try await account.access() }
        await #expect(throws: ProviderError.unavailable) { try await account.access() }
        await #expect(throws: ProviderError.offline) { try await account.access() }
        #expect(try store.load() != nil)
    }

    @Test func aRefreshThatDropsThePlanPermissionStops() async throws {
        let transport = FakeTransport()
        transport.onJSON("/token", 200, #"{"access_token":"A2","refresh_token":"R2","scope":"openid email"}"#)
        let account = ChatGPTAccount(store: MemoryStore(session(expiresIn: 0)), transport: transport, now: { t0 })
        await #expect(throws: ProviderError.noPlanPermission) { try await account.access() }

        // Confirming an invalid user by a refresh says so too (review, AI-M).
        let again = FakeTransport()
        again.onJSON("/token", 200, #"{"access_token":"A2","refresh_token":"R2","scope":"openid email"}"#)
        let confirming = ChatGPTAccount(store: MemoryStore(session()), transport: again, now: { t0 })
        await #expect(throws: ProviderError.noPlanPermission) { try await confirming.confirm() }
    }

    @Test func withoutPlanPermissionNothingIsAsked() async throws {
        let transport = FakeTransport()
        let account = ChatGPTAccount(store: MemoryStore(session(scopes: ["openid", "email"])), transport: transport,
                                     now: { t0 })
        await #expect(throws: ProviderError.noPlanPermission) { try await account.access() }
        let nobody = ChatGPTAccount(store: MemoryStore(), transport: transport, now: { t0 })
        await #expect(throws: ProviderError.notSignedIn) { try await nobody.access() }
        #expect(transport.requests.isEmpty)
    }

    // MARK: ID token

    func jwt(header: [String: Any] = ["alg": "RS256", "kid": "k1"], _ claims: [String: Any]) -> String {
        func part(_ o: [String: Any]) -> String {
            base64url(try! JSONSerialization.data(withJSONObject: o))
        }
        return part(header) + "." + part(claims) + "." + base64url(Data([1, 2, 3]))
    }
    var good: [String: Any] {
        ["iss": "https://auth.openai.com", "aud": "oaiapp_1", "exp": t0.timeIntervalSince1970 + 60, "nonce": "n",
         "sub": "user-1", "email": "a@b.c"]
    }

    @Test func idTokenClaimsAreEachChecked() throws {
        let text = jwt(good)
        let token = try IDToken(text)
        try token.checkClaims(clientId: "oaiapp_1", nonce: "n", now: t0)
        #expect(token.subject == "user-1" && token.email == "a@b.c" && token.keyId == "k1")
        #expect(token.signature == Data([1, 2, 3]))
        #expect(token.signingInput == Data(text.split(separator: ".").prefix(2).joined(separator: ".").utf8))
        func refused(_ change: (inout [String: Any]) -> Void, header: [String: Any] = ["alg": "RS256"],
                     nonce: String? = "n") -> SignInError? {
            var claims = good
            change(&claims)
            do { try IDToken(jwt(header: header, claims)).checkClaims(clientId: "oaiapp_1", nonce: nonce, now: t0) } catch {
                return error as? SignInError
            }
            return nil
        }
        #expect(refused({ _ in }, header: ["alg": "none"]) == .idToken("alg"))
        #expect(refused({ $0["iss"] = "https://evil.example" }) == .idToken("iss"))
        #expect(refused({ $0["aud"] = "oaiapp_2" }) == .idToken("aud"))
        #expect(refused({ $0["aud"] = ["x", "oaiapp_1"] }) == nil)
        #expect(refused({ $0["exp"] = t0.timeIntervalSince1970 }) == .idToken("exp"))
        #expect(refused({ $0["nonce"] = "m" }) == .idToken("nonce"))
        #expect(refused({ $0["nonce"] = "m" }, nonce: nil) == nil)   // a refreshed token has no nonce to match
        #expect(refused({ $0["sub"] = nil }) == .idToken("sub"))
        #expect(throws: SignInError.idToken("malformed")) { try IDToken("a.b") }
    }

    @Test func signingKeysBecomeDER() throws {
        let response = HTTPResponse(status: 200, body: Data("""
        {"keys":[{"kty":"RSA","kid":"k1","use":"sig","n":"\(base64url(Data([0x80, 0x01])))","e":"AQAB"},
                 {"kty":"EC","kid":"k2"},{"kty":"RSA","kid":"k3","use":"enc","n":"AQ","e":"AQ"}]}
        """.utf8))
        let keys = try SigningKey.parse(response)
        #expect(keys.map(\.keyId) == ["k1"])
        // SEQUENCE { INTEGER 0x00 0x80 0x01 (a leading zero for the high bit), INTEGER 0x01 0x00 0x01 }
        #expect(keys[0].der == Data([0x30, 0x0a, 0x02, 0x03, 0x00, 0x80, 0x01, 0x02, 0x03, 0x01, 0x00, 0x01]))
        let long = SigningKey(keyId: "x", modulus: Data(repeating: 0x7f, count: 200), exponent: Data([3]))
        #expect(Array(long.der.prefix(7)) == [0x30, 0x81, 0xce, 0x02, 0x81, 0xc8, 0x7f])
    }
}

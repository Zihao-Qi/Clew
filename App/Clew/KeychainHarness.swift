#if DEBUG
import ClewCore
import ClewDomain
import ClewGateway
import ClewStore
import Foundation

struct AskingCredentials: CredentialStore {
    let question: Question
    var clients: [PairedClient]? = []   // nil: the person said Deny
    func load() throws -> [PairedClient] {
        question.wait()
        guard let clients else { throw KeychainCredentials.KeychainError(status: errSecAuthFailed) }
        return clients
    }
    func save(_ clients: [PairedClient]) throws {}
}

extension Snapshot {
    /// Part of `CLEW_AI_CHECK`: the browser's pairing while macOS asks about the Keychain
    /// (ARCHITECTURE §6): Clew starts anyway, and the browser is back as the answer comes.
    @MainActor static func browserKeychainChecks(_ report: (String, Bool) -> Void) async throws {
        func until(_ done: () -> Bool) async throws {
            for _ in 0..<100 where !done() { try await Task.sleep(for: .milliseconds(20)) }
        }
        func newClew() throws -> Clew {
            Clew(store: try SQLiteStore.inMemory(), clock: SystemClock(), zones: SystemTimeZone())
        }
        // Its data is swapped while the Keychain asks, as a restore does.
        let browserAsked = Question()
        let token = "debug-token"
        let chrome = PairedClient(id: UUID(), name: "Chrome", tokenHash: AICrypto.sha256(Data(token.utf8)).map { String(format: "%02x", $0) }.joined(),
                                  secret: "c2VjcmV0", scopes: [.import], pairedAt: Date())
        let before = Date()
        let browser = BrowserConnection(clew: try newClew(), credentials: AskingCredentials(question: browserAsked, clients: [chrome]))
        report("the browser starts while the Keychain asks",
               Date().timeIntervalSince(before) < 5 && browser.isWaiting && !browser.canPair && browser.clients.isEmpty)
        let restored = try newClew()
        try restored.setCollection(.extensionX, on: false)
        browser.use(restored)
        browserAsked.answer()
        try await until { browser.port != nil }
        report("answered: paired as before and listening",
               !browser.isWaiting && browser.canPair && browser.clients.map(\.name) == ["Chrome"] && browser.port != nil)
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(browser.port ?? 0)/v1/lists")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let answer = try? await URLSession(configuration: .ephemeral).data(for: request).0
        let lists = answer.flatMap { try? JSONDecoder().decode(API.ListsResponse.self, from: $0) }?.lists
        report("it works on the data as it is now", lists?.first { $0.source == .extensionX }?.on == false)
        browser.remove(chrome)   // stops listening

        let denied = Question()
        let refused = BrowserConnection(clew: try newClew(), credentials: AskingCredentials(question: denied, clients: nil))
        denied.answer()
        try await until { !refused.isWaiting }
        report("denied: says so, and no pairing is offered", refused.problem != nil && !refused.canPair)
    }
}
#endif

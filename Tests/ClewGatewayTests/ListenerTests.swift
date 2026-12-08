#if canImport(Network) && canImport(CryptoKit)
import ClewCore
@testable import ClewGateway
import ClewStore
import Foundation
import Testing

/// Real sockets on 127.0.0.1, on ports away from the app's own range.
@Suite(.serialized) struct ListenerTests {
    private func gateway() throws -> Gateway {
        let clew = Clew(store: try SQLiteStore.inMemory(), clock: SystemClockForTests(source: Now()), zones: UTCZone())
        return try Gateway(clew: clew, credentials: MemoryCredentials(), allowedOrigins: [])
    }

    private func get(_ url: String) async throws -> (Int, Data) {
        let session = URLSession(configuration: .ephemeral)
        let (data, response) = try await session.data(from: URL(string: url)!)
        return ((response as! HTTPURLResponse).statusCode, data)
    }

    @Test func servesHelloOverLoopback() async throws {
        let listener = GatewayListener(gateway: try gateway(), ports: 49371...49375)
        let port = try await listener.start()
        defer { listener.stop() }
        let (status, data) = try await get("http://127.0.0.1:\(port)/v1/hello?nonce=abcdefghijklmnop")
        #expect(status == 200)
        #expect(try JSONDecoder().decode(API.Hello.self, from: data).app == "clew")
        // `localhost` sends a different Host header and is refused.
        let (refused, _) = try await get("http://localhost:\(port)/v1/hello?nonce=abcdefghijklmnop")
        #expect(refused == 421)
    }

    @Test func stopClosesThePort() async throws {
        let first = GatewayListener(gateway: try gateway(), ports: 49391...49391)
        try await first.start()
        first.stop()
        // The same single port is free again (cancel completes asynchronously).
        let second = GatewayListener(gateway: try gateway(), ports: 49391...49391)
        var port: UInt16?
        for _ in 0..<20 where port == nil {
            port = try? await second.start()
            if port == nil { try await Task.sleep(for: .milliseconds(100)) }
        }
        defer { second.stop() }
        #expect(port == 49391)
    }

    @Test func fallsBackToTheNextFreePort() async throws {
        let first = GatewayListener(gateway: try gateway(), ports: 49381...49381)
        let taken = try await first.start()
        defer { first.stop() }
        let second = GatewayListener(gateway: try gateway(), ports: 49381...49383)
        let port = try await second.start()
        defer { second.stop() }
        #expect(taken == 49381 && port == 49382)
        let (status, _) = try await get("http://127.0.0.1:\(port)/v1/hello?nonce=abcdefghijklmnop")
        #expect(status == 200)

        let none = GatewayListener(gateway: try gateway(), ports: 49381...49381)
        await #expect(throws: GatewayListener.Failure.noFreePort) { try await none.start() }
    }

    /// A port in use can leave a listener waiting instead of failed: that port is given up,
    /// or binding (the gateway's, and the sign-in callback's) would wait forever.
    @Test func aWaitingListenerIsAPortInUse() {
        #expect(GatewayListener.bound(.waiting(.posix(.EADDRINUSE))) == false)
        #expect(GatewayListener.bound(.failed(.posix(.EADDRINUSE))) == false)
        #expect(GatewayListener.bound(.cancelled) == false)
        #expect(GatewayListener.bound(.ready) == true)
        #expect(GatewayListener.bound(.setup) == nil)
    }
}
#endif

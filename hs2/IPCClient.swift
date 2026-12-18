//
//  IPCClient.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  hs2's connection to Hammerspoon 2, through the HammerspoonIPCBroker launch agent
//  (see HSIPCShared.swift).
//

import Foundation
import Synchronization
import XPC

/// The connection to Hammerspoon 2.
nonisolated final class HSIPCClient: Sendable {
    private let session: XPCSession
    // Set before a deliberate disconnect, so it isn't reported as a lost connection.
    private let isClosing = Atomic(false)

    /// Creates a client and opens its connection to the broker.
    /// - Parameter onEvent: Called, in order but on XPC's own queue, with what happens to the connection
    init(onEvent: @escaping @Sendable (ConnectionEvent) -> Void) throws {
        let handleMessage: @Sendable (HSIPCBrokerToClient) -> (any Encodable)? = { message in
            onEvent(.broker(message))
            return nil
        }
#if DEBUG
        session = try XPCSession(machService: HSIPC.clientServiceName,
                                 options: .inactive,
                                 incomingMessageHandler: handleMessage)
#else
        session = try XPCSession(machService: HSIPC.clientServiceName,
                                 options: .inactive,
                                 requirement: HSIPC.brokerRequirement,
                                 incomingMessageHandler: handleMessage)
#endif
        session.setCancellationHandler { [weak self] error in
            guard let self, !self.isClosing.load(ordering: .acquiring) else { return }
            onEvent(.connectionLost("\(error)"))
        }
        try session.activate()
    }

    // Send hello and wait for the broker's reply.
    func connect(minLogLevel: Int) async throws -> HSIPCHelloReply {
        try await withCheckedThrowingContinuation { continuation in
            do {
                try session.send(HSIPCClientToBroker.hello(protocolVersion: HSIPC.protocolVersion, minLogLevel: minLogLevel)) { (result: Result<HSIPCHelloReply, any Error>) in
                    continuation.resume(with: result)
                }
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    func eval(code: String) async -> EvaluationOutcome {
        await withCheckedContinuation { continuation in
            do {
                try session.send(HSIPCClientToBroker.evaluate(code: code)) { (result: Result<HSIPCEvaluationReply, any Error>) in
                    switch result {
                    case .success(let reply) where !reply.wasEvaluated:
                        // isError is set too, but the failure was reaching Hammerspoon 2, not the JavaScript.
                        continuation.resume(returning: .transportError(reply.result))
                    case .success(let reply):
                        continuation.resume(returning: reply.isError ? .javaScriptError(reply.result)
                                                                     : .value(reply.result, imagePNG: reply.imagePNG))
                    case .failure(let error):
                        continuation.resume(returning: .transportError("XPC error: \(error)"))
                    }
                }
            } catch {
                continuation.resume(returning: .transportError("XPC error: \(error)"))
            }
        }
    }

    func invalidate() {
        isClosing.store(true, ordering: .releasing)
        session.cancel(reason: "hs2 exiting")
    }
}

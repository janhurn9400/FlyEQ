import Foundation

/// The frames on an open BES2600 connection, without Bluetooth, so the tests can run it against simulated earbuds.
///
/// Once HBluetooth has opened the earbuds, every byte in both directions is XORed with one key byte (docs/protocol.md →
/// "Masked connection"). Every frame starts with `A5`, so any frame the earbuds send gives the key away, and its checksum
/// proves it. Key 0 means unmasked. Incoming frames are always unmasked. Commands go out masked only with `masksCommands`
/// (approved 2026-12-27 for test builds). Callers check the plain frame against `BES.Guard` first; masking changes no
/// command. Masked with a wrong key a frame does not start with `A5` for the earbuds, so they cannot take it for another one.
@MainActor
final class BESChannel {
    /// The key the earbuds used last on this connection, or the one carried over from the connection before.
    private(set) var key: UInt8
    /// Everything received, as it came over the air, for the report.
    private(set) var received: [[UInt8]] = []

    private let masksCommands: Bool
    private let replyTime: Duration
    private let listenTime: Duration
    private let transmit: ([UInt8]) -> Void
    /// A frame nobody asked for (battery, or a mode changed on the earbuds), unmasked.
    var onPush: (([UInt8]) -> Void)?
    private var heardKey = false            // a valid frame came in on this connection
    private var listened = false
    private var confirmed: UInt8?           // the key the earbuds last answered a command with
    private var closed = false
    private var buffer: [UInt8] = []
    private var isWanted: ([UInt8]) -> Bool = { _ in false }
    private var reply: [UInt8]?
    private var waiter: CheckedContinuation<Void, Never>?
    private var waiterID = 0

    init(key: UInt8 = 0, masksCommands: Bool, replyTime: Duration = BES.timeout, listenTime: Duration = .seconds(20),
         transmit: @escaping ([UInt8]) -> Void) {
        self.key = masksCommands ? key : 0
        self.masksCommands = masksCommands
        self.replyTime = replyTime
        self.listenTime = listenTime
        self.transmit = transmit
    }

    /// Sends a command and returns the unmasked reply to it (nil = none). A getter that stays unanswered is asked again
    /// with the other key that may apply. Anything else goes out once, and only after a getter was answered.
    func exchange(_ frame: [UInt8]) async -> [UInt8]? {
        guard BES.Guard.check(frame) else {
            guard let confirmed else { return nil }
            return await send(frame, key: confirmed)
        }
        var tried: [UInt8] = []
        func ask(_ key: UInt8) async -> [UInt8]? {
            guard !tried.contains(key) else { return nil }
            tried.append(key)
            let answer = await send(frame, key: key)
            if answer != nil { confirmed = key }
            return answer
        }
        guard masksCommands else { return await ask(0) }
        if let answer = await ask(key) { return answer }
        if let answer = await ask(key) { return answer }        // the key may have become known meanwhile
        if !heardKey, let answer = await ask(0) { return answer }
        if !heardKey, !listened, !closed {
            // The earbuds report their battery now and then, which gives the key away.
            listened = true
            await wait(listenTime) { _ in true }
        }
        return await ask(key)
    }

    /// Bytes from the earbuds, in the pieces Bluetooth delivers.
    func receive(_ chunk: [UInt8]) {
        guard !chunk.isEmpty else { return }
        if received.count < 40 { received.append(chunk) }
        buffer += chunk
        while buffer.count >= 3 {
            let key = buffer[0] ^ BES.prefix[0]
            guard buffer[1] ^ key == BES.prefix[1] else { buffer = []; return }
            let length = 3 + Int(buffer[2] ^ key)
            guard buffer.count >= length else { return }
            let frame = BES.masked(Array(buffer[..<length]), key: key)
            guard length > 4, BES.replyCRCValid(frame) else { buffer = []; return }
            buffer.removeFirst(length)
            self.key = key
            heardKey = true
            if reply == nil, isWanted(frame) {
                reply = frame
                finish()
            } else {
                onPush?(frame)
            }
        }
    }

    /// The connection is gone: nothing more to wait for.
    func close() {
        closed = true
        finish()
    }

    private func send(_ frame: [UInt8], key: UInt8) async -> [UInt8]? {
        guard !closed, key == 0 || masksCommands else { return nil }
        return await wait(replyTime, for: { BES.isReply($0, to: frame) }) { transmit(BES.masked(frame, key: key)) }
    }

    @discardableResult
    private func wait(_ time: Duration, for wanted: @escaping ([UInt8]) -> Bool, _ start: () -> Void = {}) async -> [UInt8]? {
        buffer = []
        reply = nil
        isWanted = wanted
        waiterID += 1
        let id = waiterID
        await withCheckedContinuation { c in
            waiter = c
            start()
            Task { [weak self] in
                try? await Task.sleep(for: time)
                guard let self, self.waiterID == id else { return }
                self.finish()
            }
        }
        isWanted = { _ in false }
        return reply
    }

    private func finish() {
        let w = waiter
        waiter = nil
        w?.resume()
    }
}

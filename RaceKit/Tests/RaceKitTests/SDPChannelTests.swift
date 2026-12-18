import Testing
@testable import RaceKit

/// RFCOMM channel from an SDP record (the macOS Handsfree-channel pitfall AirReps Studio found).
struct SDPChannelTests {
    static let l2cap: [UInt8] = [0, 0, 0, 0x01, 0, 0, 0x10, 0, 0x80, 0, 0, 0x80, 0x5F, 0x9B, 0x34, 0xFB]
    static let rfcomm = SDPChannel.rfcommUUID
    /// Shares RFCOMM's first four bytes but is a vendor UUID.
    static let vendor: [UInt8] = [0, 0, 0, 0x03, 0x12, 0x34, 0x56, 0x78, 0, 0, 0, 0, 0, 0, 0, 0x01]

    @Test func recordWinsOverTheSystemValue() {
        let d = [SDPChannel.Descriptor(uuid: Self.l2cap, value: nil), .init(uuid: Self.rfcomm, value: 3)]
        #expect(SDPChannel.resolve(d) { 1 } == 3)
    }

    @Test func systemValueOnlyWithoutRFCOMMInTheRecord() {
        #expect(SDPChannel.resolve([.init(uuid: Self.l2cap, value: nil)]) { 5 } == 5)
        #expect(SDPChannel.resolve([]) { 0 } == nil)
        #expect(SDPChannel.resolve([]) { nil } == nil)
    }

    @Test func invalidOrAmbiguousGivesNoChannel() {
        #expect(SDPChannel.resolve([.init(uuid: Self.rfcomm, value: nil)]) { 1 } == nil)
        #expect(SDPChannel.resolve([.init(uuid: Self.rfcomm, value: 31)]) { 1 } == nil)
        #expect(SDPChannel.resolve([.init(uuid: Self.rfcomm, value: 3), .init(uuid: Self.rfcomm, value: 4)]) { 1 } == nil)
    }

    @Test func vendorUUIDIsNotRFCOMM() {
        #expect(SDPChannel.resolve([.init(uuid: Self.vendor, value: 9)]) { 2 } == 2)
    }
}

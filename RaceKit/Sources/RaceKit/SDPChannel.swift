import Foundation
#if os(macOS)
@preconcurrency import IOBluetooth
#endif

/// The RFCOMM channel of an SDP service record, read from the record itself. On some Macs IOBluetooth's own
/// `getRFCOMMChannelID` gives the Handsfree channel (1) instead of the selected service's channel, so bytes meant for
/// SPP would go to HFP (found by AirReps Studio, macOS bridge, v1.13.1). The ProtocolDescriptorList (attribute 4) is
/// authoritative when it names RFCOMM; the system value is only used when it does not, and an ambiguous or invalid
/// entry gives no channel at all. The channel opened is checked against this one before anything is sent.
public enum SDPChannel {
    /// RFCOMM's UUID (0x0003) on the Bluetooth base UUID, all 16 bytes: a vendor UUID can share the first four.
    static let rfcommUUID: [UInt8] = [0, 0, 0, 0x03, 0, 0, 0x10, 0, 0x80, 0, 0, 0x80, 0x5F, 0x9B, 0x34, 0xFB]

    /// One protocol descriptor: its UUID (16 bytes) and the number after it, if any.
    public struct Descriptor: Sendable, Equatable {
        public let uuid: [UInt8]
        public let value: Int?
        public init(uuid: [UInt8], value: Int?) {
            self.uuid = uuid
            self.value = value
        }
    }

    /// The channel the descriptors name. RFCOMM listed: exactly one entry with a channel 1–30, else nil. Not listed:
    /// `fallback` (the system's value), also only 1–30.
    public static func resolve(_ descriptors: [Descriptor], fallback: () -> Int?) -> UInt8? {
        let rfcomm = descriptors.filter { $0.uuid == rfcommUUID }
        if rfcomm.isEmpty {
            guard let ch = fallback(), (1...30).contains(ch) else { return nil }
            return UInt8(ch)
        }
        guard rfcomm.count == 1, let ch = rfcomm[0].value, (1...30).contains(ch) else { return nil }
        return UInt8(ch)
    }

    #if os(macOS)
    /// The RFCOMM channel of `record`, or nil when the record names none or an ambiguous one.
    public static func rfcomm(_ record: IOBluetoothSDPServiceRecord) -> BluetoothRFCOMMChannelID? {
        let outer = record.getAttributeDataElement(4)?.getArrayValue() as? [IOBluetoothSDPDataElement] ?? []
        let descriptors = outer.compactMap { proto -> Descriptor? in
            guard let inner = proto.getArrayValue() as? [IOBluetoothSDPDataElement],
                  let uuid = inner.first?.getUUIDValue()?.getWithLength(16),
                  uuid.length == 16 else { return nil }
            let bytes = [UInt8](UnsafeRawBufferPointer(start: uuid.bytes, count: 16))
            return Descriptor(uuid: bytes, value: inner.count >= 2 ? inner[1].getNumberValue()?.intValue : nil)
        }
        return resolve(descriptors) {
            var ch: BluetoothRFCOMMChannelID = 0
            return record.getRFCOMMChannelID(&ch) == kIOReturnSuccess ? Int(ch) : nil
        }
    }
    #endif
}

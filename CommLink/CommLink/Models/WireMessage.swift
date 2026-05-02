import Foundation

enum WireMessageType: UInt8 {
    case hello = 1
    case audioStart = 2
    case audioFrame = 3
    case audioEnd = 4
    case alert = 5
    case channelJoin = 6
    case channelLeave = 7
}

/// Length-prefixed binary frame format used over UDP/TCP.
///
/// Layout:
/// - 1 byte: type
/// - 16 bytes: peer UUID (raw)
/// - 2 bytes: channelName length (big-endian)
/// - N bytes: channelName UTF-8
/// - 4 bytes: payload length (big-endian)
/// - M bytes: payload (PCM 16-bit mono @ 16kHz, or empty)
struct WireMessage {
    let type: WireMessageType
    let peerID: UUID
    let channel: String
    let payload: Data

    func encode() -> Data {
        var out = Data()
        out.append(type.rawValue)
        out.append(peerID.uuidData)
        let nameData = channel.data(using: .utf8) ?? Data()
        var nameLen = UInt16(nameData.count).bigEndian
        out.append(Data(bytes: &nameLen, count: 2))
        out.append(nameData)
        var payloadLen = UInt32(payload.count).bigEndian
        out.append(Data(bytes: &payloadLen, count: 4))
        out.append(payload)
        return out
    }

    static func decode(_ raw: Data) -> WireMessage? {
        // Normalize to a 0-indexed Data and use absolute byte offsets.
        let data = Data(raw)
        guard data.count >= 1 + 16 + 2 + 4 else { return nil }
        var idx = 0
        guard let type = WireMessageType(rawValue: data[idx]) else { return nil }
        idx += 1
        let uuidData = data.subdata(in: idx..<(idx + 16))
        guard let peerID = UUID(uuidData: uuidData) else { return nil }
        idx += 16
        let nameLen = Int(readUInt16(data, at: idx))
        idx += 2
        guard data.count >= idx + nameLen + 4 else { return nil }
        let channelName = String(data: data.subdata(in: idx..<(idx + nameLen)), encoding: .utf8) ?? ""
        idx += nameLen
        let payloadLen = Int(readUInt32(data, at: idx))
        idx += 4
        guard data.count >= idx + payloadLen else { return nil }
        let payload = data.subdata(in: idx..<(idx + payloadLen))
        return WireMessage(type: type, peerID: peerID, channel: channelName, payload: payload)
    }

    /// Read a big-endian UInt16 from a byte offset without alignment assumptions.
    private static func readUInt16(_ data: Data, at offset: Int) -> UInt16 {
        let hi = UInt16(data[offset])
        let lo = UInt16(data[offset + 1])
        return (hi << 8) | lo
    }

    /// Read a big-endian UInt32 from a byte offset without alignment assumptions.
    private static func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        let b0 = UInt32(data[offset])
        let b1 = UInt32(data[offset + 1])
        let b2 = UInt32(data[offset + 2])
        let b3 = UInt32(data[offset + 3])
        return (b0 << 24) | (b1 << 16) | (b2 << 8) | b3
    }
}

extension UUID {
    var uuidData: Data {
        var u = self.uuid
        return withUnsafeBytes(of: &u) { Data($0) }
    }

    init?(uuidData: Data) {
        guard uuidData.count == 16 else { return nil }
        let bytes = [UInt8](uuidData)
        let tuple: uuid_t = (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        )
        self.init(uuid: tuple)
    }
}

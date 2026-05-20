import Foundation
import Network

struct Peer: Identifiable, Hashable {
    let id: String
    var displayName: String
    var endpoint: NWEndpoint
    var lastSeen: Date

    static func == (lhs: Peer, rhs: Peer) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

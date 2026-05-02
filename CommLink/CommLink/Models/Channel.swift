import Foundation

final class Channel: ObservableObject, Identifiable, Hashable {
    let id: String
    @Published var name: String
    @Published var members: Set<String> = []
    @Published var speakingPeerID: String?
    @Published var lastAlertAt: Date?
    @Published var isJoined: Bool = false

    init(id: String = UUID().uuidString, name: String) {
        self.id = id
        self.name = name
    }

    static func == (lhs: Channel, rhs: Channel) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

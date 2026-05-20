import Foundation
import Network
import Combine
import os

/// Advertises this device on the local network and discovers other Teleppathy peers
/// using a Bonjour service type of `_teleppathy._udp.`. Each device runs both an
/// `NWListener` (advertising) and an `NWBrowser` (discovering).
final class DiscoveryService: ObservableObject {
    static let serviceType = "_teleppathy._udp."
    static let serviceDomain = "local."

    @Published private(set) var peers: [Peer] = []
    @Published private(set) var isRunning: Bool = false

    let localPeerID: UUID = {
        if let stored = UserDefaults.standard.string(forKey: "localPeerID"),
           let uuid = UUID(uuidString: stored) {
            return uuid
        }
        let new = UUID()
        UserDefaults.standard.set(new.uuidString, forKey: "localPeerID")
        return new
    }()

    private let log = Logger(subsystem: "com.teleppathy.app", category: "Discovery")
    private let queue = DispatchQueue(label: "teleppathy.discovery")
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var connections: [String: NWConnection] = [:]
    private var displayName: String = "Crew"

    /// Called for every received WireMessage from any peer.
    var onMessage: ((WireMessage, NWConnection) -> Void)?

    func start(displayName: String) {
        guard !isRunning else { return }
        self.displayName = displayName
        startListener()
        startBrowser()
        isRunning = true
    }

    func stop() {
        listener?.cancel()
        browser?.cancel()
        connections.values.forEach { $0.cancel() }
        connections.removeAll()
        DispatchQueue.main.async { self.peers.removeAll() }
        isRunning = false
    }

    func updateDisplayName(_ name: String) {
        guard name != displayName else { return }
        displayName = name
        // Re-publish TXT record by restarting the listener.
        listener?.cancel()
        startListener()
    }

    private func startListener() {
        do {
            let params = NWParameters.udp
            params.includePeerToPeer = true
            let listener = try NWListener(using: params)
            let txt: NWTXTRecord = NWTXTRecord([
                "id": localPeerID.uuidString,
                "name": displayName
            ])
            listener.service = NWListener.Service(
                name: localPeerID.uuidString,
                type: DiscoveryService.serviceType,
                domain: DiscoveryService.serviceDomain,
                txtRecord: txt
            )
            listener.newConnectionHandler = { [weak self] conn in
                self?.attach(connection: conn, isInbound: true)
            }
            listener.stateUpdateHandler = { [weak self] state in
                self?.log.info("Listener state: \(String(describing: state))")
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            log.error("Listener failed: \(error.localizedDescription)")
        }
    }

    private func startBrowser() {
        let params = NWParameters.udp
        params.includePeerToPeer = true
        let browser = NWBrowser(
            for: .bonjourWithTXTRecord(type: DiscoveryService.serviceType, domain: DiscoveryService.serviceDomain),
            using: params
        )
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            self?.handleBrowseResults(results)
        }
        browser.stateUpdateHandler = { [weak self] state in
            self?.log.info("Browser state: \(String(describing: state))")
        }
        browser.start(queue: queue)
        self.browser = browser
    }

    private func handleBrowseResults(_ results: Set<NWBrowser.Result>) {
        var seenIDs = Set<String>()
        var newPeers: [Peer] = []

        for result in results {
            guard case let .bonjour(txt) = result.metadata else { continue }
            let id = txt["id"] ?? ""
            let name = txt["name"] ?? "Crew"
            guard !id.isEmpty, id != localPeerID.uuidString else { continue }
            seenIDs.insert(id)

            newPeers.append(Peer(
                id: id,
                displayName: name,
                endpoint: result.endpoint,
                lastSeen: Date()
            ))

            if connections[id] == nil {
                connectTo(endpoint: result.endpoint, peerID: id)
            }
        }

        DispatchQueue.main.async {
            self.peers = newPeers.sorted { $0.displayName < $1.displayName }
        }

        // Drop connections to peers no longer visible.
        for (id, conn) in connections where !seenIDs.contains(id) {
            conn.cancel()
            connections.removeValue(forKey: id)
        }
    }

    private func connectTo(endpoint: NWEndpoint, peerID: String) {
        let params = NWParameters.udp
        params.includePeerToPeer = true
        let conn = NWConnection(to: endpoint, using: params)
        attach(connection: conn, isInbound: false, peerID: peerID)
        conn.start(queue: queue)
    }

    private func attach(connection: NWConnection, isInbound: Bool, peerID: String? = nil) {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.log.info("Connection ready (inbound=\(isInbound))")
            case .failed(let err), .waiting(let err):
                self?.log.error("Connection error: \(err.localizedDescription)")
            case .cancelled:
                if let id = peerID { self?.connections.removeValue(forKey: id) }
            default: break
            }
        }
        if let id = peerID { connections[id] = connection }
        receiveLoop(on: connection)
        if isInbound { connection.start(queue: queue) }
    }

    private func receiveLoop(on connection: NWConnection) {
        connection.receiveMessage { [weak self] data, _, _, error in
            if let data = data, let msg = WireMessage.decode(data) {
                self?.onMessage?(msg, connection)
                // Track inbound connection by peer ID once we know it.
                if self?.connections[msg.peerID.uuidString] == nil {
                    self?.connections[msg.peerID.uuidString] = connection
                }
            }
            if error == nil {
                self?.receiveLoop(on: connection)
            }
        }
    }

    /// Broadcast a message to every known peer. Safe to call from any thread —
    /// the actual send is serialized on the discovery queue, where `connections`
    /// is otherwise exclusively mutated.
    func broadcast(_ message: WireMessage) {
        let data = message.encode()
        queue.async { [weak self] in
            guard let self = self else { return }
            for conn in self.connections.values where conn.state == .ready {
                conn.send(content: data, completion: .idempotent)
            }
        }
    }
}

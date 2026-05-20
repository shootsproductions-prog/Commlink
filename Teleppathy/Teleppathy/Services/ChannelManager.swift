import Foundation
import Combine
import UIKit
import AudioToolbox

/// Owns the user's channels, the active "transmitting" channel, and the wiring
/// between discovery, audio, and volume button services. SwiftUI observes this
/// directly via `@EnvironmentObject`. UI-mutating methods must be called on the
/// main queue (the audio capture callback is hopped onto main internally).
final class ChannelManager: ObservableObject {
    @Published private(set) var channels: [Channel] = []
    @Published private(set) var activeChannel: Channel?
    @Published private(set) var isTransmitting: Bool = false

    private weak var settings: AppSettings?
    private weak var discovery: DiscoveryService?
    private let audio = AudioService()
    private let volume = VolumeButtonService()

    /// Snapshot of the channel currently being transmitted on. Captured at
    /// `beginTransmit()` so the audio callback (called on the audio thread)
    /// can broadcast without touching MainActor state.
    private var txChannelName: String?

    private var cancellables = Set<AnyCancellable>()
    private var speakerResetWork: [String: DispatchWorkItem] = [:]

    func bind(settings: AppSettings, discovery: DiscoveryService) {
        self.settings = settings
        self.discovery = discovery

        do { try audio.configure() } catch {
            print("Audio configure failed: \(error)")
        }

        audio.onCapturedFrame = { [weak self] data in
            self?.handleCapturedFrame(data)
        }

        discovery.onMessage = { [weak self] msg, _ in
            DispatchQueue.main.async {
                self?.handleIncoming(msg)
            }
        }

        volume.onVolumeDownPressed = { [weak self] in
            DispatchQueue.main.async { self?.beginTransmit() }
        }
        volume.onVolumeDownReleased = { [weak self] in
            DispatchQueue.main.async { self?.endTransmit() }
        }
        volume.onVolumeUpPressed = { [weak self] in
            DispatchQueue.main.async { self?.sendAlert() }
        }
        volume.start()

        loadPersistedChannels()
    }

    // MARK: - Channel CRUD

    func createOrJoin(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let existing = channels.first(where: { $0.name == trimmed }) {
            join(existing)
            return
        }
        let channel = Channel(name: trimmed)
        channel.isJoined = true
        channels.append(channel)
        if activeChannel == nil { activeChannel = channel }
        announceJoin(channel)
        persist()
    }

    func leave(_ channel: Channel) {
        announceLeave(channel)
        channels.removeAll { $0.id == channel.id }
        if activeChannel?.id == channel.id {
            activeChannel = channels.first
        }
        persist()
    }

    func join(_ channel: Channel) {
        if !channels.contains(where: { $0.id == channel.id }) {
            channels.append(channel)
        }
        channel.isJoined = true
        activeChannel = channel
        announceJoin(channel)
        persist()
    }

    func setActive(_ channel: Channel) {
        activeChannel = channel
    }

    func reorder(from source: IndexSet, to destination: Int) {
        channels.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    func move(channelID: String, toIndex: Int) {
        guard let from = channels.firstIndex(where: { $0.id == channelID }) else { return }
        let target = max(0, min(toIndex, channels.count - 1))
        if from == target { return }
        let item = channels.remove(at: from)
        channels.insert(item, at: target)
        persist()
    }

    // MARK: - Transmit / Alert

    func beginTransmit() {
        guard !isTransmitting else { return }
        guard let channel = activeChannel else { return }
        guard settings?.micMuted == false else { return }
        isTransmitting = true
        txChannelName = channel.name
        audio.startCapture()
        sendControl(type: .audioStart, channel: channel.name)
    }

    func endTransmit() {
        guard isTransmitting else { return }
        isTransmitting = false
        audio.stopCapture()
        let name = txChannelName
        txChannelName = nil
        if let name { sendControl(type: .audioEnd, channel: name) }
    }

    func sendAlert() {
        guard let channel = activeChannel else { return }
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        sendControl(type: .alert, channel: channel.name)
        channel.lastAlertAt = Date()
    }

    // MARK: - Wire I/O

    /// Called from the audio capture thread. Reads only the captured snapshot
    /// (`txChannelName`) and the (thread-safe) discovery service, so it does
    /// not touch published main-thread state.
    private func handleCapturedFrame(_ data: Data) {
        guard let name = txChannelName,
              let discovery = discovery else { return }
        let msg = WireMessage(
            type: .audioFrame,
            peerID: discovery.localPeerID,
            channel: name,
            payload: data
        )
        discovery.broadcast(msg)
    }

    private func handleIncoming(_ msg: WireMessage) {
        let peerKey = msg.peerID.uuidString
        guard let channel = channels.first(where: { $0.name == msg.channel && $0.isJoined }) else {
            return
        }
        switch msg.type {
        case .audioStart:
            channel.members.insert(peerKey)
            channel.speakingPeerID = peerKey
            scheduleSpeakerClear(for: channel, peer: peerKey, after: 1.5)
        case .audioFrame:
            channel.speakingPeerID = peerKey
            scheduleSpeakerClear(for: channel, peer: peerKey, after: 0.6)
            if settings?.silentMode != true {
                audio.play(pcm: msg.payload)
            }
        case .audioEnd:
            if channel.speakingPeerID == peerKey { channel.speakingPeerID = nil }
        case .alert:
            triggerAlertHaptic()
            channel.lastAlertAt = Date()
        case .channelJoin:
            channel.members.insert(peerKey)
        case .channelLeave:
            channel.members.remove(peerKey)
        case .hello:
            break
        }
    }

    private func sendControl(type: WireMessageType, channel name: String, payload: Data = Data()) {
        guard let discovery = discovery else { return }
        let msg = WireMessage(
            type: type,
            peerID: discovery.localPeerID,
            channel: name,
            payload: payload
        )
        discovery.broadcast(msg)
    }

    private func announceJoin(_ channel: Channel) {
        sendControl(type: .channelJoin, channel: channel.name)
    }

    private func announceLeave(_ channel: Channel) {
        sendControl(type: .channelLeave, channel: channel.name)
    }

    private func triggerAlertHaptic() {
        let notif = UINotificationFeedbackGenerator()
        notif.notificationOccurred(.warning)
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
    }

    private func scheduleSpeakerClear(for channel: Channel, peer: String, after seconds: TimeInterval) {
        let key = "\(channel.id):\(peer)"
        speakerResetWork[key]?.cancel()
        let work = DispatchWorkItem { [weak channel] in
            guard let channel = channel else { return }
            if channel.speakingPeerID == peer {
                channel.speakingPeerID = nil
            }
        }
        speakerResetWork[key] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    // MARK: - Persistence

    private func persist() {
        let names = channels.map { $0.name }
        settings?.channelOrder = names
    }

    private func loadPersistedChannels() {
        guard let names = settings?.channelOrder, !names.isEmpty else { return }
        for name in names {
            if !channels.contains(where: { $0.name == name }) {
                let ch = Channel(name: name)
                ch.isJoined = true
                channels.append(ch)
            }
        }
        activeChannel = channels.first
    }
}

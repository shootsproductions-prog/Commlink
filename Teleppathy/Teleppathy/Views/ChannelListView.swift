import SwiftUI
import UniformTypeIdentifiers

struct ChannelListView: View {
    @EnvironmentObject var manager: ChannelManager

    var body: some View {
        if manager.channels.isEmpty {
            emptyState
        } else {
            List {
                ForEach(manager.channels) { channel in
                    ChannelRow(channel: channel)
                        .onDrag {
                            NSItemProvider(object: channel.id as NSString)
                        }
                        .onDrop(of: [UTType.text], delegate: ChannelDropDelegate(
                            target: channel,
                            manager: manager
                        ))
                }
                .onMove { from, to in manager.reorder(from: from, to: to) }
                .onDelete { idx in
                    idx.map { manager.channels[$0] }.forEach { manager.leave($0) }
                }
            }
            .listStyle(.insetGrouped)
            .toolbar { EditButton() }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("No channels yet")
                .font(.headline)
            Text("Tap + to create or join a channel.\nDevices on the same Wi-Fi auto-discover.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

struct ChannelRow: View {
    @EnvironmentObject var manager: ChannelManager
    @ObservedObject var channel: Channel

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(isActive ? Color.accentColor : Color.gray.opacity(0.2))
                    .frame(width: 36, height: 36)
                Image(systemName: "dot.radiowaves.left.and.right")
                    .foregroundStyle(isActive ? .white : .primary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(channel.name).font(.headline)
                HStack(spacing: 6) {
                    if let speaker = channel.speakingPeerID {
                        speakingIndicator
                        Text("Speaking: \(speaker.prefix(6))…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if !channel.members.isEmpty {
                        Text("\(channel.members.count) member\(channel.members.count == 1 ? "" : "s")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Idle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            if let alert = channel.lastAlertAt, Date().timeIntervalSince(alert) < 3 {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { manager.setActive(channel) }
        .padding(.vertical, 4)
    }

    private var isActive: Bool { manager.activeChannel?.id == channel.id }

    private var speakingIndicator: some View {
        HStack(spacing: 2) {
            ForEach(0..<3) { i in
                Capsule()
                    .fill(Color.green)
                    .frame(width: 3, height: 8 + CGFloat(i % 2) * 4)
                    .scaleEffect(y: 1, anchor: .center)
                    .animation(
                        .easeInOut(duration: 0.5)
                            .repeatForever()
                            .delay(Double(i) * 0.1),
                        value: channel.speakingPeerID
                    )
            }
        }
    }
}

struct ChannelDropDelegate: DropDelegate {
    let target: Channel
    let manager: ChannelManager

    func performDrop(info: DropInfo) -> Bool {
        guard let item = info.itemProviders(for: [UTType.text]).first else { return false }
        item.loadObject(ofClass: NSString.self) { reading, _ in
            guard let id = reading as? String else { return }
            DispatchQueue.main.async {
                guard let toIndex = manager.channels.firstIndex(where: { $0.id == target.id }) else { return }
                manager.move(channelID: id, toIndex: toIndex)
            }
        }
        return true
    }
}

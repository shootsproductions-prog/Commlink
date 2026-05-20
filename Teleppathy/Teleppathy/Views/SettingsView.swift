import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var discovery: DiscoveryService
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Identity") {
                    TextField("Display name", text: $settings.displayName)
                        .textInputAutocapitalization(.words)
                    LabeledContent("Device ID") {
                        Text(discovery.localPeerID.uuidString.prefix(8) + "…")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Audio") {
                    Toggle("Mute microphone", isOn: $settings.micMuted)
                    Toggle("Silent mode (vibrate only)", isOn: $settings.silentMode)
                }
                Section("Peers on this Wi-Fi (\(discovery.peers.count))") {
                    if discovery.peers.isEmpty {
                        Text("No peers visible yet. Make sure other devices are on the same Wi-Fi network with Teleppathy open.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(discovery.peers) { peer in
                            HStack {
                                Image(systemName: "person.fill")
                                Text(peer.displayName)
                                Spacer()
                                Text(peer.id.prefix(6))
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section {
                    Text("Teleppathy uses Bonjour on the local network. The volume-down button is push-to-talk; volume-up sends a vibration alert to everyone on the active channel.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: { Text("About") }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

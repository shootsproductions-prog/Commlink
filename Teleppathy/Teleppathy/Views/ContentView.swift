import SwiftUI

struct ContentView: View {
    @EnvironmentObject var manager: ChannelManager
    @EnvironmentObject var discovery: DiscoveryService
    @State private var showingSettings = false
    @State private var showingNewChannel = false
    @State private var newChannelName = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ChannelListView()
                Divider()
                TransmitBar()
            }
            .navigationTitle("Teleppathy")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingSettings = true } label: {
                        Image(systemName: "gear")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingNewChannel = true } label: {
                        Image(systemName: "plus")
                    }
                }
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(discovery.peers.isEmpty ? Color.orange : Color.green)
                            .frame(width: 8, height: 8)
                        Text("\(discovery.peers.count) on network")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .sheet(isPresented: $showingSettings) { SettingsView() }
            .alert("New channel", isPresented: $showingNewChannel) {
                TextField("Channel name", text: $newChannelName)
                Button("Cancel", role: .cancel) { newChannelName = "" }
                Button("Create") {
                    manager.createOrJoin(newChannelName)
                    newChannelName = ""
                }
            } message: {
                Text("Anyone on the same Wi-Fi who joins a channel with this name will hear you.")
            }
        }
    }
}

import SwiftUI

@main
struct TeleppathyApp: App {
    @StateObject private var settings = AppSettings()
    @StateObject private var channelManager = ChannelManager()
    @StateObject private var discovery = DiscoveryService()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(settings)
                .environmentObject(channelManager)
                .environmentObject(discovery)
                .onAppear {
                    channelManager.bind(settings: settings, discovery: discovery)
                    discovery.start(displayName: settings.displayName)
                }
                .onChange(of: settings.displayName) { _, newName in
                    discovery.updateDisplayName(newName)
                }
        }
    }
}

import SwiftUI

struct TransmitBar: View {
    @EnvironmentObject var manager: ChannelManager
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(spacing: 8) {
            if let channel = manager.activeChannel {
                Text("Active: \(channel.name)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("No active channel")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                pttButton
                alertButton
            }
            .padding(.horizontal)

            HStack(spacing: 12) {
                Label(settings.micMuted ? "Mic muted" : "Mic on",
                      systemImage: settings.micMuted ? "mic.slash" : "mic")
                    .foregroundStyle(settings.micMuted ? .red : .green)
                if settings.silentMode {
                    Label("Silent", systemImage: "bell.slash").foregroundStyle(.orange)
                }
                Spacer()
                Text("Vol \u{2193} = PTT • Vol \u{2191} = Alert")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
            .padding(.horizontal)
        }
        .padding(.vertical, 12)
        .background(.thinMaterial)
    }

    private var pttButton: some View {
        Button {} label: {
            HStack {
                Image(systemName: manager.isTransmitting ? "waveform" : "mic.fill")
                Text(manager.isTransmitting ? "Transmitting…" : "Hold to Talk")
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding()
            .background(manager.isTransmitting ? Color.red : Color.accentColor)
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !manager.isTransmitting { manager.beginTransmit() }
                }
                .onEnded { _ in manager.endTransmit() }
        )
        .disabled(manager.activeChannel == nil || settings.micMuted)
    }

    private var alertButton: some View {
        Button { manager.sendAlert() } label: {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title2)
                .padding()
                .background(Color.yellow)
                .foregroundStyle(.black)
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .disabled(manager.activeChannel == nil)
    }
}

# Teleppathy

Local Wi-Fi push-to-talk for production crews. iOS prototype.

No bulky over-the-head gear — just a sleek Bluetooth headphone and an
iPhone in your pocket. Teleppathy turns iPhones (or iPads) on the same
Wi-Fi into a multi-channel PTT radio. Devices auto-discover each other
via Bonjour, voice flows over the local network, and the hardware
volume buttons act as PTT and alert.

## Features

- **Auto-discovery** — `_teleppathy._udp.` Bonjour service. No server, no login.
- **Named channels** — create or join by name; everyone with the same name
  on the LAN is in the same channel. Join multiple channels at once.
- **Volume-down = push-to-talk** — hold to transmit, release to stop.
- **Volume-up = alert** — vibrates every device on the active channel.
- **Drag-and-drop reordering** — long-press any channel and drop on another
  to swap positions. Order persists across launches.
- **Speaking indicator** — animated waveform on the row of whoever's talking.
- **Settings** — display name, mic mute, silent mode (vibrate-only).

## Project layout

```
Teleppathy/
├── Teleppathy.xcodeproj
└── Teleppathy/
    ├── App/
    │   └── TeleppathyApp.swift        SwiftUI @main entry
    ├── Models/
    │   ├── AppSettings.swift          @AppStorage settings
    │   ├── Channel.swift              ObservableObject channel
    │   ├── Peer.swift                 Discovered peer
    │   └── WireMessage.swift          Binary frame format
    ├── Services/
    │   ├── DiscoveryService.swift     NWBrowser + NWListener
    │   ├── AudioService.swift         AVAudioEngine capture/playback
    │   ├── VolumeButtonService.swift  KVO on outputVolume
    │   └── ChannelManager.swift       Glue + transmit state
    ├── Views/
    │   ├── ContentView.swift          Top-level
    │   ├── ChannelListView.swift      List + drag/drop
    │   ├── TransmitBar.swift          PTT + alert buttons
    │   └── SettingsView.swift
    └── Resources/
        ├── Info.plist
        └── Teleppathy.entitlements
```

## Build & run

Requires **Xcode 15+** and **iOS 17+** on device. The Bonjour KVO
volume-button trick does not work in the simulator — you need real
hardware.

1. Open `Teleppathy/Teleppathy.xcodeproj` in Xcode.
2. Set your **Development Team** under *Signing & Capabilities* on the
   `Teleppathy` target. The bundle identifier is
   `com.teleppathy.Teleppathy`; change it if that's already taken on
   your team.
3. Plug in two iPhones (or run on one phone + ask a teammate to install).
4. Make sure both are on the same Wi-Fi.
5. Build and run. On first launch grant **microphone** and **local
   network** permissions.

## How it works

### Discovery
`DiscoveryService` advertises an `NWListener` of type `_teleppathy._udp.`
with a TXT record carrying a stable per-install UUID and the user's
display name. An `NWBrowser` watches for the same service type and
opens a UDP `NWConnection` to each new peer.

### Audio transport
Captured audio is 16-bit mono PCM @ 16 kHz, packed in 20 ms frames
(~640 bytes payload). On a local Wi-Fi, this is comfortable — about
32 kB/s per active talker. For production-grade use you'd swap PCM
for Opus and add jitter buffering, but raw PCM keeps the prototype
debuggable and deterministic.

Each frame is wrapped in a `WireMessage` (`Models/WireMessage.swift`)
with a 1-byte type, the sender's UUID, the channel name, and the
payload, then sent on every active connection. Receivers filter by
channel.

### Volume buttons
`VolumeButtonService` KVO-observes `AVAudioSession.outputVolume`. Any
change is interpreted as a button event:

- **Decrease → PTT down.** A debounce timer fires PTT-up after the user
  stops pressing (volume keys don't emit a release event).
- **Increase → alert.** Sent immediately.

After each press the volume is silently restored to 0.5 via an
off-screen `MPVolumeView`, so the user neither sees the OS HUD nor
actually changes loudness.

This is foreground-only. To get background / lock-screen PTT on a
shipping app, port the volume trigger to Apple's **PushToTalk**
framework (iOS 16+) and gate transmissions through PTChannelManager.

### Threading
- `ChannelManager` is the SwiftUI source of truth and lives on the main
  queue.
- Discovery callbacks hop to main before mutating channels.
- Audio capture runs on the audio thread; it reads only a snapshot of
  the active-channel name (`txChannelName`), avoiding cross-actor
  access.

## Known limitations (prototype)

- No encryption — voice is in the clear on your LAN.
- No jitter buffer — small Wi-Fi hiccups cause audible glitches.
- Doesn't multicast: each frame is unicast to every known peer. Fine for
  a 5-10 person crew; not for stadiums.
- Volume-button trick is foreground-only.
- No iPad keyboard shortcuts yet.

## Roadmap

- [ ] PushToTalk framework integration for background PTT
- [ ] Opus codec via `AVAudioConverter` AAC fallback
- [ ] Multicast / broadcast for large crews
- [ ] End-to-end channel encryption (libsodium box, channel-name-derived key)
- [ ] iPad split view + keyboard PTT
- [ ] Watch companion

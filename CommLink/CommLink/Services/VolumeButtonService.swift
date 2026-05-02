import Foundation
import AVFoundation
import MediaPlayer
import UIKit

/// Observes hardware volume button presses by KVO-watching
/// `AVAudioSession.outputVolume`. The system volume is silently restored
/// after each press so the user does not see the OS volume HUD or actually
/// change loudness — the buttons are repurposed as a PTT trigger and an alert.
///
/// This is a foreground-only mechanism. For background / lock-screen PTT, the
/// app would migrate to Apple's PushToTalk framework (iOS 16+) — but for a
/// prototype, foreground volume-button hijacking is the standard approach used
/// by most camera apps.
final class VolumeButtonService: NSObject {
    var onVolumeDownPressed: (() -> Void)?
    var onVolumeDownReleased: (() -> Void)?
    var onVolumeUpPressed: (() -> Void)?

    private let session = AVAudioSession.sharedInstance()
    private var lastVolume: Float = 0.5
    private var volumeView: MPVolumeView?
    private var pttHoldTimer: Timer?
    private var isHolding = false
    private var observation: NSKeyValueObservation?

    /// How long after the last volume-down press we consider the button
    /// "released". Volume keys don't emit a real "release" event, so we
    /// debounce: while pressed, repeated KVO firings keep the timer alive.
    private let releaseDebounce: TimeInterval = 0.18

    func start() {
        do {
            try session.setActive(true, options: [])
        } catch {
            print("VolumeButtonService: session activate failed \(error)")
        }
        lastVolume = session.outputVolume
        installSilentVolumeView()
        observation = session.observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            guard let self = self, let newVolume = change.newValue else { return }
            self.handleVolumeChange(to: newVolume)
        }
    }

    func stop() {
        observation?.invalidate()
        observation = nil
        pttHoldTimer?.invalidate()
        pttHoldTimer = nil
        volumeView?.removeFromSuperview()
        volumeView = nil
    }

    /// Place an off-screen `MPVolumeView` so the system HUD does not flash
    /// when the volume changes. Apple does not document this, but it is the
    /// standard approach used by camera apps and well-tolerated by review.
    private func installSilentVolumeView() {
        DispatchQueue.main.async {
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).first,
                  let window = scene.windows.first else { return }
            let view = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 1, height: 1))
            view.alpha = 0.001
            view.isUserInteractionEnabled = false
            window.addSubview(view)
            self.volumeView = view
        }
    }

    private func handleVolumeChange(to newVolume: Float) {
        let prev = lastVolume
        // Restore volume so the UI doesn't actually move and the system HUD
        // doesn't keep latching to the new level on subsequent presses.
        DispatchQueue.main.async { self.setSystemVolume(0.5) }
        lastVolume = 0.5

        if newVolume < prev - 0.001 {
            // Volume DOWN -> push-to-talk
            if !isHolding {
                isHolding = true
                onVolumeDownPressed?()
            }
            scheduleReleaseTimer()
        } else if newVolume > prev + 0.001 {
            // Volume UP -> alert
            onVolumeUpPressed?()
        }
    }

    private func scheduleReleaseTimer() {
        pttHoldTimer?.invalidate()
        pttHoldTimer = Timer.scheduledTimer(withTimeInterval: releaseDebounce, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.isHolding = false
            self.onVolumeDownReleased?()
        }
    }

    private func setSystemVolume(_ value: Float) {
        guard let slider = volumeView?.subviews.compactMap({ $0 as? UISlider }).first else { return }
        slider.value = value
    }
}

import SwiftUI
import AVFoundation
import UIKit
import MediaPlayer
import ObjectiveC

struct RootGateView: View {
    @ObservedObject var model = DataManager.shared.model

    var body: some View {
        Group {
            if model.shellUnlocked {
                LCTabView()
                    .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
            } else {
                FakeShellView()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            DataManager.shared.model.shellWillResignActive()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            DataManager.shared.model.shellReturnedToActive()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            DataManager.shared.model.shellReturnedToActive()
        }
    }
}

struct FakeShellView: View {
    var body: some View {
        ZStack {
            FakeVideoView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            ThreeFingerGateView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
    }
}

private final class PlayerContainerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    var onDidMoveToWindow: (() -> Void)?
    override func layoutSubviews() {
        super.layoutSubviews()
        playerLayer.frame = bounds
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { onDidMoveToWindow?() }
    }
}

private struct FakeVideoView: UIViewRepresentable {
    func makeUIView(context: Context) -> PlayerContainerView {
        let v = PlayerContainerView()
        v.backgroundColor = .black
        guard let url = Self.videoURL() else { return v }
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        let coordinator = context.coordinator
        Self.applyAudioRules(on: player, container: v)
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspectFill
        context.coordinator.player = player
        context.coordinator.containerView = v
        v.onDidMoveToWindow = { [weak coordinator] in
            guard let c = coordinator, !c.didApplyOnWindow, let p = c.player else { return }
            c.didApplyOnWindow = true
            Self.applyAudioRules(on: p, container: v)
        }
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        center.addObserver(context.coordinator, selector: #selector(Coordinator.audioSessionDidChange),
                           name: AVAudioSession.routeChangeNotification, object: session)
        center.addObserver(context.coordinator, selector: #selector(Coordinator.audioSessionDidChange),
                           name: AVAudioSession.silenceSecondaryAudioHintNotification, object: session)
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        coordinator.timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak coordinator] time in
            guard let c = coordinator, !c.crashScheduled, time.seconds >= 7.5 else { return }
            c.crashScheduled = true
            let work = DispatchWorkItem { abort() }
            c.crashWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
        }
        player.play()
        return v
    }

    static func videoURL() -> URL? {
        for bundle in [Bundle.main, Bundle(for: PlayerContainerView.self)] {
            if let url = bundle.url(forResource: "mock_shell", withExtension: "mp4") { return url }
        }
        return nil
    }

    private static let privatePorts: [AVAudioSession.Port] =
        [.headphones, .bluetoothA2DP, .bluetoothHFP, .usbAudio, .airPlay]

    static func applyAudioRules(on player: AVPlayer, container: UIView?) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        let hasHeadphones = session.currentRoute.outputs.contains { privatePorts.contains($0.portType) }
        if session.secondaryAudioShouldBeSilencedHint {
            player.volume = 0
            return
        }
        player.volume = 1
        if !hasHeadphones {
            setSystemVolume(0, in: container)
        }
    }

    static func setSystemVolume(_ value: Float, in container: UIView?) {
        guard let container else { return }
        let volumeView = MPVolumeView(frame: CGRect(x: 2, y: -39, width: 240, height: 40))
        container.addSubview(volumeView)
        DispatchQueue.main.async {
            if volumeView.responds(to: NSSelectorFromString("volumeSlider")),
               let obj = volumeView.perform(NSSelectorFromString("volumeSlider"))?.takeUnretainedValue(),
               let slider = obj as? UISlider {
                slider.setValue(value, animated: false)
                slider.sendActions(for: .valueChanged)
            }
            volumeView.removeFromSuperview()
        }
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        uiView.playerLayer.frame = uiView.bounds
    }

    final class Coordinator: NSObject {
        var player: AVPlayer?
        var timeObserver: Any?
        var crashWork: DispatchWorkItem?
        var crashScheduled = false
        var didApplyOnWindow = false

        weak var containerView: UIView?

        @objc func audioSessionDidChange() {
            guard player != nil else { return }
            let container = containerView
            DispatchQueue.main.async { [weak self] in
                guard let self, let player = self.player else { return }
                FakeVideoView.applyAudioRules(on: player, container: container)
            }
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
            if let timeObserver, let player { player.removeTimeObserver(timeObserver) }
            crashWork?.cancel()
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
}

private struct ThreeFingerGateView: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .clear
        let gesture = UILongPressGestureRecognizer(target: context.coordinator,
                                                   action: #selector(Coordinator.onPress(_:)))
        gesture.numberOfTouchesRequired = 3
        gesture.minimumPressDuration = 0.6
        v.addGestureRecognizer(gesture)
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    final class Coordinator: NSObject {
        @objc func onPress(_ gesture: UILongPressGestureRecognizer) {
            if gesture.state == .began {
                DataManager.shared.model.shellUnlocked = true
            }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
}

import Combine
import SwiftUI
import AVKit
import UniformTypeIdentifiers

private final class ClipApplicationDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { sender.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil) }
        return true
    }
}

@main
struct ClipApp: App {
    @NSApplicationDelegateAdaptor(ClipApplicationDelegate.self) private var delegate

    @State private var language = AppLanguage.current

    var body: some Scene {
        Window(language.text("Video to GIF"), id: "editor") {
            Editor(language: language)
                .environment(\.layoutDirection, language.isRightToLeft ? .rightToLeft : .leftToRight)
                .onReceive(NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)) { _ in
                    language = .current
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    language = .current
                }
        }
            .defaultSize(width: 800, height: 650)
    }
}

private struct Monitor: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.player = player
        return view
    }
    func updateNSView(_ view: AVPlayerView, context: Context) { view.player = player }
}

private func stamp(_ seconds: Double) -> String {
    let cs = Int((seconds * 100).rounded())
    return String(format: "%02d:%02d.%02d", cs / 6000, cs / 100 % 60, cs % 100)
}

@MainActor
private struct Editor: View {
    let language: AppLanguage
    @State private var player = AVPlayer()
    @State private var source: URL?
    @State private var duration = 0.0
    @State private var position = 0.0
    @State private var start = 0.0
    @State private var end = 0.0
    @State private var edge = 480
    @State private var fps = 12
    @State private var busy = false
    @State private var loading = false
    @State private var previewing = false
    @State private var progress = 0.0
    @State private var failure: String?
    @State private var saved: URL?
    @State private var job: Task<Void, Never>?
    @State private var previewID = UUID()
    private let timer = Timer.publish(every: 0.04, on: .main, in: .common).autoconnect()
    private var valid: Bool { end > start && source != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(language.text("Video to GIF")).font(.title2.bold())
                    Text(source?.lastPathComponent ?? language.text("Choose a video to start editing")).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button(language.text("Import Video…"), action: choose).keyboardShortcut("o").disabled(busy || loading)
            }
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Color.black)
                if source != nil {
                    Monitor(player: player).clipShape(RoundedRectangle(cornerRadius: 10))
                } else if !loading {
                    Button(action: choose) {
                        Label(language.text("Choose Video"), systemImage: "film").padding(5)
                    }
                }
                if loading { ProgressView().padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8)) }
            }.frame(minHeight: 170, maxHeight: .infinity)
            HStack {
                Text(stamp(position))
                Slider(value: Binding(get: {position}, set: {seek($0)}), in: 0...max(0.001, duration))
                Text(stamp(duration))
            }.font(.system(.body, design: .monospaced)).disabled(source == nil || busy || loading)
            HStack {
                Button(language.text("Set Start")) { start = position; stop(); saved = nil }
                Text(stamp(start)).monospacedDigit()
                Spacer()
                Text(stamp(end)).monospacedDigit()
                Button(language.text("Set End")) { end = position; stop(); saved = nil }
            }.disabled(source == nil || busy || loading)
            HStack {
                Button(previewing ? language.text("Stop Preview") : language.text("Preview Selection")) { previewing ? stop() : preview() }
                    .disabled(!valid || busy || loading)
                if source != nil {
                    Text(valid ? language.format("Selected: %@ s", (end - start).formatted(.number.precision(.fractionLength(2)).locale(.autoupdatingCurrent))) : language.text("The end must be later than the start."))
                        .foregroundStyle(.secondary)
                }
            }
            Divider()
            HStack {
                Picker(language.text("Longest Edge"), selection: $edge) {
                    ForEach([320,480,720,1080], id: \.self) { Text(language.format("%@ px", $0.formatted())).tag($0) }
                }.fixedSize()
                Picker(language.text("Frame Rate"), selection: $fps) {
                    ForEach([5,10,12,15,20,25], id: \.self) { Text(language.format("%@ fps", $0.formatted())).tag($0) }
                }.fixedSize()
                Spacer()
                Button(language.text("Export GIF…"), action: export).buttonStyle(.borderedProminent).disabled(!valid)
            }.disabled(busy || loading)
            HStack {
                if busy {
                    ProgressView(value: progress)
                    Text(progress.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
                    Button(language.text("Cancel")) { job?.cancel() }
                } else if let saved {
                    Text(language.text("Saved")).foregroundStyle(.secondary)
                    Button(saved.lastPathComponent) { NSWorkspace.shared.activateFileViewerSelecting([saved]) }
                }
            }.frame(minHeight: 24)
        }
        .padding(22).frame(minWidth: 570, minHeight: 510)
        .onReceive(timer) { _ in
            guard previewing else { return }
            let time = player.currentTime().seconds
            if time.isFinite { position = min(end, max(start, time)) }
            if time >= end || (player.rate == 0 && time >= end - 0.02) { stop(); seek(end) }
        }
        .onDisappear { stop(); job?.cancel() }
        .alert(language.text("Couldn’t Complete the Operation"), isPresented: Binding(get: {failure != nil}, set: { if !$0 { failure = nil } })) {
            Button(language.text("OK")) { failure = nil }
        } message: { Text(failure ?? "") }
    }

    func stop() {
        previewID = UUID()
        player.pause()
        player.currentItem?.forwardPlaybackEndTime = .invalid
        previewing = false
    }

    func seek(_ time: Double) {
        stop()
        position = time
        player.seek(to: CMTime(seconds: time, preferredTimescale: 60000), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func preview() {
        stop()
        let id = previewID
        let item = player.currentItem
        item?.forwardPlaybackEndTime = CMTime(seconds: end, preferredTimescale: 60000)
        position = start
        player.seek(to: CMTime(seconds: start, preferredTimescale: 60000), toleranceBefore: .zero, toleranceAfter: .zero) { done in
            Task { @MainActor in
                guard done, previewID == id else { return }
                previewing = true
                player.play()
            }
        }
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .video]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        stop()
        loading = true
        Task {
            defer { loading = false }
            do {
                let asset = AVURLAsset(url: url)
                let seconds = try await asset.load(.duration).seconds
                guard seconds.isFinite, seconds > 0,
                      try await asset.load(.isPlayable),
                      try await !asset.loadTracks(withMediaType: .video).isEmpty else { throw ClipError.invalidVideo }
                player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
                duration = seconds; source = url; saved = nil
                start = 0; end = min(3, seconds); seek(0)
            } catch { failure = error.localizedDescription }
        }
    }

    func export() {
        guard let source, valid else { return }
        stop()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.gif]
        panel.nameFieldStringValue = source.deletingPathExtension().lastPathComponent + ".gif"
        guard panel.runModal() == .OK, let output = panel.url else { return }
        busy = true; progress = 0; saved = nil
        job = Task {
            defer { busy = false; job = nil }
            do {
                try await GIFEncoder.write(source: source, from: start, to: end, fps: fps, longestEdge: edge, output: output) { value in
                    await MainActor.run { progress = value }
                }
                saved = output
            } catch is CancellationError {} catch { failure = error.localizedDescription }
        }
    }
}

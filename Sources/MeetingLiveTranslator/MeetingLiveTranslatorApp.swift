import SwiftUI
import AppKit
import MeetingCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onWillTerminate: (@MainActor () -> Void)?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            if let window = sender.windows.first(where: { $0.canBecomeMain }) ?? sender.windows.first {
                if window.isMiniaturized {
                    window.deminiaturize(nil)
                }
                window.makeKeyAndOrderFront(nil)
            }
            sender.activate(ignoringOtherApps: true)
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            onWillTerminate?()
        }
    }
}

@main
struct MeetingLiveTranslatorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var settings: AppSettings
    @StateObject private var viewModel: MeetingSessionViewModel
    @State private var isMiniMode: Bool = false

    init() {
        #if DEBUG
        if let flagIdx = CommandLine.arguments.firstIndex(of: "--snapshot"),
           flagIdx + 1 < CommandLine.arguments.count {
            let outputDir = CommandLine.arguments[flagIdx + 1]
            MainActor.assumeIsolated {
                SnapshotRunner.run(outputDir: outputDir)
            }
            exit(0)
        }
        #endif

        let appSettings = AppSettings()
        _settings = StateObject(wrappedValue: appSettings)
        _viewModel = StateObject(wrappedValue: MeetingSessionViewModel(settings: appSettings))
    }

    var body: some Scene {
        Window("Meeting Live Translator", id: "main") {
            Group {
                if isMiniMode {
                    MiniSubtitleView(
                        viewModel: viewModel,
                        settings: settings,
                        isMiniMode: $isMiniMode
                    )
                    .frame(minWidth: 500, minHeight: 70)
                } else {
                    ContentView(
                        viewModel: viewModel,
                        settings: settings,
                        isMiniMode: $isMiniMode
                    )
                    .frame(minWidth: 920, minHeight: 620)
                }
            }
            .preferredColorScheme(.dark)
            .onAppear {
                let vm = viewModel
                appDelegate.onWillTerminate = { [weak vm] in
                    vm?.prepareForTermination()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                viewModel.prepareForTermination()
            }
            .background(
                WindowAccessor(
                    isMiniMode: isMiniMode,
                    fullModeAlwaysOnTop: settings.fullModeAlwaysOnTop,
                    hideFromScreenShare: settings.hideFromScreenShare,
                    fullModeOpacity: settings.fullModeOpacity,
                    miniOpacity: settings.miniOpacity,
                    onMainWindowClosed: { [weak vm = viewModel] in
                        vm?.prepareForTermination()
                    }
                )
            )
        }
        .defaultSize(width: 1120, height: 740)
        .commands {
            CommandMenu(settings.appLanguage.text("Chế độ hiển thị", "View Mode")) {
                Button(settings.appLanguage.text("Chuyển Full / Mini Subtitle", "Toggle Full / Mini Subtitle")) {
                    isMiniMode.toggle()
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
            }
        }
    }
}

struct WindowAccessor: NSViewRepresentable {
    let isMiniMode: Bool
    let fullModeAlwaysOnTop: Bool
    let hideFromScreenShare: Bool
    let fullModeOpacity: Double
    let miniOpacity: Double
    let onMainWindowClosed: () -> Void

    final class Coordinator {
        var lastAppliedMiniMode: Bool?
        var savedFullFrame: NSRect?
        var savedMiniFrame: NSRect?
        weak var observedWindow: NSWindow?
        var closeObserver: NSObjectProtocol?

        deinit {
            if let closeObserver {
                NotificationCenter.default.removeObserver(closeObserver)
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            applyWindowState(for: view.window, coordinator: context.coordinator)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            applyWindowState(for: nsView.window, coordinator: context.coordinator)
        }
    }

    private func applyWindowState(for window: NSWindow?, coordinator: Coordinator) {
        guard let window else { return }

        if coordinator.observedWindow !== window {
            if let existingObserver = coordinator.closeObserver {
                NotificationCenter.default.removeObserver(existingObserver)
                coordinator.closeObserver = nil
            }
            coordinator.observedWindow = window
            let closeHandler = onMainWindowClosed
            coordinator.closeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    closeHandler()
                }
                DispatchQueue.main.async {
                    let hasVisibleMain = NSApp.windows.contains { $0.isVisible && $0.canBecomeMain }
                    if !hasVisibleMain {
                        NSApp.terminate(nil)
                    }
                }
            }
        }

        window.appearance = NSAppearance(named: .darkAqua)

        let bgAlpha = isMiniMode ? miniOpacity : fullModeOpacity
        let isTransparent = bgAlpha < 0.99
        window.isOpaque = !isTransparent
        window.titlebarAppearsTransparent = isTransparent
        window.backgroundColor = isTransparent
            ? .clear
            : NSColor(red: 0.059, green: 0.067, blue: 0.082, alpha: 1.0)
        // Always keep window.alphaValue = 1.0 so buttons, labels, and text stay 100% crisp!
        window.alphaValue = 1.0

        let modeChanged = coordinator.lastAppliedMiniMode != isMiniMode

        if modeChanged {
            if let previousMode = coordinator.lastAppliedMiniMode {
                if previousMode {
                    coordinator.savedMiniFrame = window.frame
                } else {
                    coordinator.savedFullFrame = window.frame
                }
            }
            coordinator.lastAppliedMiniMode = isMiniMode

            if isMiniMode {
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
                window.styleMask.insert(.fullSizeContentView)
                window.standardWindowButton(.closeButton)?.isHidden = true
                window.standardWindowButton(.miniaturizeButton)?.isHidden = true
                window.standardWindowButton(.zoomButton)?.isHidden = true
                window.minSize = NSSize(width: 500, height: 70)
                let targetFrame: NSRect
                if let savedMini = coordinator.savedMiniFrame,
                   savedMini.height <= 130,
                   savedMini.width >= 500 {
                    targetFrame = savedMini
                } else {
                    let visible = (window.screen ?? NSScreen.main)?.visibleFrame
                        ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
                    let width: CGFloat = min(780, max(520, visible.width - 120))
                    let height: CGFloat = 84
                    let originX = visible.midX - width / 2
                    let originY = visible.minY + 28
                    targetFrame = NSRect(x: originX, y: originY, width: width, height: height)
                }
                window.setFrame(targetFrame, display: true, animate: true)
            } else {
                window.styleMask.remove(.fullSizeContentView)
                window.titleVisibility = .visible
                window.standardWindowButton(.closeButton)?.isHidden = false
                window.standardWindowButton(.miniaturizeButton)?.isHidden = false
                window.standardWindowButton(.zoomButton)?.isHidden = false
                window.minSize = NSSize(width: 920, height: 620)
                if let savedFull = coordinator.savedFullFrame {
                    window.setFrame(savedFull, display: true, animate: true)
                }
            }
        }

        window.sharingType = hideFromScreenShare ? .none : .readOnly

        if isMiniMode {
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.isMovableByWindowBackground = true
        } else {
            window.level = fullModeAlwaysOnTop ? .floating : .normal
            window.collectionBehavior = fullModeAlwaysOnTop ? [.fullScreenAuxiliary] : []
            window.isMovableByWindowBackground = false
        }
    }
}

#if DEBUG
@MainActor
private enum SnapshotRunner {
    static func run(outputDir: String) {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let suiteName = "Snapshot.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        settings.apiKey = "AIza-sample-key"
        let vm = MeetingSessionViewModel(settings: settings)
        vm.loadSamplePreviewData()

        let fm = FileManager.default
        try? fm.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

        render(
            view: ContentView(viewModel: vm, settings: settings, isMiniMode: .constant(false)),
            size: NSSize(width: 920, height: 620),
            to: "\(outputDir)/full-920x620.png"
        )
        render(
            view: MiniSubtitleView(viewModel: vm, settings: settings, isMiniMode: .constant(true)),
            size: NSSize(width: 760, height: 84),
            to: "\(outputDir)/mini-760x84-translation.png"
        )
        render(
            view: MiniSubtitleView(viewModel: vm, settings: settings, isMiniMode: .constant(true), initialTab: .summary),
            size: NSSize(width: 540, height: 84),
            to: "\(outputDir)/mini-540x84-summary.png"
        )
        settings.miniOpacity = 0.40
        let miniBrightTest = ZStack {
            LinearGradient(
                colors: [Color(white: 0.94), Color(red: 0.85, green: 0.90, blue: 0.96)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(spacing: 4) {
                Text("Q4 Rollout Timeline • Budget Signoff • Risk Mitigation")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color.black.opacity(0.35))
            }
            MiniSubtitleView(viewModel: vm, settings: settings, isMiniMode: .constant(true))
                .frame(width: 740, height: 84)
        }
        render(
            view: miniBrightTest,
            size: NSSize(width: 760, height: 96),
            to: "\(outputDir)/mini-transparent-bright-760x84.png"
        )
        settings.miniOpacity = 0.92

        // Render English, German (longest EU strings), Japanese & Chinese UI snapshots at 920x620
        settings.fullModeOpacity = 1.0
        for (langCode, fileName) in [
            (AppLanguage.english.rawValue, "full-en-920x620.png"),
            (AppLanguage.german.rawValue, "full-de-920x620.png"),
            (AppLanguage.japanese.rawValue, "full-ja-920x620.png"),
            (AppLanguage.chineseSimplified.rawValue, "full-zh-920x620.png")
        ] {
            settings.appLanguageCode = langCode
            render(
                view: ContentView(viewModel: vm, settings: settings, isMiniMode: .constant(false)),
                size: NSSize(width: 920, height: 620),
                to: "\(outputDir)/\(fileName)"
            )
        }
        settings.appLanguageCode = AppLanguage.vietnamese.rawValue

        // Render transparent Full Mode (65% background) over a simulated bright meeting slide
        settings.fullModeOpacity = 0.65
        let brightBackdropTest = ZStack {
            LinearGradient(
                colors: [Color(white: 0.94), Color(red: 0.85, green: 0.90, blue: 0.96)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(spacing: 12) {
                Text("Q4 Architecture Review — Slide Deck")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(Color.black.opacity(0.25))
                Text("Payment Gateway • Latency Benchmarks • Mobile Milestones")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.20))
            }
            ContentView(viewModel: vm, settings: settings, isMiniMode: .constant(false))
        }
        render(
            view: brightBackdropTest,
            size: NSSize(width: 920, height: 620),
            to: "\(outputDir)/full-transparent-920x620.png"
        )
    }

    private static func render<V: View>(view: V, size: NSSize, to path: String) {
        let hostingView = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        hostingView.frame = NSRect(origin: .zero, size: size)
        hostingView.appearance = NSAppearance(named: .darkAqua)
        hostingView.layoutSubtreeIfNeeded()

        guard let rep = hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds) else {
            return
        }
        hostingView.cacheDisplay(in: hostingView.bounds, to: rep)
        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            return
        }
        try? pngData.write(to: URL(fileURLWithPath: path))
    }
}
#endif

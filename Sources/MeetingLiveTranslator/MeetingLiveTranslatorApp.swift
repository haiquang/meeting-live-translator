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
    @State private var selectedMiniTab: MiniTab = .translation
    @State private var showSettings: Bool = false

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

    private var miniModeBinding: Binding<Bool> {
        Binding(
            get: { isMiniMode },
            set: { nextMini in
                if nextMini && viewModel.teleprompterIsPlaying {
                    selectedMiniTab = .teleprompter
                }
                isMiniMode = nextMini
            }
        )
    }

    var body: some Scene {
        Window("Meeting Live Translator", id: "main") {
            Group {
                if isMiniMode {
                    MiniSubtitleView(
                        viewModel: viewModel,
                        settings: settings,
                        isMiniMode: miniModeBinding,
                        selectedTab: $selectedMiniTab,
                        onOpenSettings: {
                            isMiniMode = false
                            showSettings = true
                        }
                    )
                    .frame(
                        minWidth: CGFloat(MiniModeTab.minWidth),
                        minHeight: CGFloat(selectedMiniTab.minHeight)
                    )
                } else {
                    ContentView(
                        viewModel: viewModel,
                        settings: settings,
                        isMiniMode: miniModeBinding,
                        showSettings: $showSettings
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
                    miniTab: selectedMiniTab,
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
                    miniModeBinding.wrappedValue.toggle()
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
            }
        }
    }
}

struct WindowAccessor: NSViewRepresentable {
    let isMiniMode: Bool
    let miniTab: MiniTab
    let fullModeAlwaysOnTop: Bool
    let hideFromScreenShare: Bool
    let fullModeOpacity: Double
    let miniOpacity: Double
    let onMainWindowClosed: () -> Void

    final class Coordinator {
        var lastAppliedMiniMode: Bool?
        var lastAppliedMiniExpanded: Bool?
        var savedFullFrame: NSRect?
        var savedCompactMiniFrame: NSRect?
        var savedExpandedMiniSize: NSSize?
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
        let visibleNS = (window.screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let visibleRect = toMiniRect(visibleNS)

        if modeChanged {
            if let previousMode = coordinator.lastAppliedMiniMode {
                if previousMode {
                    saveOutgoingMiniGeometry(frame: window.frame, visibleFrame: visibleNS, coordinator: coordinator)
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
                let isExpanded = miniTab.isExpandedPanel
                window.minSize = NSSize(width: MiniModeTab.minWidth, height: miniTab.minHeight)
                let targetRect = MiniWindowLayoutCalculator.computeInitialFrame(
                    visibleFrame: visibleRect,
                    isExpanded: isExpanded,
                    savedCompactFrame: coordinator.savedCompactMiniFrame.map(toMiniRect),
                    savedExpandedWidth: coordinator.savedExpandedMiniSize.map { Double($0.width) },
                    savedExpandedHeight: coordinator.savedExpandedMiniSize.map { Double($0.height) }
                )
                coordinator.lastAppliedMiniExpanded = isExpanded
                window.setFrame(toNSRect(targetRect), display: true, animate: true)
            } else {
                coordinator.lastAppliedMiniExpanded = nil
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
        } else if isMiniMode, coordinator.lastAppliedMiniExpanded != miniTab.isExpandedPanel {
            saveOutgoingMiniGeometry(frame: window.frame, visibleFrame: visibleNS, coordinator: coordinator)
            let targetExpanded = miniTab.isExpandedPanel
            window.minSize = NSSize(width: MiniModeTab.minWidth, height: miniTab.minHeight)
            let targetRect = MiniWindowLayoutCalculator.computeTabTransitionFrame(
                currentFrame: toMiniRect(window.frame),
                visibleFrame: visibleRect,
                targetExpanded: targetExpanded,
                savedCompactHeight: coordinator.savedCompactMiniFrame.map { Double($0.height) },
                savedExpandedHeight: coordinator.savedExpandedMiniSize.map { Double($0.height) }
            )
            coordinator.lastAppliedMiniExpanded = targetExpanded
            window.setFrame(toNSRect(targetRect), display: true, animate: true)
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

    private func saveOutgoingMiniGeometry(frame: NSRect, visibleFrame: NSRect, coordinator: Coordinator) {
        let wasExpanded = coordinator.lastAppliedMiniExpanded ?? false
        if wasExpanded {
            coordinator.savedExpandedMiniSize = frame.size
            if let compact = coordinator.savedCompactMiniFrame {
                let compactH = compact.height
                let anchoredY = frame.midY > visibleFrame.midY ? (frame.maxY - compactH) : frame.minY
                coordinator.savedCompactMiniFrame = NSRect(x: frame.minX, y: anchoredY, width: frame.width, height: compactH)
            }
        } else {
            coordinator.savedCompactMiniFrame = frame
        }
    }

    private func toMiniRect(_ rect: NSRect) -> MiniWindowRect {
        MiniWindowRect(x: Double(rect.origin.x), y: Double(rect.origin.y), width: Double(rect.size.width), height: Double(rect.size.height))
    }

    private func toNSRect(_ rect: MiniWindowRect) -> NSRect {
        NSRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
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
        vm.syncTeleprompterScript(
            """
            # Slide 1: Q4 Rollout Plan
            > Maintain eye contact, steady pace
            Good morning everyone, today we review **Q4 latency benchmarks** [Show slide 2] and finalize the mobile release schedule.
            """
        )
        vm.seekTeleprompter(to: 8)

        let fm = FileManager.default
        try? fm.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

        render(
            view: ContentView(viewModel: vm, settings: settings, isMiniMode: .constant(false), showSettings: .constant(false)),
            size: NSSize(width: 920, height: 620),
            to: "\(outputDir)/full-920x620.png"
        )
        render(
            view: MiniSubtitleView(viewModel: vm, settings: settings, isMiniMode: .constant(true), selectedTab: .constant(.translation)),
            size: NSSize(width: 780, height: 84),
            to: "\(outputDir)/mini-780x84-translation.png"
        )
        render(
            view: MiniSubtitleView(viewModel: vm, settings: settings, isMiniMode: .constant(true), selectedTab: .constant(.summary)),
            size: NSSize(width: 560, height: 84),
            to: "\(outputDir)/mini-560x84-summary.png"
        )
        render(
            view: MiniSubtitleView(viewModel: vm, settings: settings, isMiniMode: .constant(true), selectedTab: .constant(.questions)),
            size: NSSize(width: 780, height: 240),
            to: "\(outputDir)/mini-780x240-questions.png"
        )
        render(
            view: MiniSubtitleView(viewModel: vm, settings: settings, isMiniMode: .constant(true), selectedTab: .constant(.teleprompter)),
            size: NSSize(width: 780, height: 260),
            to: "\(outputDir)/mini-780x260-teleprompter.png"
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
            MiniSubtitleView(viewModel: vm, settings: settings, isMiniMode: .constant(true), selectedTab: .constant(.translation))
                .frame(width: 760, height: 84)
        }
        render(
            view: miniBrightTest,
            size: NSSize(width: 780, height: 96),
            to: "\(outputDir)/mini-transparent-bright-780x84.png"
        )

        let miniBrightTeleprompterTest = ZStack {
            LinearGradient(
                colors: [Color(white: 0.94), Color(red: 0.85, green: 0.90, blue: 0.96)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(spacing: 8) {
                Text("Q4 Rollout Timeline • Budget Signoff • Risk Mitigation")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Color.black.opacity(0.30))
                Text("API Gateway • Cutover Readiness • Mobile Milestones")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.22))
            }
            MiniSubtitleView(viewModel: vm, settings: settings, isMiniMode: .constant(true), selectedTab: .constant(.teleprompter))
                .frame(width: 780, height: 260)
        }
        render(
            view: miniBrightTeleprompterTest,
            size: NSSize(width: 800, height: 280),
            to: "\(outputDir)/mini-transparent-teleprompter-780x260.png"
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
                view: ContentView(viewModel: vm, settings: settings, isMiniMode: .constant(false), showSettings: .constant(false)),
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
            ContentView(viewModel: vm, settings: settings, isMiniMode: .constant(false), showSettings: .constant(false))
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

import SwiftUI
import UserNotifications

@main
struct WorklightApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    @State private var store = Store.shared

    var body: some Scene {
        Window("Worklight", id: "main") { Root().environment(store).background(WindowSetup()) }
            .windowStyle(.hiddenTitleBar).defaultSize(width: 1750, height: 1000)
            .commands {
                CommandGroup(replacing: .appSettings) { SettingsCommand() }
                CommandGroup(after: .toolbar) {
                    ForEach(Array(Page.tabs.enumerated()), id: \.element) { i, p in Button(p.name) { withAnimation(.morph) { store.page = p } }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)"))) }
                }
                CommandMenu("Chat") {
                    Button(store.chat.mode == .min ? "Open Chat" : "Minimize Chat") { store.chat.show(store.chat.mode == .min ? .full : .min) }.keyboardShortcut("j")
                    Divider()
                    Button("Clear Chat") { store.chat.reset() }.keyboardShortcut("n", modifiers: [.command, .shift]).disabled(store.chat.messages.isEmpty)
                }
            }
        MenuBarExtra { MenuBarPanel().environment(store) } label: { MenuBarIcon().environment(store) }.menuBarExtraStyle(.window)
    }
}

final class Delegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationWillFinishLaunching(_ n: Notification) { signal(SIGPIPE, SIG_IGN); MainActor.assumeIsolated { Store.shared.start() }
        #if DEBUG
        MainActor.assumeIsolated { TestRemote.start() }
        #endif
    }
    func applicationDidFinishLaunching(_ n: Notification) { if Bundle.main.bundleIdentifier != nil { UNUserNotificationCenter.current().delegate = self }
        #if !DEBUG
        MainActor.assumeIsolated { Updater.shared.start() }
        #endif
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ n: Notification) { MainActor.assumeIsolated { LocalPreview.stopAll() } }

    /// Closing the window is fine. Quitting stops running work, so ask first.
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
        let jobs = MainActor.assumeIsolated { Store.shared.jobs }
        guard !jobs.isEmpty || MainActor.assumeIsolated({ Store.shared.chat.working }) else { return .terminateNow }
        let q = NSAlert(); q.messageText = "Claude is still working"; q.informativeText = "If you quit now, the work stops and your brief stays as it was. You can close the window instead, and it goes on."
        q.addButton(withTitle: "Keep working"); q.addButton(withTitle: "Stop and quit")
        guard q.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        MainActor.assumeIsolated { jobs.forEach { Store.shared.stop($0) }; Store.shared.chat.stop() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { a.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async { await MainActor.run { if r.notification.request.identifier.hasPrefix("chat-") { Store.shared.chat.show(.full) }; NSApp.activate(); NSApp.windows.first { $0.identifier?.rawValue.contains("main") == true }?.makeKeyAndOrderFront(nil) } }
}

enum Notifications { static func ask() { if Bundle.main.bundleIdentifier != nil { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } } } }

/// No title bar. The system's window buttons are hidden, because the app draws its own above the sync ring (`WindowDots`). The window moves by its background.
struct WindowSetup: NSViewRepresentable {
    func makeNSView(context: Context) -> Holder { Holder() }
    func updateNSView(_ v: Holder, context: Context) {}
    final class Holder: NSView {
        private var watch: [NSObjectProtocol] = []
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            watch.forEach(NotificationCenter.default.removeObserver); watch = []
            guard let w = window else { return }
            w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.isMovableByWindowBackground = true; w.backgroundColor = NSColor(srgbRed: 3 / 255, green: 4 / 255, blue: 6 / 255, alpha: 1)
            watch = [NSWindow.didBecomeKeyNotification, NSWindow.didExitFullScreenNotification].map { n in
                NotificationCenter.default.addObserver(forName: n, object: w, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.hideButtons() } }
            }
            // The next time the window opens, the chat is small again.
            watch.append(NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in MainActor.assumeIsolated { if Store.shared.chat.mode != .min { Store.shared.chat.show(.min) } } })
            hideButtons()
            DispatchQueue.main.async { [weak self] in self?.widen() }
        }
        private func hideButtons() { for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { window?.standardWindowButton(b)?.isHidden = true } }

        /// The first start with the wide design: 1750 by 1000, or as much as the screen has. After that the person's own size stays.
        private func widen() {
            guard !UserDefaults.standard.bool(forKey: "wideWindow"), let w = window, let s = (w.screen ?? .main)?.visibleFrame else { return }
            UserDefaults.standard.set(true, forKey: "wideWindow")
            let size = NSSize(width: min(1750, s.width), height: min(1000, s.height))
            w.setFrame(NSRect(x: s.midX - size.width / 2, y: s.midY - size.height / 2, width: size.width, height: size.height), display: true)
        }
    }
}

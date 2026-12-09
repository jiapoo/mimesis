import MimesisKit
import SwiftUI

@main
struct MimesisMacApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    init() {
        // Each button's explanation shows after 0.4 s of hovering, not the Mac's usual 1.5 s or so.
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 400])
        // Debug only: the 3D's models copied into Application Support (kept there, never cleared).
        DevModels.install()
    }

    var body: some Scene {
        Window("Mimesis", id: "main") {
            // Two clips side by side; the masking test is in its toolbar.
            ComparisonView(preload: Self.preload)
                .frame(minWidth: 1000, minHeight: 640)
        }
        // File › projects, export, report, library, Live replay; Edit › Undo, Redo, Edit Clip, Swap.
        .commands { MimesisCommands() }
        Settings { MimesisSettings() }
    }

    /// Debug only: `Mimesis -Left <path> -Right <path>` opens those clips at launch.
    private static var preload: [URL?] {
        #if DEBUG
        ["Left", "Right"].map { UserDefaults.standard.string(forKey: $0).map(URL.init(fileURLWithPath:)) }
        #else
        []
        #endif
    }
}

/// Videos opened with Mimesis (Finder's Open With, dropped on the Dock icon) go to the comparison screen.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Debug only: `Mimesis -WindowSize 1440x900` sizes the window, its frame included, for App Store
    /// screenshots (a background script can't resize it).
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Closing the window quits Mimesis: with changes not saved, it asks first (before anything closes).
        NotificationCenter.default.addObserver(self, selector: #selector(appUpdated(_:)), name: NSApplication.didUpdateNotification, object: nil)
        #if DEBUG
        guard let text = UserDefaults.standard.string(forKey: "WindowSize") else { return }
        let parts = text.split(separator: "x").compactMap { Double($0) }
        guard parts.count == 2 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else { return }
            window.setFrame(NSRect(x: 40, y: 40, width: parts[0], height: parts[1]), display: true)
        }
        #endif
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated { Inbox.shared.receive(urls) }
    }

    /// The main window's close button (and ⌘W) asks to save first, as quitting does.
    private var closeGuards: [ObjectIdentifier: CloseGuard] = [:]

    /// (Every window shown, opened in front or not, gets it.)
    @objc @MainActor private func appUpdated(_ note: Notification) {
        for window in NSApp.windows where window.isVisible { guardClose(of: window) }
    }

    @MainActor private func guardClose(of window: NSWindow) {
        guard window.canBecomeMain, !(window.delegate is CloseGuard) else { return }
        let guarded = CloseGuard(original: window.delegate)
        closeGuards[ObjectIdentifier(window)] = guarded
        window.delegate = guarded
    }

    /// Asked before quitting with changes not saved: Save, Don't Save or Cancel.
    @MainActor static func saveAlert() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = MenuRequests.shared.projectName.map { String(localized: "Save the changes to “\($0)” before quitting?") }
            ?? String(localized: "Save this comparison as a project before quitting?")
        alert.informativeText = String(localized: "Changes not saved in a project are lost.")
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        return alert
    }

    /// Quitting with changes not saved: Save, Don't Save or Cancel. With nothing to save, just quits.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            guard MenuRequests.shared.hasUnsaved else { return .terminateNow }
            switch Self.saveAlert().runModal() {
            case .alertFirstButtonReturn:
                // Saved by the comparison screen (it may ask where), which then quits.
                MenuRequests.shared.pending = .saveThenQuit
                return .terminateCancel
            case .alertSecondButtonReturn:
                return .terminateNow
            default:
                return .terminateCancel
            }
        }
    }
}

/// Stands in as the main window's delegate (passing everything on to SwiftUI's): closing the window,
/// which quits Mimesis, asks to save first, over the window, before anything closes.
final class CloseGuard: NSObject, NSWindowDelegate {
    private weak var original: NSWindowDelegate?

    init(original: NSWindowDelegate?) {
        self.original = original
    }

    override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || (original?.responds(to: selector) ?? false)
    }

    override func forwardingTarget(for selector: Selector!) -> Any? {
        original?.responds(to: selector) == true ? original : super.forwardingTarget(for: selector)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if original?.windowShouldClose?(sender) == false { return false }
        return MainActor.assumeIsolated {
            guard MenuRequests.shared.hasUnsaved else { return true }
            AppDelegate.saveAlert().beginSheetModal(for: sender) { answer in
                switch answer {
                case .alertFirstButtonReturn:
                    // Saved by the comparison screen (it may ask where), which then quits.
                    MenuRequests.shared.pending = .saveThenQuit
                case .alertSecondButtonReturn:
                    MenuRequests.shared.hasUnsaved = false
                    NSApp.terminate(nil)
                default:
                    break
                }
            }
            return false
        }
    }
}

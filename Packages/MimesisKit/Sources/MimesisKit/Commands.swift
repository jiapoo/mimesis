import AreteMedia
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// A Mimesis project file (`Name.mimesis`): a package with the edits and the two videos.
    public static let mimesisProject = UTType(exportedAs: "com.ljworkshop.mimesis.project")
}

/// What the Mac's menu bar asks the comparison screen to do (File › Save, Open Recent…), and what the
/// screen tells the menu (the recent projects, what's possible now).
@MainActor @Observable
public final class MenuRequests {
    public static let shared = MenuRequests()

    public enum Request: Equatable {
        case new, open, openRecent(RecentProject.ID), save, saveAs, export, edit, swap, undo, redo
        case close, recentProjects, showInFinder, library, liveReplay, report, maskTest, saveThenQuit
        /// A body in 3D made by another tool, for clip A (0) or B (1).
        case loadMotion(Int)
        /// One clip's 3D as a file of its own (sealed, for that video only), and back.
        case export3D(Int), import3D(Int)
    }

    public var pending: Request?
    public var recents: [RecentProject] = []
    /// Where each recent project is (its full path), for the Open Recent menu.
    public var recentPaths: [RecentProject.ID: String] = [:]
    public var hasClips = false
    public var hasBoth = false
    /// There are changes not saved yet (quitting asks about them).
    public var hasUnsaved = false
    /// The project on screen's name, if it's one.
    public var projectName: String?
}

/// The Mac's File menu: New, Open, Open Recent, Save, Save As, Export.
public struct MimesisCommands: Commands {
    public init() {}

    public var body: some Commands {
        let menu = MenuRequests.shared
        // File: everything about projects, and the ways in and out (the Mac has no ⋯ button for them).
        // The app menu: Mimesis Pro, and Restore Purchases (App Review looks for it).
        CommandGroup(after: .appInfo) {
            Button(ProStore.shared.isPro ? "Mimesis Pro ✓" : "Mimesis Pro…") { ProStore.shared.showingPro = true }
            Button("Restore Purchases") { Task { await ProStore.shared.restore(); ProStore.shared.showingPro = true } }
        }
        CommandGroup(replacing: .newItem) {
            Button("New Comparison") { menu.pending = .new }
                .keyboardShortcut("n", modifiers: .command)
            Button("Open Project…") { menu.pending = .open }
                .keyboardShortcut("o", modifiers: .command)
            Menu("Open Recent") {
                ForEach(menu.recents) { recent in
                    Button(menu.recentPaths[recent.id] ?? recent.name) { menu.pending = .openRecent(recent.id) }
                }
                if menu.recents.isEmpty { Text("No Recent Projects") }
            }
            Button("Recent Projects…") { menu.pending = .recentProjects }
            Divider()
            Button("Close Project") { menu.pending = .close }
                .keyboardShortcut("w", modifiers: [.command, .shift])
                .disabled(!menu.hasClips)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save Project") { menu.pending = .save }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!menu.hasClips)
            Button("Save Project As…") { menu.pending = .saveAs }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!menu.hasClips)
            Button(menu.projectName.map { "Show “\($0)” in Finder" } ?? "Show in Finder") { menu.pending = .showInFinder }
                .disabled(menu.projectName == nil)
            Divider()
            Button("Export Video…") { menu.pending = .export }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(!menu.hasBoth)
            Button("Report (PDF)…") { menu.pending = .report }
                .disabled(!menu.hasClips)
            #if os(macOS)
            Menu("3D File") {
                Button("Export 3D of A…") { menu.pending = .export3D(0) }
                    .disabled(!menu.hasClips)
                Button("Export 3D of B…") { menu.pending = .export3D(1) }
                    .disabled(!menu.hasBoth)
                Divider()
                Button("Import 3D into A…") { menu.pending = .import3D(0) }
                    .disabled(!menu.hasClips)
                Button("Import 3D into B…") { menu.pending = .import3D(1) }
                    .disabled(!menu.hasBoth)
            }
            .help("A clip's body in 3D as a file of its own, sealed: it opens only in Mimesis, and only on the same video.")
            #endif
            #if os(macOS) && DEBUG
            // Development builds only: a movement another tool made for a video (`<video's name>.motion.json`),
            // to try a model before the app runs it. The Mac's sandbox lets Mimesis read only the files
            // it's given, so it's picked here rather than found beside the video.
            Button("Load 3D Movement into A…") { menu.pending = .loadMotion(0) }
                .disabled(!menu.hasClips)
            Button("Load 3D Movement into B…") { menu.pending = .loadMotion(1) }
                .disabled(!menu.hasBoth)
            #endif
            Divider()
            Button("Library…") { menu.pending = .library }
                .keyboardShortcut("l", modifiers: .command)
            Button("Live Replay…") { menu.pending = .liveReplay }
                .keyboardShortcut("k", modifiers: .command)
            #if DEBUG
            Divider()
            Button("Masking Test…") { menu.pending = .maskTest }
            #endif
        }
        // Edit › Undo and Redo: the comparison's edits; while typing, the typing's own.
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { Self.undo(redo: false) }
                .keyboardShortcut("z", modifiers: .command)
            Button("Redo") { Self.undo(redo: true) }
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Edit Clip…") { menu.pending = .edit }
                .keyboardShortcut("t", modifiers: .command)
                .disabled(!menu.hasClips)
            Button("Swap A and B") { menu.pending = .swap }
                .disabled(!menu.hasBoth)
        }
    }

    private static func undo(redo: Bool) {
        #if os(macOS)
        if NSApp.keyWindow?.firstResponder is NSText {
            NSApp.sendAction(Selector((redo ? "redo:" : "undo:")), to: nil, from: nil)
            return
        }
        #endif
        MenuRequests.shared.pending = redo ? .redo : .undo
    }
}

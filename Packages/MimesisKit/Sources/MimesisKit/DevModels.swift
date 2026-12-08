import Foundation
import MotionKit
import os

/// Development only: the models the 3D needs (GEM-X for the body, the racket finder and its points) are
/// copied once into the app's own Application Support, where macOS never clears them, from the engine's
/// folder of ready models (`apple-motion/Models/app`, which the debug build may read). A shipped app gets
/// them another way; this does nothing there.
public enum DevModels {
    #if DEBUG && os(macOS)
    static let source = URL(fileURLWithPath: "/Volumes/APPS/work/apple-motion/Models/app")
    #endif

    /// Copies what's missing (or a different size from the source). Called at launch, before anything
    /// looks for the models; the first time takes a few seconds (about 2 GB).
    public static func install() {
        #if DEBUG && os(macOS)
        let fm = FileManager.default
        let log = Logger(subsystem: "com.ljworkshop.mimesis", category: "DevModels")
        for (folder, into) in [("GEMX", GEMXModels.kept), ("Racket", RacketFinder.kept)] {
            let from = source.appendingPathComponent(folder)
            guard let items = try? fm.contentsOfDirectory(atPath: from.path) else { log.error("can't read \(from.path, privacy: .public)"); continue }
            try? fm.createDirectory(at: into, withIntermediateDirectories: true)
            for item in items where !item.hasPrefix(".") {
                let a = from.appendingPathComponent(item), b = into.appendingPathComponent(item)
                if fm.fileExists(atPath: b.path), size(a) == size(b) { log.info("kept \(item, privacy: .public)"); continue }
                // Copied beside it first, then put in place: never half a model where one is looked for.
                let part = into.appendingPathComponent(item + ".copying")
                try? fm.removeItem(at: part)
                do {
                    try fm.copyItem(at: a, to: part)
                    try? fm.removeItem(at: b)
                    try fm.moveItem(at: part, to: b)
                    log.info("copied \(item, privacy: .public)")
                } catch {
                    try? fm.removeItem(at: part)
                    log.error("couldn't copy \(item, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
        }
        #endif
    }

    /// A file's or folder's size, everything in it added up.
    static func size(_ url: URL) -> Int {
        let fm = FileManager.default
        var isFolder: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isFolder) else { return -1 }
        if !isFolder.boolValue { return (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0 }
        var total = 0
        for case let file as URL in fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) ?? FileManager.DirectoryEnumerator() {
            total += (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
        return total
    }
}

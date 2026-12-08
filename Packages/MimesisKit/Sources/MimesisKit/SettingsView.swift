import SwiftUI

/// Mimesis's settings (on a Mac, Mimesis › Settings…).
public struct MimesisSettings: View {
    @AppStorage(SyncBase.key) private var syncBase = SyncBase.longer

    public init() {}

    public var body: some View {
        Form {
            Picker("When two clips are lined up, play at its own speed:", selection: $syncBase) {
                ForEach(SyncBase.allCases) { Text($0.title).tag($0) }
            }
            #if os(macOS)
            .pickerStyle(.radioGroup)
            #else
            .pickerStyle(.inline)
            #endif
            .help("Between each pair of moments that line up (the starts, the sync points, the ends), one clip plays at its own speed and the other is slowed or sped up to fit. Usually the longer one sets the time, so nothing is sped up. In the videos, the 3D and a reel alike.")
            Text("The other clip is slowed down (or sped up) to match it, between each pair of sync points.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 460)
    }
}

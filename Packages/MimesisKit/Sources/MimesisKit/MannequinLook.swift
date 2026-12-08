import MotionCore
import MotionKit
import SwiftUI

/// How the mannequins look, everywhere in the app: the 3D, its second view, a reel and the video made
/// from it. One setting, kept between runs: changed in one place, changed in all.
struct MannequinLook: Codable, Equatable, RawRepresentable {
    var skin = StageSkin.grid
    /// Each body's colour (A, then B) as `#RRGGBB`; nil, the skin's own (or the body's usual colour).
    var colors: [String?] = [nil, nil]
    /// How close the skin's grid lines are: 1 as made, up to 3 times as many.
    var density = 1.0
    /// How thick the grid's lines are: 1 as made.
    var line = 1.0
    var floor = StageFloor.grid

    /// The look the app starts with (and goes back to).
    static let standard = MannequinLook()

    /// The look kept from before there was one setting for it (the 3D's skin and floor).
    static var kept: MannequinLook {
        var look = MannequinLook()
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: "stageSkin"), let skin = StageSkin(rawValue: raw) { look.skin = skin }
        if let raw = defaults.string(forKey: "stageFloor"), let floor = StageFloor(rawValue: raw) { look.floor = floor }
        return look
    }

    func color(_ index: Int) -> String? { colors.indices.contains(index) ? colors[index] : nil }

    mutating func setColor(_ index: Int, _ hex: String?) {
        while colors.count <= index { colors.append(nil) }
        colors[index] = hex
    }

    /// Whether the grid's options mean anything for this skin.
    var hasGrid: Bool { skin == .grid || skin == .ink }

    init() {}

    init?(rawValue: String) {
        guard let data = rawValue.data(using: .utf8), let look = try? JSONDecoder().decode(MannequinLook.self, from: data) else { return nil }
        self = look
    }

    var rawValue: String {
        (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    private enum Keys: String, CodingKey { case skin, colors, density, line, floor }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let made = MannequinLook()
        skin = (try? c.decodeIfPresent(StageSkin.self, forKey: .skin)) ?? made.skin
        colors = (try? c.decodeIfPresent([String?].self, forKey: .colors)) ?? made.colors
        density = (try? c.decodeIfPresent(Double.self, forKey: .density)) ?? made.density
        line = (try? c.decodeIfPresent(Double.self, forKey: .line)) ?? made.line
        floor = (try? c.decodeIfPresent(StageFloor.self, forKey: .floor)) ?? made.floor
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(skin, forKey: .skin)
        try c.encode(colors, forKey: .colors)
        try c.encode(density, forKey: .density)
        try c.encode(line, forKey: .line)
        try c.encode(floor, forKey: .floor)
    }
}

/// The mannequins' look, to change: their skin, each one's colour, the grid's size and lines, and the
/// floor; with a button back to how the app started. The same panel in the 3D and in a reel.
struct MannequinPanel: View {
    @Binding var look: MannequinLook
    /// The bodies shown (1 or 2): a colour for each.
    var bodies = 1
    /// Each body's usual colour (A, B), shown when no colour is chosen.
    var usual: [Color] = [Theme.accent, Color(red: 0.3, green: 0.85, blue: 1)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Mannequin").font(.caption).foregroundStyle(Theme.secondary)
                Spacer()
                Button { withAnimation(.snappy) { look = .standard } } label: {
                    Label("Restore", systemImage: "arrow.counterclockwise").font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(look == .standard ? Theme.secondary : Theme.accent)
                .disabled(look == .standard)
                .help("Back to how the mannequins first looked: the grid skin, their usual colours, the grid floor.")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(StageSkin.allCases) { skin in
                    tile(skin.title, on: look.skin == skin, swatch: ReelPanel.swatch(skin)) { look.skin = skin }
                        .help(ReelPanel.help(skin))
                }
            }
            ForEach(0..<max(1, min(2, bodies)), id: \.self) { index in
                colorRow(index)
            }
            if look.hasGrid {
                slider("Grid size", value: $look.density, in: 0.5...3, standard: MannequinLook.standard.density,
                       help: "How close the grid's lines are on the mannequin: more lines show its twists in finer steps.")
                slider("Line width", value: $look.line, in: 0.5...3, standard: MannequinLook.standard.line,
                       help: "How thick the grid's lines are on the mannequin.")
            }
            Text("Floor").font(.caption).foregroundStyle(Theme.secondary).padding(.top, 2)
            HStack(spacing: 6) {
                ForEach(StageFloor.allCases) { floor in
                    Button(floor.title) { look.floor = floor }
                        .buttonStyle(ChipStyle(active: look.floor == floor))
                        .help(ReelPanel.help(floor))
                }
            }
        }
    }

    private func colorRow(_ index: Int) -> some View {
        let binding = Binding<Color>(get: {
            if let hex = look.color(index) { return ReelPanel.color(hex) }
            return look.skin.ownColor ?? usual[min(index, usual.count - 1)]
        }, set: { look.setColor(index, ReelPanel.hex($0)) })
        let name = bodies > 1 ? (index == 0 ? "A" : "B") : ""
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(bodies > 1 ? "Colour \(name)" : "Colour").font(.caption).foregroundStyle(Theme.secondary)
                Spacer()
                ColorPicker("", selection: binding, supportsOpacity: false)
                    .labelsHidden()
                    .help("The mannequin's colour\(bodies > 1 ? " (\(name))" : ""): the grid's lines, the clay, the glow, the metal's tint.")
                Button { look.setColor(index, nil) } label: { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(.plain)
                    .disabled(look.color(index) == nil)
                    .help("Back to the mannequin's usual colour.")
            }
            HStack(spacing: 6) {
                ForEach(ReelPanel.swatches, id: \.self) { hex in
                    Button { look.setColor(index, hex) } label: {
                        Circle().fill(ReelPanel.color(hex))
                            .frame(width: 18, height: 18)
                            .overlay(Circle().stroke(look.color(index) == hex ? Color.white : Color.white.opacity(0.2),
                                                     lineWidth: look.color(index) == hex ? 2 : 1))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Make the mannequin\(bodies > 1 ? " \(name)" : "") this colour.")
                }
            }
        }
    }

    private func slider(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, standard: Double, help: String) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.caption).foregroundStyle(Theme.secondary).frame(width: 66, alignment: .leading)
            Slider(value: value, in: range).controlSize(.small).help(help)
            Text(String(format: "%.1f×", value.wrappedValue)).font(.caption.monospacedDigit()).frame(width: 34, alignment: .trailing)
            Button { value.wrappedValue = standard } label: { Image(systemName: "arrow.counterclockwise") }
                .buttonStyle(.plain)
                .disabled(value.wrappedValue == standard)
                .help("Back to the usual \(title.lowercased()).")
        }
    }

    private func tile(_ name: String, on: Bool, swatch: AnyShapeStyle, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Circle().fill(swatch)
                    .frame(width: 26, height: 26)
                    .overlay(Circle().stroke(Color.white.opacity(0.25)))
                    .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
                Text(name).font(.system(size: 11, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(on ? Theme.accent.opacity(0.22) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(on ? Theme.accent : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

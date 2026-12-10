import MotionCore
import MotionKit
import SwiftUI

/// How the mannequins look, everywhere in the app: the 3D, its second view, a reel and the video made
/// from it. One setting, kept between runs: changed in one place, changed in all.
struct MannequinLook: Codable, Equatable, RawRepresentable {
    var skin = StageSkin.grid
    /// Each body's skin colour (A, then B) as `#RRGGBB`; nil, the skin's own (or the body's usual colour).
    /// On a grid skin, the colour under the lines (nil: the usual dark).
    var colors: [String?] = [nil, nil]
    /// Each body's grid lines' colour (A, then B), on the grid skins; nil, the skin's own (white on the
    /// mocap suit) or the body's usual colour.
    var lineColors: [String?] = [nil, nil]
    /// How close the skin's grid lines are: 1 as made, up to 3 times as many.
    var density = 1.0
    /// How thick the grid's lines are: 1 as made.
    var line = 1.0
    var floor = StageFloor.grid
    /// Which way the court (or the studio's light) faces, in degrees round the player: 0, the court in
    /// front of the player, who faces the net.
    var courtTurn = 0.0
    /// Where the player stands on the court, in metres: across from the centre mark (to the right,
    /// facing the net) and back from the baseline (negative: inside the court).
    var courtAcross = 0.0
    var courtBack = 1.0
    var courtSpot: SIMD2<Double> { SIMD2(courtAcross, courtBack) }
    /// The court's surface, and a hard court's colours.
    var courtSurface = CourtLook.Surface.hard
    var courtColor = CourtLook.HardColor.darkBlue
    /// "Mimesis" painted on the ground behind the baseline. Only Mimesis Pro takes it away (its videos
    /// carry no mark): without it, it's always there.
    var courtMark = true

    /// The court as drawn: the name on the ground unless it's been taken away with Pro.
    @MainActor var court: CourtLook {
        CourtLook(surface: courtSurface, hard: courtColor, mark: courtMark || !ProStore.shared.isPro ? "Mimesis" : nil)
    }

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

    func lineColor(_ index: Int) -> String? { lineColors.indices.contains(index) ? lineColors[index] : nil }

    mutating func setLineColor(_ index: Int, _ hex: String?) {
        while lineColors.count <= index { lineColors.append(nil) }
        lineColors[index] = hex
    }

    /// Whether the grid's options mean anything for this skin.
    var hasGrid: Bool { skin.hasGrid }

    /// Whether the floor can be turned round the player.
    var turnsFloor: Bool { floor == .court || floor == .studio }

    init() {}

    init?(rawValue: String) {
        guard let data = rawValue.data(using: .utf8), let look = try? JSONDecoder().decode(MannequinLook.self, from: data) else { return nil }
        self = look
    }

    var rawValue: String {
        (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    private enum Keys: String, CodingKey { case skin, colors, lineColors, density, line, floor, courtTurn, courtAcross, courtBack, courtSurface, courtColor, courtMark }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let made = MannequinLook()
        skin = (try? c.decodeIfPresent(StageSkin.self, forKey: .skin)) ?? made.skin
        colors = (try? c.decodeIfPresent([String?].self, forKey: .colors)) ?? made.colors
        lineColors = (try? c.decodeIfPresent([String?].self, forKey: .lineColors)) ?? made.lineColors
        density = (try? c.decodeIfPresent(Double.self, forKey: .density)) ?? made.density
        line = (try? c.decodeIfPresent(Double.self, forKey: .line)) ?? made.line
        floor = (try? c.decodeIfPresent(StageFloor.self, forKey: .floor)) ?? made.floor
        courtTurn = (try? c.decodeIfPresent(Double.self, forKey: .courtTurn)) ?? made.courtTurn
        courtAcross = (try? c.decodeIfPresent(Double.self, forKey: .courtAcross)) ?? made.courtAcross
        courtBack = (try? c.decodeIfPresent(Double.self, forKey: .courtBack)) ?? made.courtBack
        courtSurface = (try? c.decodeIfPresent(CourtLook.Surface.self, forKey: .courtSurface)) ?? made.courtSurface
        courtColor = (try? c.decodeIfPresent(CourtLook.HardColor.self, forKey: .courtColor)) ?? made.courtColor
        courtMark = (try? c.decodeIfPresent(Bool.self, forKey: .courtMark)) ?? made.courtMark
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(skin, forKey: .skin)
        try c.encode(colors, forKey: .colors)
        try c.encode(lineColors, forKey: .lineColors)
        try c.encode(density, forKey: .density)
        try c.encode(line, forKey: .line)
        try c.encode(floor, forKey: .floor)
        try c.encode(courtTurn, forKey: .courtTurn)
        try c.encode(courtAcross, forKey: .courtAcross)
        try c.encode(courtBack, forKey: .courtBack)
        try c.encode(courtSurface, forKey: .courtSurface)
        try c.encode(courtColor, forKey: .courtColor)
        try c.encode(courtMark, forKey: .courtMark)
    }
}

/// The mannequins' look, to change: their skin and its colour; on a grid skin, the grid's colour, size and
/// lines on their own; and the floor, which way it faces; with a button back to how the app started. The
/// same panel in the 3D and in a reel.
struct MannequinPanel: View {
    @Binding var look: MannequinLook
    /// The bodies shown (1 or 2): a colour for each.
    var bodies = 1
    /// Each body's usual colour (A, B), shown when no colour is chosen.
    var usual: [Color] = [Theme.accent, Color(red: 0.3, green: 0.85, blue: 1)]

    /// What's under a grid's lines when no colour is chosen.
    static let gridGround = Color(red: 0.07, green: 0.085, blue: 0.12)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Skin").font(.caption).foregroundStyle(Theme.secondary)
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
            ForEach(0..<shownBodies, id: \.self) { index in
                colorRow(index, title: look.hasGrid ? "Body" : "Colour",
                         current: look.color(index), usual: look.hasGrid ? Self.gridGround : (look.skin.ownColor ?? usual[min(index, usual.count - 1)]),
                         set: { look.setColor(index, $0) },
                         help: look.hasGrid ? "The colour of the body under the grid's lines" : "The mannequin's colour: the clay, the glow, the metal's tint, the paint")
            }
            if look.hasGrid {
                Text("Grid").font(.caption).foregroundStyle(Theme.secondary).padding(.top, 2)
                ForEach(0..<shownBodies, id: \.self) { index in
                    colorRow(index, title: "Lines", current: look.lineColor(index),
                             usual: look.skin.ownColor ?? usual[min(index, usual.count - 1)],
                             set: { look.setLineColor(index, $0) }, help: "The colour of the grid's lines")
                }
                slider("Size", value: $look.density, in: 0.5...3, step: nil, standard: MannequinLook.standard.density, format: "%.1f×",
                       help: "How close the grid's lines are on the mannequin: more lines show its twists in finer steps.")
                slider("Width", value: $look.line, in: 0.5...3, step: nil, standard: MannequinLook.standard.line, format: "%.1f×",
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
            if look.turnsFloor {
                slider(look.floor == .court ? "Faces" : "Light", value: $look.courtTurn, in: -180...180, step: 5, standard: 0, format: "%.0f°",
                       help: look.floor == .court
                           ? "Turn the court round the player. At 0° the court lies in front of the player, who faces the net. The same in the 3D, a reel and its video."
                           : "Turn the studio's light round the player. The same in the 3D, a reel and its video.")
            }
            if look.floor == .court {
                courtControls
                slider("Across", value: $look.courtAcross, in: -6...6, step: 0.25, standard: 0, format: "%+.2f",
                       help: "Where the player stands across the court: metres from the centre mark, to the right (facing the net) or the left (minus). The same in the 3D, a reel and its video.")
                slider("Back", value: $look.courtBack, in: -11...8, step: 0.25, standard: 1, format: "%+.2f",
                       help: "Where the player stands along the court: metres behind the baseline, or inside the court (minus; the service line is −5.5 m). The same in the 3D, a reel and its video.")
            }
        }
    }

    /// The court's surface; a hard court's colours (the usual ones only); the name on the ground.
    @ViewBuilder private var courtControls: some View {
        HStack(spacing: 6) {
            ForEach(CourtLook.Surface.allCases) { surface in
                Button(surface.title) { look.courtSurface = surface }
                    .buttonStyle(ChipStyle(active: look.courtSurface == surface))
                    .help(surface == .hard ? "A hard court, in one of its usual colours."
                          : surface == .clay ? "A red clay court, scuffed behind the baseline."
                          : "A grass court, mown in stripes, worn to the earth behind the baseline.")
            }
        }
        if look.courtSurface == .hard {
            HStack(spacing: 6) {
                ForEach(CourtLook.HardColor.allCases) { hard in
                    let colors = hard.colors
                    Button { look.courtColor = hard } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 4).fill(Color(red: colors.outside.x, green: colors.outside.y, blue: colors.outside.z))
                            RoundedRectangle(cornerRadius: 2).fill(Color(red: colors.inside.x, green: colors.inside.y, blue: colors.inside.z))
                                .padding(5)
                        }
                        .frame(width: 30, height: 20)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(look.courtColor == hard ? Color.white : Color.white.opacity(0.2),
                                                                           lineWidth: look.courtColor == hard ? 2 : 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("\(hard.title): the court, and round it.")
                }
            }
        }
        let pro = ProStore.shared.isPro
        Toggle(isOn: Binding(get: { look.courtMark || !pro }, set: { look.courtMark = $0 })) {
            Text("Mimesis on the ground").font(.caption)
        }
        .toggleStyle(.switch).controlSize(.mini)
        .disabled(!pro)
        .help(pro ? "\"Mimesis\" painted on the court behind the baseline (read from the far end). Off: a plain court, in the 3D, reels and their videos."
                  : "\"Mimesis\" painted on the court behind the baseline. Mimesis Pro can take it away (its videos carry no mark).")
    }

    private var shownBodies: Int { max(1, min(2, bodies)) }

    private func colorRow(_ index: Int, title: String, current: String?, usual: Color, set: @escaping (String?) -> Void, help: String) -> some View {
        let binding = Binding<Color>(get: { current.map(ReelPanel.color) ?? usual }, set: { set(ReelPanel.hex($0)) })
        let name = bodies > 1 ? (index == 0 ? " A" : " B") : ""
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(title + name).font(.caption).foregroundStyle(Theme.secondary)
                Spacer()
                ColorPicker("", selection: binding, supportsOpacity: false)
                    .labelsHidden()
                    .help(help + (bodies > 1 ? " (\(name.trimmingCharacters(in: .whitespaces)))." : "."))
                Button { set(nil) } label: { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(.plain)
                    .disabled(current == nil)
                    .help("Back to the usual colour.")
            }
            HStack(spacing: 6) {
                ForEach(ReelPanel.swatches, id: \.self) { hex in
                    Button { set(hex) } label: {
                        Circle().fill(ReelPanel.color(hex))
                            .frame(width: 18, height: 18)
                            .overlay(Circle().stroke(current == hex ? Color.white : Color.white.opacity(0.2), lineWidth: current == hex ? 2 : 1))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Make it this colour.")
                }
            }
        }
    }

    private func slider(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double?, standard: Double, format: String,
                        help: String) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.caption).foregroundStyle(Theme.secondary).frame(width: 44, alignment: .leading)
            Group {
                if let step { Slider(value: value, in: range, step: step) } else { Slider(value: value, in: range) }
            }
            .controlSize(.small)
            .help(help)
            Text(String(format: format, value.wrappedValue)).font(.caption.monospacedDigit()).frame(width: 38, alignment: .trailing)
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

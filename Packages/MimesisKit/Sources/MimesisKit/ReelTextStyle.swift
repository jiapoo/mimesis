import SwiftUI

/// The kinds of words on a reel, each with its own look (`ReelTextStyle`).
enum ReelTextRole: String, Codable, CaseIterable, Identifiable {
    case header, title, subtitle, tip, ending
    var id: String { rawValue }

    var name: String {
        switch self {
        case .header: String(localized: "Top line")
        case .title: String(localized: "Title")
        case .subtitle: String(localized: "Line under it")
        case .tip: String(localized: "Tip")
        case .ending: String(localized: "Closing line")
        }
    }

    /// How big it starts (points, on the reel's 360 × 640).
    var size: Double {
        switch self {
        case .header: 11
        case .title: 34
        case .subtitle: 15
        case .tip: 14
        case .ending: 12
        }
    }

    var sizes: ClosedRange<Double> {
        switch self {
        case .header: 8...18
        case .title: 20...56
        case .subtitle: 10...24
        case .tip: 10...22
        case .ending: 9...20
        }
    }
}

/// A typeface for the reel's words.
enum ReelFont: String, Codable, CaseIterable, Identifiable {
    case condensed, rounded, serif, mono
    var id: String { rawValue }

    var name: String {
        switch self {
        case .condensed: String(localized: "Condensed")
        case .rounded: String(localized: "Rounded")
        case .serif: String(localized: "Serif")
        case .mono: String(localized: "Mono")
        }
    }

    /// The font, as heavy as asked; `narrow` makes condensed narrower still (the title).
    func font(_ size: CGFloat, weight: Font.Weight, narrow: Bool = false, wide: Bool = false) -> Font {
        switch self {
        case .condensed: .system(size: size, weight: weight).width(wide ? .expanded : narrow ? .compressed : .condensed)
        case .rounded: .system(size: size, weight: weight, design: .rounded)
        case .serif: .system(size: size, weight: weight, design: .serif)
        case .mono: .system(size: size, weight: weight, design: .monospaced)
        }
    }
}

/// How one kind of words looks: its size, colour and typeface; for the title, whether it's in 3D and how much
/// it glows.
struct ReelTextStyle: Codable, Hashable {
    var size: Double
    /// `#RRGGBB`; nil, its own (white words; the pills in the reel's colour).
    var color: String?
    var font = ReelFont.condensed
    /// Lettered in 3D (the title).
    var depth = true
    /// 0 to 1 (the title).
    var glow = 1.0

    init(_ role: ReelTextRole) { size = role.size }

    private enum Keys: String, CodingKey { case size, color, font, depth, glow }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        size = try c.decodeIfPresent(Double.self, forKey: .size) ?? 14
        color = try c.decodeIfPresent(String.self, forKey: .color)
        font = (try? c.decodeIfPresent(ReelFont.self, forKey: .font)) ?? .condensed
        depth = try c.decodeIfPresent(Bool.self, forKey: .depth) ?? true
        glow = try c.decodeIfPresent(Double.self, forKey: .glow) ?? 1
    }
}

/// A point on the reel (points, from its top left), where a block of words starts.
struct ReelPoint: Codable, Hashable {
    var x: Double, y: Double
}

/// The look of every kind of words on a reel, and where its two blocks of words go: the top line (with the
/// dots), and a part's words (its title, the line under it, its tip and the closing line).
struct ReelWords: Codable, Hashable {
    var styles: [ReelTextRole: ReelTextStyle] = [:]
    var top = ReelWords.topStart
    var words = ReelWords.wordsStart
    /// Each line moved by dragging it, from where it falls under the title (points on the reel).
    var nudges: [ReelTextRole: ReelPoint] = [:]

    func nudge(_ role: ReelTextRole) -> ReelPoint { nudges[role] ?? ReelPoint(x: 0, y: 0) }

    /// Where they start: as high as the reels the apps show, the top line just under their clock.
    static let topStart = ReelPoint(x: 20, y: 50)
    static let wordsStart = ReelPoint(x: 20, y: 74)

    init() {}

    subscript(role: ReelTextRole) -> ReelTextStyle {
        get { styles[role] ?? ReelTextStyle(role) }
        set { styles[role] = newValue }
    }

    private enum Keys: String, CodingKey { case styles, top, words, nudges }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let kept = try c.decodeIfPresent([String: ReelTextStyle].self, forKey: .styles) ?? [:]
        styles = Dictionary(uniqueKeysWithValues: kept.compactMap { key, style in ReelTextRole(rawValue: key).map { ($0, style) } })
        top = try c.decodeIfPresent(ReelPoint.self, forKey: .top) ?? Self.topStart
        words = try c.decodeIfPresent(ReelPoint.self, forKey: .words) ?? Self.wordsStart
        let moved = try c.decodeIfPresent([String: ReelPoint].self, forKey: .nudges) ?? [:]
        nudges = Dictionary(uniqueKeysWithValues: moved.compactMap { key, at in ReelTextRole(rawValue: key).map { ($0, at) } })
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(Dictionary(uniqueKeysWithValues: styles.map { ($0.key.rawValue, $0.value) }), forKey: .styles)
        try c.encode(top, forKey: .top)
        try c.encode(words, forKey: .words)
        if !nudges.isEmpty { try c.encode(Dictionary(uniqueKeysWithValues: nudges.map { ($0.key.rawValue, $0.value) }), forKey: .nudges) }
    }

    /// About how far down a part's words reach (its title, a line, a tip): tags on the body stay below.
    var bottom: Double {
        words.y + self[.title].size * 1.25 + self[.subtitle].size * 1.7 + self[.tip].size * 2.6 + 8
    }
}

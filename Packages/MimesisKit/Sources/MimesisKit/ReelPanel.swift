import MotionCore
import MotionKit
import SwiftUI
import UniformTypeIdentifiers

/// The reel's panel, down the side of the 3D: how it looks, its words, its steps and their marks.
struct ReelPanel: View {
    let clip: Clip
    /// The clip's time shown now.
    let now: Double
    /// The hand that holds the racket (marks start on its side).
    let hand: BodySide
    /// Goes to a part of the reel (and stops there).
    let goTo: (ReelTimeline.Part) -> Void
    /// Goes to where a step's camera is held at one of its stops (the step, the stop).
    var goToStop: (Int, Int) -> Void = { _, _ in }
    /// Goes to a step's start (false) or its end (true): to set where its view starts or ends by turning it.
    var goToMoment: (Int, Bool) -> Void = { _, _ in }
    /// Where the reel's main view looks from now (to keep as a camera angle).
    var viewNow: () -> StageCamera = { StageCamera() }
    /// Where the reel is now: which part, and how far into it.
    var momentNow: () -> ReelTimeline.Moment? = { nil }
    /// Told when typing starts and stops in its fields (the timeline's plain keys wait meanwhile).
    var typing: (Bool) -> Void = { _ in }
    /// The field being typed in, if any.
    @FocusState private var typingIn: String?
    let close: () -> Void
    /// Makes the reel a video, in these languages (nil: not on this device).
    let export: (([ReelLanguage]) -> Void)?
    /// Whether a video's being made now.
    let exporting: Bool
    @Binding var chosenStep: UUID?
    @Binding var chosenMark: UUID?
    /// How the mannequins look (the app's one setting).
    @Binding var look: MannequinLook
    @State private var pickingSong = false
    @State private var songProblem: String?
    @State private var styledRole = ReelTextRole.title
    /// The sections opened (all start folded).
    @State private var opened: Set<String> = []
    /// The angles whose exact sliders are showing (all start folded).
    @State private var exact: Set<String> = []

    private var plan: Binding<ReelPlan> {
        Binding(get: { clip.reel ?? ReelPlan() }, set: { clip.reel = $0 })
    }
    private var range: ClosedRange<Double> { clip.trimStart...max(clip.trimStart + 0.1, clip.end) }

    var body: some View {
        panel
            .onChange(of: typingIn) { _, now in typing(now != nil) }
            // A step chosen (here or on the timeline): its section opens, to change it.
            .onChange(of: chosenStep) { _, step in
                if step != nil { withAnimation(.snappy) { opened.formUnion(["Steps", "Step"]) } }
            }
            .onDisappear { typing(false) }
    }

    private var panel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("Reel", systemImage: "film.stack")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    if let export {
                        Menu {
                            Button("In English") { export([.en]) }
                                .help("A video of the reel with its English words only.")
                            Button("In Chinese (中文)") { export([.zh]) }
                                .help("A video of the reel with its Chinese words only.")
                            Divider()
                            Button("Both, into a folder") { export([.en, .zh]) }
                                .help("Two videos, one in each language, side by side in a folder you choose.")
                        } label: {
                            Label("Export", systemImage: "square.and.arrow.up")
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 10)
                                .frame(height: 28)
                                .foregroundStyle(Theme.onAccent)
                                .background(Theme.accent, in: Capsule())
                        }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .disabled(exporting || plan.wrappedValue.steps.isEmpty)
                        .help("Make the reel an upright video (1080 × 1920, 30 frames a second, MP4), as it plays here: in English, in Chinese, or both.")
                    }
                    Button("Done", action: close)
                        .buttonStyle(ChipStyle(active: false))
                        .help("Leave the reel and go back to the 3D as it was. The reel is kept with the clip.")
                }
                languageSwitch
                words
                bookends
                steps
                if let index = plan.wrappedValue.steps.firstIndex(where: { $0.id == chosenStep }) {
                    stepEditor(index)
                }
                savedAngles
                music
                textStyle
                lookCard
            }
            .padding(14)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(.white)
        .background(Theme.canvas)
    }

    // MARK: Language

    private var languageSwitch: some View {
        let missing = plan.wrappedValue.texts.filter(\.untranslated).count
        return card("Language", summary: plan.wrappedValue.language.title) {
            Picker("Language", selection: plan.language) {
                ForEach(ReelLanguage.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .help("Which version the reel shows: in English or in Chinese, each with its own words only. Every piece of words has both.")
            if missing > 0 {
                Label("\(missing) piece\(missing == 1 ? "" : "s") of words in one language only", systemImage: "exclamationmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .help("Marked with the same sign beside them: fill in the other language, or the other version shows nothing there.")
            }
        }
    }

    // MARK: Look

    private var lookCard: some View {
        card("Look") {
            MannequinPanel(look: $look)
            Text("Views").font(.caption).foregroundStyle(Theme.secondary).padding(.top, 4)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(ReelAngles.allCases) { angles in
                    Button { withAnimation(.snappy) { plan.wrappedValue.angles = angles } } label: {
                        Label(angles.title, systemImage: angles.symbol).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(ChipStyle(active: plan.wrappedValue.angles == angles))
                    .help(Self.help(angles))
                }
            }
            // Where each of the other views looks from, with a click.
            ForEach(Array(Set(ReelFrame.slots(plan.wrappedValue).map(\.camera))).filter { $0 > 0 }.sorted(), id: \.self) { view in
                HStack(spacing: 4) {
                    Text(Self.viewName(view)).font(.caption).foregroundStyle(Theme.secondary)
                    Spacer()
                    ForEach(Self.presets, id: \.name) { preset in
                        Button(preset.name) {
                            withAnimation(.easeOut(duration: 0.25)) {
                                let distance = plan.wrappedValue.camera(view).distance
                                plan.wrappedValue.setCamera(view, ReelCamera(StageCamera(yaw: preset.camera.yaw, pitch: preset.camera.pitch, distance: distance)))
                            }
                        }
                        .buttonStyle(ChipStyle(active: false))
                        .controlSize(.small)
                        .help("Look at the body from \(preset.said) in the \(Self.viewName(view).lowercased()) (or drag that view to turn it).")
                    }
                    if !plan.wrappedValue.savedAngles.isEmpty {
                        Menu {
                            ForEach(plan.wrappedValue.savedAngles) { saved in
                                Button(saved.name) { withAnimation(.easeOut(duration: 0.25)) { plan.wrappedValue.setCamera(view, saved.camera) } }
                            }
                        } label: { Image(systemName: "camera.viewfinder") }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .help("Look from one of the reel's camera angles in the \(Self.viewName(view).lowercased()).")
                    }
                }
            }
            if plan.wrappedValue.angles == .inset {
                HStack {
                    Text("Drag the small view's bar to move it, its corner to size it.").font(.caption).foregroundStyle(Theme.secondary)
                    Spacer()
                    Button { withAnimation(.snappy) { plan.wrappedValue.inset = .corner } } label: { Image(systemName: "arrow.counterclockwise") }
                        .buttonStyle(.plain)
                        .disabled(plan.wrappedValue.inset == .corner)
                        .help("Put the small view back at the bottom right, as big as it started.")
                }
            }
        }
    }

    /// Colours to choose with one click: white, silver, Mimesis's crimson, gold, tennis-ball yellow, sky, mint, black.
    static let swatches = ["#FFFFFF", "#B8BEC8", "#EC3A55", "#F5B700", "#D8F53A", "#3AA0FF", "#3AE0A8", "#1A1A1E"]

    static func color(_ hex: String) -> Color {
        let c = RacketLook.rgb(hex) ?? SIMD3(1, 1, 1)
        return Color(.sRGB, red: Double(c.x), green: Double(c.y), blue: Double(c.z))
    }

    static func hex(_ color: Color) -> String? {
        #if os(macOS)
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        return RacketLook.hex(SIMD3(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent)))
        #else
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        return RacketLook.hex(SIMD3(Float(r), Float(g), Float(b)))
        #endif
    }

    static let presets: [(name: String, said: String, camera: StageCamera)] = [
        ("Front", "the front", .front), ("Side", "the side", .side), ("Back", "behind", .behind), ("Top", "above", .top),
    ]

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

    static func swatch(_ skin: StageSkin) -> AnyShapeStyle {
        switch skin {
        case .grid: AnyShapeStyle(AngularGradient(colors: [Color(white: 0.12), Theme.accent, Color(white: 0.12)], center: .center))
        case .ink: AnyShapeStyle(AngularGradient(colors: [.black, .white, .black, .white, .black], center: .center))
        case .clay: AnyShapeStyle(RadialGradient(colors: [.white, Color(white: 0.72)], center: .topLeading, startRadius: 2, endRadius: 30))
        case .xray: AnyShapeStyle(RadialGradient(colors: [Theme.accent.opacity(0.9), Theme.accent.opacity(0.15)], center: .center, startRadius: 2, endRadius: 14))
        case .chrome: AnyShapeStyle(LinearGradient(colors: [.white, Color(white: 0.35), .white, Color(white: 0.5)], startPoint: .top, endPoint: .bottom))
        case .solid: AnyShapeStyle(Theme.accent)
        }
    }

    static func help(_ skin: StageSkin) -> String {
        switch skin {
        case .grid: "The 3D's own look: dark, with a grid in the clip's colour."
        case .ink: "A motion-capture suit: black with a white grid, so every twist of the body shows."
        case .clay: "A smooth white studio mannequin."
        case .xray: "See-through and glowing: the joints' lines show through the body."
        case .chrome: "Polished metal, catching the studio's lights."
        case .solid: "Plain, in the clip's colour."
        }
    }

    static func help(_ floor: StageFloor) -> String {
        switch floor {
        case .grid: "The 3D's own floor: a blue grid, a metre to four squares."
        case .court: "A court with its lines (hard, clay or grass), the player behind the baseline."
        case .studio: "A dark studio with a pool of light under the player."
        case .none: "No floor: the player in the dark."
        }
    }

    static func viewName(_ view: Int) -> String {
        switch view {
        case 1: String(localized: "Second view")
        case 2: String(localized: "Third view")
        default: String(localized: "Fourth view")
        }
    }

    static func help(_ angles: ReelAngles) -> String {
        switch angles {
        case .one: "One view of the movement."
        case .sideBySide: "The same movement from two angles, side by side: drag each to turn it."
        case .stacked: "The same movement from two angles, one above the other: drag each to turn it."
        case .inset: "A small second view over the first, from another angle: at the bottom right to start, moved and sized by hand."
        case .three: "Three angles at once: a big view on top, two smaller ones under it."
        case .four: "Four angles at once, two by two."
        }
    }

    // MARK: Words

    // MARK: Text style

    private var textStyle: some View {
        let look = Binding(get: { plan.wrappedValue.look }, set: { plan.wrappedValue.look = $0 })
        let role = styledRole
        let style = Binding(get: { look.wrappedValue[role] }, set: { look.wrappedValue[role] = $0 })
        return card("Text style") {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                      alignment: .leading, spacing: 6) {
                ForEach(ReelTextRole.allCases) { kind in
                    Button { styledRole = kind } label: { Text(kind.name).lineLimit(1).frame(maxWidth: .infinity) }
                        .buttonStyle(ChipStyle(active: styledRole == kind))
                        .help("Set how the \(kind.name.lowercased()) looks: its size, colour and typeface.")
                }
            }
            slider("Size", value: style.size, in: role.sizes, said: "\(Int(style.wrappedValue.size.rounded())) pt",
                   help: "How big the \(role.name.lowercased()) is, in points on the reel (360 across).")
            HStack(spacing: 6) {
                Text("Colour").font(.caption).foregroundStyle(Theme.secondary).frame(width: 92, alignment: .leading)
                ForEach(Self.swatches.prefix(6), id: \.self) { hex in
                    Button { style.wrappedValue.color = hex } label: {
                        Circle().fill(Self.color(hex))
                            .frame(width: 16, height: 16)
                            .overlay(Circle().stroke(style.wrappedValue.color == hex ? Color.white : Color.white.opacity(0.2),
                                                     lineWidth: style.wrappedValue.color == hex ? 2 : 1))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Make the \(role.name.lowercased()) this colour.")
                }
                ColorPicker("Colour", selection: Binding(get: { style.wrappedValue.color.map(Self.color) ?? .white },
                                                         set: { style.wrappedValue.color = Self.hex($0) }), supportsOpacity: false)
                    .labelsHidden()
                    .help("Any colour for the \(role.name.lowercased()).")
                Button { style.wrappedValue.color = nil } label: { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(.plain)
                    .disabled(style.wrappedValue.color == nil)
                    .help(role == .tip || role == .ending ? "Back to the reel's own colour for the pill." : "Back to white.")
            }
            HStack {
                Text("Typeface").font(.caption).foregroundStyle(Theme.secondary).frame(width: 92, alignment: .leading)
                Picker("Typeface", selection: style.font) {
                    ForEach(ReelFont.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                .help("The typeface of the \(role.name.lowercased()).")
                Spacer()
            }
            if role == .title {
                Toggle("Lettered in 3D", isOn: style.depth)
                    .font(.callout)
                    .help("The title with depth behind its letters. Off: flat, as in most reels.")
                slider("Glow", value: style.glow, in: 0...1, said: "\(Int((style.wrappedValue.glow * 100).rounded()))%",
                       help: "How much the title and its number glow in the reel's colour.")
            }
            Divider().overlay(Theme.line)
            position("Top line", at: Binding(get: { look.wrappedValue.top }, set: { look.wrappedValue.top = $0 }), start: ReelWords.topStart,
                     help: "Where the top line (and its dots) starts, in points from the reel's top left. Or drag it on the reel.")
            position("Title", at: Binding(get: { look.wrappedValue.words }, set: { look.wrappedValue.words = $0 }), start: ReelWords.wordsStart,
                     help: "Where the title, the line under it and the tip start, in points from the reel's top left. Or drag them on the reel.")
            if !look.wrappedValue.nudges.isEmpty {
                Button { look.wrappedValue.nudges = [:] } label: { Label("Lines back under the title", systemImage: "text.alignleft") }
                    .buttonStyle(ChipStyle(active: false))
                    .help("The line under the title, the tip and the closing line back where they fall under the title (each was dragged on the reel).")
            }
            Button { look.wrappedValue = ReelWords() } label: { Label("Back to how they started", systemImage: "arrow.counterclockwise") }
                .buttonStyle(ChipStyle(active: false))
                .disabled(look.wrappedValue == ReelWords())
                .help("Every kind of words back to its own size, colour and typeface, and back in its place.")
        }
    }

    /// Where a block of words starts: X and Y in points, a point at a time, and back to where it started.
    private func position(_ title: String, at point: Binding<ReelPoint>, start: ReelPoint, help: String) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.caption).foregroundStyle(Theme.secondary).frame(width: 60, alignment: .leading)
            ForEach(["X", "Y"], id: \.self) { axis in
                let value = Binding(get: { axis == "X" ? point.wrappedValue.x : point.wrappedValue.y },
                                    set: { v in
                                        if axis == "X" { point.wrappedValue.x = min(330, max(0, v)) } else { point.wrappedValue.y = min(600, max(0, v)) }
                                    })
                Text(axis).font(.caption2.weight(.bold)).foregroundStyle(Theme.secondary)
                TextField(axis, value: value, format: .number.precision(.fractionLength(0)))
                    .focused($typingIn, equals: "\(title)-\(axis)")
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 44)
                    .help(help)
                Stepper(axis, value: value, step: 1).labelsHidden()
                    .help(axis == "X" ? "A point left or right." : "A point up or down.")
            }
            Spacer(minLength: 0)
            Button { point.wrappedValue = start } label: { Image(systemName: "arrow.counterclockwise") }
                .buttonStyle(.plain)
                .disabled(point.wrappedValue == start)
                .help("Back to where it started.")
        }
    }

    private var words: some View {
        card("Words") {
            field("Along the top", text: plan.header, help: "The small line along the top, on every step: who and what (\"ALCARAZ FOREHAND · 5 KEYS\").")
            Toggle("Progress dots", isOn: plan.showsProgress)
                .font(.callout)
                .help("Show a dot for each step along the top, the one shown lit.")
        }
    }

    // MARK: The opening and the ending

    private var bookends: some View {
        card("Opening and ending") {
            bookend(.opening, "Play it all first, with a title",
                    help: "The reel opens with the whole movement and a big title: a step of its own (\"OPEN\" in the steps), with its stop, words, marks, camera and speed to change like any step.")
            bookend(.ending, "Play it all again at the end",
                    help: "After the steps, the whole movement once more, with the closing line: a step of its own (\"END\" in the steps), to change like any step.")
            field("Closing line", text: plan.ending,
                  help: "A last line (\"SAVE THIS FOR YOUR NEXT HIT\"): over the ending, or on the last step when there's no ending. Empty: none.")
        }
    }

    /// The opening or the ending, on or off: ticked, it's put in the steps (and chosen there, to change).
    private func bookend(_ kind: ReelStep.Kind, _ title: LocalizedStringKey, help: String) -> some View {
        let there = plan.wrappedValue.index(of: kind)
        return HStack {
            Toggle(title, isOn: Binding(get: { there != nil }, set: { on in
                if on {
                    let step = kind == .opening ? ReelStep.opening(over: range) : ReelStep.ending(over: range)
                    plan.wrappedValue.steps.append(step)
                    plan.wrappedValue.sort()
                    chosenStep = step.id
                    chosenMark = nil
                    if let index = plan.wrappedValue.index(of: kind) { goTo(.step(index)) }
                } else if let index = plan.wrappedValue.index(of: kind) {
                    if plan.wrappedValue.steps[index].id == chosenStep { chosenStep = nil }
                    plan.wrappedValue.steps.remove(at: index)
                }
            }))
            .font(.callout)
            .help(help)
            Spacer()
            if let there {
                Button {
                    chosenStep = plan.wrappedValue.steps[there].id
                    chosenMark = nil
                    goTo(.step(there))
                } label: { Image(systemName: "slider.horizontal.3") }
                    .buttonStyle(.plain)
                    .help(kind == .opening ? "Change the opening (its step)." : "Change the ending (its step).")
            }
        }
    }

    // MARK: Music

    private var music: some View {
        card("Music", summary: plan.wrappedValue.music?.name ?? "None") {
            if let song = plan.wrappedValue.music {
                let music = Binding(get: { plan.wrappedValue.music ?? song }, set: { plan.wrappedValue.music = $0 })
                HStack(spacing: 8) {
                    Image(systemName: "music.note")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.onAccent)
                        .frame(width: 28, height: 28)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(song.name).font(.callout.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                        Text(Self.clock(song.length)).font(.caption2.monospacedDigit()).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Button { pickingSong = true } label: { Image(systemName: "arrow.triangle.2.circlepath") }
                        .buttonStyle(ChipStyle(active: false))
                        .help("Pick another song.")
                    Button { plan.wrappedValue.music = nil } label: { Image(systemName: "trash") }
                        .buttonStyle(ChipStyle(active: false))
                        .help("No music: the reel is silent.")
                }
                if song.length > 1 {
                    slider("Starts at", value: music.start, in: 0...max(0.1, song.length - 1), said: Self.clock(song.start),
                           help: "Where in the song the reel starts: on the beat you want under the opening.")
                }
                slider("Volume", value: music.volume, in: 0...1, said: "\(Int((song.volume * 100).rounded()))%",
                       help: "How loud the song is.")
                Toggle("Fade out at the end", isOn: music.fadeOut)
                    .font(.callout)
                    .help("The song fades away over the reel's last moments instead of stopping.")
            } else {
                Text("A song under the reel, heard as it plays here and kept in the video.")
                    .font(.caption).foregroundStyle(Theme.secondary)
                Button { pickingSong = true } label: { Label("Choose a song…", systemImage: "music.note") }
                    .buttonStyle(ChipStyle(active: true))
                    .help("Pick a song (MP3, M4A, WAV, AIFF…). Mimesis keeps a copy for the reel.")
            }
            if let songProblem {
                Text(songProblem).font(.caption).foregroundStyle(.orange)
            }
        }
        .fileImporter(isPresented: $pickingSong, allowedContentTypes: [.audio]) { result in
            songProblem = nil
            guard case .success(let url) = result else { return }
            Task { @MainActor in
                do {
                    let added = try await ReelSongs.add(url)
                    plan.wrappedValue.music = added
                } catch {
                    songProblem = error.localizedDescription
                }
            }
        }
    }

    /// Minutes and seconds (1:05).
    static func clock(_ s: Double) -> String {
        let whole = Int(max(0, s).rounded(.down))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }

    /// As filmed, half as fast, or a quarter.
    /// How fast a step plays: the usual ones to pick, and any between ¼× and 8× on the slider (a clip
    /// filmed in slow motion plays at its real speed sped up: 4× for one slowed four times).
    private func speed(_ value: Binding<Double>, help: String) -> some View {
        let presets: [Double] = [0.25, 0.5, 1, 2, 4, 8]
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text("Speed").font(.caption).foregroundStyle(Theme.secondary).fixedSize()
                Spacer(minLength: 0)
                ForEach(presets, id: \.self) { v in
                    Button(ReelStep.said(speed: v)) { value.wrappedValue = v }
                        .buttonStyle(ChipStyle(active: abs(value.wrappedValue - v) < 0.001))
                        .fixedSize()
                        .help(v < 1 ? "Slow motion: \(ReelStep.said(speed: v)) as fast as the clip." : v == 1 ? "As the clip plays." : "\(ReelStep.said(speed: v)) as fast as the clip: for a clip filmed in slow motion, back towards real speed.")
                }
            }
            // (On a log scale: ¼× to 8×, 1× in the middle-left.)
            HStack {
                Slider(value: Binding(get: { log2(min(8, max(0.25, value.wrappedValue))) },
                                      set: { value.wrappedValue = (pow(2, $0) * 20).rounded() / 20 }), in: -2...3)
                    .controlSize(.small)
                    .help(help + " Any speed from ¼× to 8×.")
                Text(ReelStep.said(speed: value.wrappedValue)).font(.caption.monospacedDigit()).frame(width: 40, alignment: .trailing)
            }
        }
    }

    // MARK: Steps

    private var steps: some View {
        card("Steps", summary: "\(plan.wrappedValue.steps.count) step\(plan.wrappedValue.steps.count == 1 ? "" : "s")") {
            if plan.wrappedValue.keyCount == 0 {
                Text("Each step is a stretch of the movement with its own title and marks. Start with five, or add one where the clip is.")
                    .font(.caption).foregroundStyle(Theme.secondary)
                Button { startFiveKeys() } label: { Label("Start with 5 keys", systemImage: "sparkles") }
                    .buttonStyle(ChipStyle(active: true))
                    .help("Five steps spread over the clip (Unit turn, Load, Drop & lag, Contact, Finish), each with marks to start from: change any of them.")
            }
            ForEach(Array(plan.wrappedValue.steps.enumerated()), id: \.element.id) { index, step in
                let on = step.id == chosenStep
                let playing = step.start <= now && now <= step.end
                Button {
                    chosenStep = step.id
                    chosenMark = nil
                    goTo(.step(index))
                } label: {
                    HStack(spacing: 8) {
                        Text(plan.wrappedValue.number(of: index).map { "\($0)" } ?? (step.kind == .opening ? "OPEN" : "END"))
                            .font(.system(size: step.kind == .key ? 11 : 7, weight: .black))
                            .frame(width: step.kind == .key ? 20 : 30, height: 20)
                            .background(on || playing ? Theme.accent : Color.white.opacity(0.12), in: Capsule())
                        VStack(alignment: .leading, spacing: 1) {
                            let title = plan.wrappedValue.title(of: index)[plan.wrappedValue.language]
                            Text(title.isEmpty ? plan.wrappedValue.name(of: index) : title).font(.system(size: 12, weight: .bold)).lineLimit(1)
                            Text("\(Self.seconds(step.start)) – \(Self.seconds(min(step.end, range.upperBound))) · \(step.marks.count) mark\(step.marks.count == 1 ? "" : "s")\(abs(step.speed - 1) > 0.01 ? " · " + ReelStep.said(speed: step.speed) : "")")
                                .font(.system(size: 10).monospacedDigit()).foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                    }
                    .padding(6)
                    .background(on ? Color.white.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Choose this step to change it, and go to where it starts.")
            }
            Button { addStep() } label: { Label("Add a step here", systemImage: "plus") }
                .buttonStyle(ChipStyle(active: false))
                .help("A new step from the moment shown, a second and a half long.")
        }
    }

    private func addStep() {
        let start = min(max(range.lowerBound, now), range.upperBound - 0.1)
        var step = ReelStep(start: start, end: min(range.upperBound, start + 1.5))
        step.title = ReelText("KEY \(plan.wrappedValue.keyCount + 1)", "要点 \(plan.wrappedValue.keyCount + 1)")
        plan.wrappedValue.steps.append(step)
        plan.wrappedValue.sort()
        chosenStep = step.id
        chosenMark = nil
    }

    /// Five steps over the clip, with marks to start from.
    private func startFiveKeys() {
        plan.wrappedValue.startFiveKeys(over: range, hand: hand)
        let first = plan.wrappedValue.steps.firstIndex { $0.kind == .key } ?? 0
        chosenStep = plan.wrappedValue.steps.indices.contains(first) ? plan.wrappedValue.steps[first].id : nil
        goTo(.step(first))
    }

    // MARK: A step

    @ViewBuilder private func stepEditor(_ index: Int) -> some View {
        let step = Binding(get: { plan.wrappedValue.steps[min(index, plan.wrappedValue.steps.count - 1)] },
                           set: { if plan.wrappedValue.steps.indices.contains(index) { plan.wrappedValue.steps[index] = $0 } })
        card(plan.wrappedValue.name(of: index), key: "Step", summary: plan.wrappedValue.title(of: index)[plan.wrappedValue.language]) {
            field("Title", text: step.title, help: step.wrappedValue.kind == .ending
                  ? "The ending's title, big, lettered in 3D. Empty: the opening's title again (or none)."
                  : "The step's name, big, lettered in 3D (\"UNIT TURN\").")
            field("Under it", text: step.subtitle, help: "A line under the title: what to do (\"Left hand stays on the throat\").")
            field("Tip", text: step.tip, help: "A short tip in a pill with a tick (\"HAND UP\"). Empty: none.")
            HStack(spacing: 6) {
                Text("From \(Self.seconds(step.wrappedValue.start)) to \(Self.seconds(step.wrappedValue.end))")
                    .font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
                Spacer()
                Button("Start here") { plan.wrappedValue.start(index, at: now) }
                .buttonStyle(ChipStyle(active: false))
                .help(plan.wrappedValue.stepBefore(index) == nil ? "The step starts at the moment shown."
                      : "The step starts at the moment shown, and the step before ends there: this one starts where its camera ended, so the two run on as one.")
                Button("End here") { plan.wrappedValue.end(index, at: now) }
                    .buttonStyle(ChipStyle(active: false))
                    .help(plan.wrappedValue.stepAfter(index) == nil ? "The step ends at the moment shown."
                          : "The step ends at the moment shown, and the step after starts there, where this one's camera ends: the two run on as one.")
            }
            slider("Stops for", value: step.pause, in: 0...3, said: String(format: "%.1f s", step.wrappedValue.pause),
                   help: "How long the movement stops at the step's key moment, so the marks and the tip can be read. 0: it doesn't stop.")
            HStack(spacing: 6) {
                Text(step.wrappedValue.pauseAt == nil ? "Stops at its end" : "Stops at \(Self.seconds(step.wrappedValue.stop))")
                    .font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
                Spacer()
                Button("Stop here") {
                    step.wrappedValue.pauseAt = min(step.wrappedValue.end, max(step.wrappedValue.start, now))
                }
                .buttonStyle(ChipStyle(active: false))
                .disabled(now < step.wrappedValue.start || now > step.wrappedValue.end)
                .help("The step stops at the moment shown (its key moment: contact, the racket's drop), then plays on to its end.")
                if step.wrappedValue.pauseAt != nil {
                    Button { step.wrappedValue.pauseAt = nil } label: { Image(systemName: "arrow.counterclockwise") }
                        .buttonStyle(.plain)
                        .help("Stop at the step's end again.")
                }
            }
            speed(step.speed, help: "How fast the step plays: slow motion for the moment that matters.")
            Toggle("Fade in from dark", isOn: step.fade)
                .font(.callout)
                .help("A moment of dark before this step. Off: it follows straight on from what came before, as one video.")
            camera(step, index: index)
            tour(step, index: index)
            HStack {
                Menu {
                    ForEach(ReelMark.Kind.allCases) { kind in
                        Button { addMark(kind, to: step) } label: { Label(kind.title, systemImage: kind.symbol) }
                            .help(kind.help)
                    }
                } label: { Label("Add a mark", systemImage: "plus.circle") }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .fixedSize()
                    .help("Put a mark on the body for this step: a ring, a halo, an arrow, a line, an impact, a trail, an angle or a tag. It follows the joint it's on.")
                Spacer()
            }
            ForEach(step.wrappedValue.marks) { mark in
                if let at = step.wrappedValue.marks.firstIndex(where: { $0.id == mark.id }) {
                    markRow(Binding(get: { step.wrappedValue.marks.indices.contains(at) ? step.wrappedValue.marks[at] : mark },
                                    set: { if step.wrappedValue.marks.indices.contains(at) { step.wrappedValue.marks[at] = $0 } }),
                            length: step.wrappedValue.end - step.wrappedValue.start,
                            delete: { step.wrappedValue.marks.removeAll { $0.id == mark.id } })
                }
            }
            Divider().padding(.top, 4)
            HStack {
                Spacer()
                Button(role: .destructive) {
                    plan.wrappedValue.steps.remove(at: index)
                    chosenStep = nil
                } label: {
                    Label(step.wrappedValue.kind == .key ? "Delete this step" : "Take this away", systemImage: "trash")
                        .foregroundStyle(.red)
                }
                .buttonStyle(ChipStyle(active: false))
                .help(step.wrappedValue.kind == .key ? "Delete this step and its marks." : "Take this away (the tick in Opening and ending puts it back).")
            }
        }
    }

    private func addMark(_ kind: ReelMark.Kind, to step: Binding<ReelStep>) {
        let side = hand == .left ? "Left" : "Right"
        var joint = kind.startJoint
        if joint.hasPrefix("Right") { joint = side + joint.dropFirst(5) }
        let mark = ReelMark(kind: kind, joint: joint)
        step.wrappedValue.marks.append(mark)
        chosenMark = mark.id
    }

    private func markRow(_ mark: Binding<ReelMark>, length: Double, delete: @escaping () -> Void) -> some View {
        let m = mark.wrappedValue
        let open = chosenMark == m.id
        return VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.snappy) { chosenMark = open ? nil : m.id } } label: {
                HStack {
                    Image(systemName: m.kind.symbol).foregroundStyle(Theme.accent).frame(width: 18)
                    Text(m.kind.title).font(.system(size: 12, weight: .semibold))
                    Text(ReelJoints.name(m.joint)).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                    Spacer()
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(open ? "Fold this mark away." : "Change this mark: where it is, how it comes in, how big.")
            if open {
                Picker("At", selection: mark.joint) {
                    ForEach(ReelJoints.all, id: \.joint) { Text($0.name).tag($0.joint) }
                }
                .help("The joint the mark is at: it follows it as the body moves.")
                if [.arrow, .halo].contains(m.kind) {
                    Picker(m.kind == .arrow ? "To" : "Facing", selection: mark.to) {
                        Text(m.kind == .arrow ? "Out from it" : "Its own way").tag(String?.none)
                        ForEach(ReelJoints.all, id: \.joint) { Text($0.name).tag(String?.some($0.joint)) }
                    }
                    .help(m.kind == .arrow ? "Where the arrow goes: to another joint, or out from this one." : "The halo stands across the line to this joint (round the racket: across its handle).")
                }
                if [.guide, .tag].contains(m.kind) {
                    field("Words", text: mark.label, help: "The words beside the mark.")
                }
                Picker("Comes in", selection: mark.motion) {
                    ForEach(ReelMark.Motion.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .help("How the mark comes in: drawn on, popping in with a bounce, pulsing, or fading in.")
                if [.ring, .halo, .burst, .swing, .trail].contains(m.kind) {
                    slider(m.kind == .trail ? "Length" : "Size", value: mark.size, in: m.kind == .trail ? 0.1...1.2 : 0.04...0.8,
                           said: m.kind == .trail ? String(format: "%.1f s", m.size) : "\(Int(m.size * 100)) cm",
                           help: m.kind == .trail ? "How far back the trail reaches, in seconds." : "How big the mark is, in the body's own scale: it stays the same size on the body as the view comes closer.")
                }
                slider("Comes in after", value: mark.delay, in: 0...max(0.1, length), said: String(format: "%.2f s", m.delay),
                       help: "How long after the step starts the mark comes in.")
                HStack {
                    if [.ring, .halo, .arrow, .swing, .guide, .plumb].contains(m.kind) {
                        Toggle("Dashed", isOn: mark.dashed)
                            .help("A dashed line, its dashes running along it.")
                    }
                    Spacer()
                    Button(role: .destructive, action: delete) { Image(systemName: "trash") }
                        .buttonStyle(ChipStyle(active: false))
                        .help("Delete this mark.")
                }
            }
        }
        .font(.callout)
        .padding(8)
        .background(Color.white.opacity(open ? 0.08 : 0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: Pieces

    /// A section, folded to its title (and a word on what's in it) until opened.
    private func card<Content: View>(_ title: String, key: String? = nil, summary: String = "", @ViewBuilder content: () -> Content) -> some View {
        let key = key ?? title
        let open = opened.contains(key)
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.snappy) { if open { opened.remove(key) } else { opened.insert(key) } }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .heavy))
                        .rotationEffect(.degrees(open ? 90 : 0))
                    Text(title.uppercased()).font(.system(size: 10, weight: .heavy)).tracking(1.2)
                    Spacer()
                    if !open && !summary.isEmpty {
                        Text(summary).font(.caption2).lineLimit(1)
                    }
                }
                .foregroundStyle(Theme.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(open ? "Fold this section away." : "Open this section.")
            if open { content() }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).stroke(Theme.line))
    }

    /// Words in both languages: the one the reel shows first, the other under it.
    private func field(_ title: String, text: Binding<ReelText>, help: String) -> some View {
        let shown = plan.wrappedValue.language
        let missing = text.wrappedValue.untranslated
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(title).font(.caption).foregroundStyle(Theme.secondary)
                if missing {
                    Image(systemName: "exclamationmark.circle.fill").font(.caption2).foregroundStyle(.orange)
                        .help("Said in one language only: the other version of the reel shows nothing here.")
                }
            }
            ForEach([shown] + ReelLanguage.allCases.filter { $0 != shown }) { language in
                HStack(spacing: 6) {
                    Text(language == .en ? "EN" : "中")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(language == shown ? Theme.onAccent : Theme.secondary)
                        .frame(width: 22, height: 18)
                        .background(language == shown ? Theme.accent : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                    TextField(language == .en ? title : "中文", text: text[language])
                        .focused($typingIn, equals: "\(title)-\(language.rawValue)")
                        .textFieldStyle(.roundedBorder)
                        .opacity(language == shown ? 1 : 0.75)
                        .help(help + (language == .en ? " (In English.)" : " (In Chinese.)"))
                }
            }
        }
    }

    /// The step's camera: where it starts, whether it moves and when (over its last seconds, or all of
    /// it), where it ends; each angle set exactly (as the court's is), or by turning the view there.
    @ViewBuilder private func camera(_ step: Binding<ReelStep>, index: Int) -> some View {
        let p = plan.wrappedValue
        let moves = p.endCamera(of: index) != nil
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Camera").font(.caption).foregroundStyle(Theme.secondary)
                Spacer()
                Button("Copy to all") { plan.wrappedValue.copyCamera(index, to: Array(p.steps.indices)) }
                    .buttonStyle(ChipStyle(active: false))
                    .disabled(p.steps.count < 2)
                    .help("Give every other step this step's camera: where it starts, how it moves and where it ends.")
                Menu {
                    ForEach(p.steps.indices.filter { $0 != index }, id: \.self) { other in
                        Button(p.name(of: other) + (p.title(of: other)[p.language].isEmpty ? "" : " · " + p.title(of: other)[p.language])) {
                            plan.wrappedValue.copyCamera(index, to: [other])
                        }
                    }
                } label: { Image(systemName: "doc.on.doc") }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .disabled(p.steps.count < 2)
                    .help("Copy this step's camera to one other step.")
            }
            HStack(spacing: 6) {
                Text("Starts at").font(.caption.weight(.semibold))
                if step.wrappedValue.follows, let before = p.stepBefore(index) {
                    Text("(where \(p.name(of: before)) ends)").font(.caption2).foregroundStyle(Theme.secondary)
                } else if step.wrappedValue.camera == nil {
                    Text("(the reel's view)").font(.caption2).foregroundStyle(Theme.secondary)
                }
                Spacer()
                if p.stepBefore(index) != nil {
                    Button { step.wrappedValue.follows.toggle(); if step.wrappedValue.follows { step.wrappedValue.startAngle = nil } } label: {
                        Image(systemName: step.wrappedValue.follows ? "link" : "link.badge.plus")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(step.wrappedValue.follows ? Theme.accent : Theme.secondary)
                    .help(step.wrappedValue.follows ? "Joined to the step before: it starts where that one's camera ends. Click to give it a start of its own."
                          : "Join to the step before: start where its camera ends, so the two run on as one.")
                }
                Button { goToMoment(index, false) } label: { Image(systemName: "eye") }
                    .buttonStyle(.plain)
                    .help("Go to the step's start: turning the view there sets where it starts.")
                if step.wrappedValue.camera != nil {
                    Button { step.wrappedValue.camera = nil; step.wrappedValue.startAngle = nil } label: { Image(systemName: "arrow.counterclockwise") }
                        .buttonStyle(.plain)
                        .help("Start from the reel's own view again (as steps with no angle of their own do).")
                }
            }
            angle(Binding(get: { plan.wrappedValue.startCamera(of: index) },
                          set: { view in
                              plan.wrappedValue.ownCamera(index)
                              plan.wrappedValue.steps[index].camera = ReelCamera(view)
                              plan.wrappedValue.steps[index].startAngle = nil
                          }),
                  what: "it starts", key: "\(index)-start",
                  linked: step.wrappedValue.startAngle, link: { plan.wrappedValue.link(index, end: false, to: $0) })
            HStack(spacing: 6) {
                Text("Moves").font(.caption.weight(.semibold))
                Spacer()
                Menu {
                    Button("Still") {
                        plan.wrappedValue.ownCamera(index)
                        plan.wrappedValue.steps[index].endCamera = nil
                        plan.wrappedValue.steps[index].endAngle = nil
                    }
                    Divider()
                    ForEach(Self.cameraMoves, id: \.name) { move in
                        Button(move.name) {
                            plan.wrappedValue.ownCamera(index)
                            plan.wrappedValue.steps[index].endCamera = ReelCamera(move.end(plan.wrappedValue.startCamera(of: index)))
                            plan.wrappedValue.steps[index].endAngle = nil
                        }
                    }
                } label: { Text(moves ? "To its end angle" : "Still").font(.caption) }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Whether the camera moves in this step, from where it starts to where it ends: pick a move to start from, then set the end exactly below (or by turning the view at the step's end).")
            }
            if moves {
                HStack(spacing: 4) {
                    Text("Way").font(.caption).foregroundStyle(Theme.secondary)
                    Spacer()
                    ForEach(ReelStep.Way.allCases) { way in
                        Button(way.title) { step.wrappedValue.way = way }
                            .buttonStyle(ChipStyle(active: step.wrappedValue.way == way))
                            .help(way == .shorter ? "Round the body the shorter way from where it starts to where it ends."
                                  : way == .left ? "Round the body to the left, from where it starts to where it ends (the same angle: all the way round)."
                                  : "Round the body to the right, from where it starts to where it ends (the same angle: all the way round).")
                    }
                }
                HStack(spacing: 4) {
                    Text("When").font(.caption).foregroundStyle(Theme.secondary)
                    Spacer()
                    let over = step.wrappedValue.endCamera == nil ? ReelStep.MoveSpan.whole : step.wrappedValue.moveOver
                    Button("At the end") { plan.wrappedValue.ownCamera(index); plan.wrappedValue.steps[index].moveOver = .end }
                        .buttonStyle(ChipStyle(active: over == .end))
                        .help("The camera moves over the step's last seconds, after its stop.")
                    Button("All the step") { plan.wrappedValue.ownCamera(index); plan.wrappedValue.steps[index].moveOver = .whole }
                        .buttonStyle(ChipStyle(active: over == .whole))
                        .help("The camera moves slowly over the whole step, from its start to its end.")
                    Button("From–to") {
                        plan.wrappedValue.ownCamera(index)
                        if plan.wrappedValue.steps[index].moveOver != .between, let part = momentNow(), case .step(index) = part.part, part.length > 0 {
                            // (Starting from what it does now.)
                            let span = plan.wrappedValue.moveSpan(index, length: part.length)
                            plan.wrappedValue.steps[index].moveFrom = span.from
                            plan.wrappedValue.steps[index].moveTo = span.from + span.length
                        }
                        plan.wrappedValue.steps[index].moveOver = .between
                    }
                        .buttonStyle(ChipStyle(active: over == .between))
                        .help("The camera moves between two moments of the step you set: play to where it should start moving and to where it should be there.")
                }
                if step.wrappedValue.endCamera != nil && step.wrappedValue.moveOver == .between {
                    HStack(spacing: 6) {
                        Text(String(format: "%.1f s to %.1f s into the step", step.wrappedValue.moveFrom, step.wrappedValue.moveTo))
                            .font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
                        Spacer()
                        let here: Double? = { if let m = momentNow(), case .step(index) = m.part { return m.local }; return nil }()
                        Button("Moves from here") { if let here { step.wrappedValue.moveFrom = here; step.wrappedValue.moveTo = max(step.wrappedValue.moveTo, here + 0.1) } }
                            .buttonStyle(ChipStyle(active: false))
                            .disabled(here == nil)
                            .help("The camera starts moving at the moment the reel's at now (in this step).")
                        Button("There by here") { if let here { step.wrappedValue.moveTo = here; step.wrappedValue.moveFrom = min(step.wrappedValue.moveFrom, here - 0.1) } }
                            .buttonStyle(ChipStyle(active: false))
                            .disabled(here == nil)
                            .help("The camera's at its end angle by the moment the reel's at now (in this step), and stays there.")
                    }
                }
                if step.wrappedValue.endCamera != nil && step.wrappedValue.moveOver == .end {
                    slider("Takes", value: step.moveLength, in: 0.3...4, said: String(format: "%.1f s", step.wrappedValue.moveLength),
                           help: "How long the camera takes to get to its end angle, at the end of the step.")
                }
                HStack(spacing: 6) {
                    Text("Ends at").font(.caption.weight(.semibold))
                    Spacer()
                    Button { goToMoment(index, true) } label: { Image(systemName: "eye") }
                        .buttonStyle(.plain)
                        .help("Go to the step's end: turning the view there sets where it ends.")
                }
                angle(Binding(get: { plan.wrappedValue.endCamera(of: index) ?? plan.wrappedValue.startCamera(of: index) },
                              set: { view in
                                  plan.wrappedValue.ownCamera(index)
                                  plan.wrappedValue.steps[index].endCamera = ReelCamera(view)
                                  plan.wrappedValue.steps[index].endAngle = nil
                              }),
                      what: "it ends", key: "\(index)-end",
                      linked: step.wrappedValue.endAngle, link: { plan.wrappedValue.link(index, end: true, to: $0) })
            }
        }
    }

    /// Moves to start from: where each ends, from where the step starts.
    private static let cameraMoves: [(name: String, end: (StageCamera) -> StageCamera)] = [
        ("Round to the left, 35°", { var c = $0; c.yaw -= 35 * .pi / 180; return c }),
        ("Round to the right, 35°", { var c = $0; c.yaw += 35 * .pi / 180; return c }),
        ("Round to the left, 90°", { var c = $0; c.yaw -= .pi / 2; return c }),
        ("Round to the right, 90°", { var c = $0; c.yaw += .pi / 2; return c }),
        ("Push in", { var c = $0; c.distance *= 0.68; return c }),
        ("Pull out", { var c = $0; c.distance *= 1.35; return c }),
        ("Rise", { var c = $0; c.pitch = min(1.4, c.pitch + 0.45); return c }),
        ("Lower", { var c = $0; c.pitch = max(-0.15, c.pitch - 0.3); return c }),
    ]

    /// An angle: chosen from the reel's camera angles (or the four sides), its exact round, up and
    /// distance folded away under it.
    /// (`linked`: the camera angle it is, and follows; `link`: makes it one, nil where it can't be.)
    private func angle(_ view: Binding<StageCamera>, what: String, key: String,
                       linked: UUID? = nil, link: ((UUID) -> Void)? = nil) -> some View {
        let p = plan.wrappedValue
        let shown = view.wrappedValue
        let follows = p.saved(linked)
        let name = follows?.name
            ?? Self.presets.first { ReelCamera.same($0.camera, shown, distance: false) }?.name
        let open = exact.contains(key)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Menu {
                    if !p.savedAngles.isEmpty {
                        Section("Camera angles") {
                            ForEach(p.savedAngles) { saved in
                                Button(saved.name) {
                                    if let link { link(saved.id) } else { view.wrappedValue = saved.camera.camera }
                                }
                            }
                        }
                    }
                    Section("Sides (as far as it is)") {
                        ForEach(Self.presets, id: \.name) { preset in
                            Button(preset.name) {
                                view.wrappedValue = StageCamera(yaw: preset.camera.yaw, pitch: preset.camera.pitch, distance: shown.distance)
                            }
                        }
                    }
                    Divider()
                    Button("Keep as a camera angle") {
                        let id = saveAngle(shown)
                        link?(id)
                    }
                } label: {
                    HStack(spacing: 3) {
                        if follows != nil { Image(systemName: "link") }
                        Text(name ?? "Own angle")
                    }
                    .font(.caption)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(follows != nil
                      ? "Where \(what): the camera angle \"\(follows!.name)\", linked, so changing that angle changes this too. Set it by hand (or turn the view) to make it its own again."
                      : "Choose where the camera is where \(what): one of the reel's camera angles (linked: change the angle, and this follows), or a side. Or keep this one as a camera angle, to use again.")
                Text(ReelCamera.said(shown)).font(.caption2.monospacedDigit()).foregroundStyle(Theme.secondary).lineLimit(1)
                Spacer()
                Button {
                    withAnimation(.snappy) { if open { exact.remove(key) } else { exact.insert(key) } }
                } label: { Image(systemName: open ? "chevron.up" : "slider.horizontal.3") }
                    .buttonStyle(.plain)
                    .help(open ? "Fold the exact angle away." : "Set the angle exactly: how far round, how high, how far away.")
            }
            if open { sliders(view, what: what) }
        }
    }

    /// The view kept as a camera angle, named in turn (rename it in Camera angles).
    @discardableResult private func saveAngle(_ view: StageCamera) -> UUID {
        let n = plan.wrappedValue.savedAngles.count + 1
        let angle = ReelAngle(name: String(localized: "Angle \(n)"), camera: ReelCamera(view))
        plan.wrappedValue.savedAngles.append(angle)
        opened.insert("Camera angles")
        return angle.id
    }

    // MARK: Camera angles

    /// The reel's camera angles: kept by name, to choose wherever an angle's set.
    private var savedAngles: some View {
        let kept = plan.wrappedValue.savedAngles
        return card("Camera angles", summary: kept.isEmpty ? "None" : "\(kept.count) kept") {
            Text("Keep the angles you like by name, then choose them for any step's start or end, or for the other views.")
                .font(.caption).foregroundStyle(Theme.secondary)
            Button { saveAngle(viewNow()) } label: { Label("Keep the view shown", systemImage: "plus") }
                .buttonStyle(ChipStyle(active: true))
                .help("Keep where the reel's view looks from now as a camera angle: turn the view first, then name it.")
            ForEach(kept) { saved in
                let angle = Binding(get: { plan.wrappedValue.savedAngles.first { $0.id == saved.id } ?? saved },
                                    set: { new in
                                        if let at = plan.wrappedValue.savedAngles.firstIndex(where: { $0.id == saved.id }) {
                                            plan.wrappedValue.savedAngles[at] = new
                                        }
                                    })
                let key = "saved-" + saved.id.uuidString
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        TextField("Name", text: angle.name)
                            .textFieldStyle(.roundedBorder)
                            .font(.callout)
                            .focused($typingIn, equals: key)
                            .help("The angle's name, as it's listed wherever an angle's chosen.")
                        Button { angle.wrappedValue.camera = ReelCamera(viewNow()) } label: { Image(systemName: "camera.viewfinder") }
                            .buttonStyle(.plain)
                            .help("Make this angle where the reel's view looks from now.")
                        Button {
                            withAnimation(.snappy) { if exact.contains(key) { exact.remove(key) } else { exact.insert(key) } }
                        } label: { Image(systemName: exact.contains(key) ? "chevron.up" : "slider.horizontal.3") }
                            .buttonStyle(.plain)
                            .help(exact.contains(key) ? "Fold the exact angle away." : "Set the angle exactly: how far round, how high, how far away.")
                        Button(role: .destructive) { plan.wrappedValue.forgetAngle(saved.id) } label: { Image(systemName: "trash") }
                            .buttonStyle(.plain)
                            .help("Forget this angle (steps that use it keep where it looks from, as angles of their own).")
                    }
                    let used = plan.wrappedValue.steps.filter { $0.startAngle == saved.id || ($0.endCamera != nil && $0.endAngle == saved.id) }.count
                    Text(ReelCamera.said(saved.camera.camera) + (used == 0 ? "" : " · " + String(localized: "\(used) step\(used == 1 ? "" : "s") follow it")))
                        .font(.caption2.monospacedDigit()).foregroundStyle(Theme.secondary)
                    if exact.contains(key) {
                        sliders(Binding(get: { angle.wrappedValue.camera.camera }, set: { angle.wrappedValue.camera = ReelCamera($0) }),
                                what: "this angle is")
                    }
                }
                .padding(8)
                .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }

    /// A view set exactly: how far round the body, how high, how far away.
    private func sliders(_ view: Binding<StageCamera>, what: String) -> some View {
        let round = Binding(get: {
            var d = (view.wrappedValue.yaw * 180 / .pi).truncatingRemainder(dividingBy: 360)
            if d > 180 { d -= 360 } else if d <= -180 { d += 360 }
            return d
        }, set: { (d: Double) in var c = view.wrappedValue; c.yaw = d.rounded() * .pi / 180; view.wrappedValue = c })
        let up = Binding(get: { view.wrappedValue.pitch * 180 / .pi },
                         set: { (d: Double) in var c = view.wrappedValue; c.pitch = d.rounded() * .pi / 180; view.wrappedValue = c })
        let far = Binding(get: { view.wrappedValue.distance },
                          set: { (d: Double) in var c = view.wrappedValue; c.distance = (d * 10).rounded() / 10; view.wrappedValue = c })
        return VStack(spacing: 2) {
            slider("Round", value: round, in: -180...180, said: String(format: "%.0f°", round.wrappedValue),
                   help: "How far round the body the camera is where \(what): 0° in front, 90° side on, 180° behind (as the court's Faces).")
            slider("Up", value: up, in: -10...85, said: String(format: "%.0f°", up.wrappedValue),
                   help: "How high the camera is where \(what): 0° level with the body, 85° looking straight down.")
            slider("Distance", value: far, in: 1.5...12, said: String(format: "%.1f m", far.wrappedValue),
                   help: "How far from the body the camera is where \(what), in metres: nearer is bigger.")
        }
    }

    /// Where the camera goes while the step's stopped: each stop with its words, how far round, up and near,
    /// how long it takes to get there and stays.
    @ViewBuilder private func tour(_ step: Binding<ReelStep>, index: Int) -> some View {
        let way: Double = hand == .left ? -1 : 1
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Camera stops").font(.caption).foregroundStyle(Theme.secondary)
                Spacer()
                Button {
                    step.wrappedValue.tour = ReelShot.round.map { var shot = $0; shot.turn *= way; return shot }
                    goToStop(index, 0)
                } label: { Label("360°", systemImage: "rotate.3d") }
                    .buttonStyle(ChipStyle(active: false))
                    .help("While it's stopped, the camera goes all the way round the body: the side, behind, the other side, from above, each held with its words, then on round to the start. Replaces the stops there are.")
                Button {
                    let last = step.wrappedValue.tour.last?.turn ?? 0
                    step.wrappedValue.tour.append(ReelShot(turn: last + 90 * way, zoom: 1.2))
                    goToStop(index, step.wrappedValue.tour.count - 1)
                } label: { Image(systemName: "plus") }
                    .buttonStyle(ChipStyle(active: false))
                    .help("Add a camera stop: while it's stopped, the camera glides there, nearer or further, and holds with its words. Turn the view while it's there to set it.")
            }
            if step.wrappedValue.tour.isEmpty {
                Text("While it's stopped, the camera can glide round the body to other views, nearer or further, saying something at each.")
                    .font(.caption2).foregroundStyle(Theme.secondary)
            } else {
                Text("Go to a stop and turn the view to set where it looks from.")
                    .font(.caption2).foregroundStyle(Theme.secondary)
            }
            ForEach(Array(step.wrappedValue.tour.enumerated()), id: \.element.id) { j, shot in
                let stop = Binding(get: { step.wrappedValue.tour.indices.contains(j) ? step.wrappedValue.tour[j] : shot },
                                   set: { if step.wrappedValue.tour.indices.contains(j) { step.wrappedValue.tour[j] = $0 } })
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("Stop \(j + 1)").font(.caption.weight(.semibold))
                        Spacer()
                        Button { goToStop(index, j) } label: { Image(systemName: "eye") }
                            .buttonStyle(.plain)
                            .help("Go to this stop, to see it (and turn the view to set it).")
                        Button {
                            if j > 0 { step.wrappedValue.tour.swapAt(j, j - 1) }
                        } label: { Image(systemName: "arrow.up") }
                            .buttonStyle(.plain)
                            .disabled(j == 0)
                            .help("Make this stop come before the one above.")
                        Button(role: .destructive) { step.wrappedValue.tour.removeAll { $0.id == shot.id } } label: { Image(systemName: "trash") }
                            .buttonStyle(.plain)
                            .help("Take this stop away.")
                    }
                    field("Says", text: stop.note, help: "What it says while the camera's here, low down across the middle. Empty: nothing.")
                    slider("Round", value: stop.turn, in: -360...360, said: String(format: "%.0f°", shot.turn),
                           help: "How far round the body from the step's view: 90°, side on; 180°, from behind; 360°, all the way round.")
                    slider("Up", value: stop.tilt, in: -20...70, said: String(format: "%.0f°", shot.tilt),
                           help: "Higher (looking down on the body) or lower than the step's view.")
                    slider("Zoom", value: stop.zoom, in: 0.5...2.5, said: String(format: "%.1f×", shot.zoom),
                           help: "Nearer (more than 1×) or further (less) than the step's view.")
                    slider("Gets there in", value: stop.travel, in: 0.3...3, said: String(format: "%.1f s", shot.travel),
                           help: "How long the camera takes to glide here.")
                    slider("Stays", value: stop.hold, in: 0.4...5, said: String(format: "%.1f s", shot.hold),
                           help: "How long it holds here, with its words.")
                }
                .padding(8)
                .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }

    private func slider(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, said: String, help: String) -> some View {
        HStack {
            Text(title).font(.caption).foregroundStyle(Theme.secondary).frame(width: 92, alignment: .leading)
            Slider(value: value, in: range).controlSize(.small).help(help)
            Text(said).font(.caption.monospacedDigit()).frame(width: 46, alignment: .trailing)
        }
    }

    static func seconds(_ s: Double) -> String { String(format: "%.2f s", s) }
}

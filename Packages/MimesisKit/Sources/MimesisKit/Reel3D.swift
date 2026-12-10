import MotionCore
import MotionKit
import SwiftUI
import simd

// MARK: What a reel is

/// The languages a reel is made in: each version shows its own words only.
enum ReelLanguage: String, Codable, CaseIterable, Identifiable {
    case en, zh
    var id: String { rawValue }
    var title: String { self == .en ? "English" : "中文" }
}

/// Words in a reel, in each of its languages.
struct ReelText: Codable, Hashable, ExpressibleByStringLiteral {
    var en = ""
    var zh = ""

    init(_ en: String, _ zh: String = "") {
        self.en = en
        self.zh = zh
    }

    init(stringLiteral value: String) { en = value }

    subscript(language: ReelLanguage) -> String {
        get { language == .en ? en : zh }
        set { if language == .en { en = newValue } else { zh = newValue } }
    }

    var isEmpty: Bool { en.isEmpty && zh.isEmpty }
    /// Said in one language but not in the other.
    var untranslated: Bool { en.isEmpty != zh.isEmpty }

    private enum Keys: String, CodingKey { case en, zh }

    init(from decoder: Decoder) throws {
        // (Kept before there were two languages: the words alone, in English.)
        if let alone = try? decoder.singleValueContainer().decode(String.self) {
            en = alone
            return
        }
        let c = try decoder.container(keyedBy: Keys.self)
        en = try c.decodeIfPresent(String.self, forKey: .en) ?? ""
        zh = try c.decodeIfPresent(String.self, forKey: .zh) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(en, forKey: .en)
        try c.encode(zh, forKey: .zh)
    }
}

/// A short vertical clip made from one clip's 3D: steps, each a stretch of the movement with a title, a
/// line under it, a tip, and marks over the body that follow it (rings, arrows, lines). Kept in the
/// project with the clip (`StoredReel`).
struct ReelPlan: Codable, Hashable {
    /// The small line along the top, on every step.
    var header = ReelText("MY FOREHAND · KEYS", "我的正手 · 要点")
    /// The language shown (each version of the reel is in one).
    var language = ReelLanguage.en
    var steps: [ReelStep] = []
    /// How the mannequin looks and what it stands on.
    var skin = StageSkin.ink
    /// The mannequin's colour (`#RRGGBB`): a grid's lines, clay, the glow, the metal's tint; nil, the
    /// skin's own (or the clip's).
    var bodyColor: String?
    var floor = StageFloor.court
    /// Which way the court lies, in degrees round the player: 0, in front (the player faces the net).
    var courtTurn = 0.0
    /// Where the player stands on the court (set from the app's look when the video's made; not kept).
    var courtSpot = StageFloor.standardSpot
    /// How the court looks (set from the app's look when the video's made; not kept).
    var court = CourtLook()
    /// One view of the body, two (one above the other), or a small second one in the corner.
    var angles = ReelAngles.one
    var camera = ReelCamera(StageCamera(yaw: 0.6, pitch: 0.12, distance: 4.6))
    var second = ReelCamera(.side)
    /// The third and fourth views' (three or four views).
    var more = [ReelCamera(.front), ReelCamera(.behind)]
    /// Where the small view goes (inset): moved and sized by hand.
    var inset = ReelRect.corner
    /// Where the line between views side by side falls (a share of the reel's width), and between views
    /// one over the other (a share of the views' height): dragged by hand; nil, the layout's own.
    var splitAcross: Double?
    var splitDown: Double?
    /// What's said at the very end (empty: nothing).
    var ending = ReelText("SAVE THIS FOR YOUR NEXT HIT", "收藏起来，下次练球用")
    /// The dots that show how far through the steps it is.
    var showsProgress = true
    /// A song under it (none: silent).
    var music: ReelMusic?
    /// Sound effects, each at its moment.
    var effects: [ReelEffect] = []
    /// How its words look, and where they go.
    var look = ReelWords()
    /// Camera angles kept by name, to choose wherever an angle's set.
    var savedAngles: [ReelAngle] = []

    /// (To start with: the steps, then the whole movement again at the end.)
    init() { steps = [.ending()] }

    private enum Keys: String, CodingKey { case header, language, steps, skin, bodyColor, floor, courtTurn, angles, camera, second, more, inset, intro, outro, ending, showsProgress, music, effects, look, splitAcross, splitDown, savedAngles }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let made = ReelPlan()
        header = try c.decodeIfPresent(ReelText.self, forKey: .header) ?? made.header
        language = try c.decodeIfPresent(ReelLanguage.self, forKey: .language) ?? .en
        steps = try c.decodeIfPresent([ReelStep].self, forKey: .steps) ?? []
        skin = try c.decodeIfPresent(StageSkin.self, forKey: .skin) ?? made.skin
        bodyColor = try c.decodeIfPresent(String.self, forKey: .bodyColor)
        floor = try c.decodeIfPresent(StageFloor.self, forKey: .floor) ?? made.floor
        courtTurn = try c.decodeIfPresent(Double.self, forKey: .courtTurn) ?? 0
        angles = try c.decodeIfPresent(ReelAngles.self, forKey: .angles) ?? made.angles
        camera = try c.decodeIfPresent(ReelCamera.self, forKey: .camera) ?? made.camera
        second = try c.decodeIfPresent(ReelCamera.self, forKey: .second) ?? made.second
        more = try c.decodeIfPresent([ReelCamera].self, forKey: .more) ?? made.more
        if more.count < 2 { more += made.more.suffix(2 - more.count) }
        inset = try c.decodeIfPresent(ReelRect.self, forKey: .inset) ?? made.inset
        splitAcross = try c.decodeIfPresent(Double.self, forKey: .splitAcross)
        splitDown = try c.decodeIfPresent(Double.self, forKey: .splitDown)
        // (Kept before the opening and the ending were steps: made steps of, as they were.)
        if !steps.contains(where: { $0.kind != .key }) {
            struct Lined: Decodable { var subtitle: ReelText? }
            if let intro = try c.decodeIfPresent(ReelBookend.self, forKey: .intro), intro.on {
                var opening = ReelStep.opening(title: intro.title)
                if try c.decodeIfPresent(Lined.self, forKey: .intro)?.subtitle != nil { opening.subtitle = intro.subtitle }
                opening.speed = intro.speed
                steps.insert(opening, at: 0)
                // (Its fade to dark: the step after comes in from it.)
                if intro.fade, steps.count > 1 { steps[1].fade = true }
            }
            let outro = try c.decodeIfPresent(ReelBookend.self, forKey: .outro)
            if outro?.on ?? true {
                var ending = ReelStep.ending()
                if let outro {
                    ending.title = outro.title
                    if try c.decodeIfPresent(Lined.self, forKey: .outro)?.subtitle != nil { ending.subtitle = outro.subtitle }
                    ending.speed = outro.speed
                    ending.fade = outro.fade
                }
                steps.append(ending)
            }
        }
        ending = try c.decodeIfPresent(ReelText.self, forKey: .ending) ?? made.ending
        showsProgress = try c.decodeIfPresent(Bool.self, forKey: .showsProgress) ?? true
        music = try? c.decodeIfPresent(ReelMusic.self, forKey: .music)
        effects = (try? c.decodeIfPresent([ReelEffect].self, forKey: .effects)) ?? []
        look = (try? c.decodeIfPresent(ReelWords.self, forKey: .look)) ?? ReelWords()
        savedAngles = (try? c.decodeIfPresent([ReelAngle].self, forKey: .savedAngles)) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(header, forKey: .header)
        try c.encode(language, forKey: .language)
        try c.encode(steps, forKey: .steps)
        try c.encode(skin, forKey: .skin)
        try c.encodeIfPresent(bodyColor, forKey: .bodyColor)
        try c.encode(floor, forKey: .floor)
        try c.encode(courtTurn, forKey: .courtTurn)
        try c.encode(angles, forKey: .angles)
        try c.encode(camera, forKey: .camera)
        try c.encode(second, forKey: .second)
        try c.encode(more, forKey: .more)
        try c.encode(inset, forKey: .inset)
        try c.encodeIfPresent(splitAcross, forKey: .splitAcross)
        try c.encodeIfPresent(splitDown, forKey: .splitDown)
        try c.encode(ending, forKey: .ending)
        try c.encode(showsProgress, forKey: .showsProgress)
        try c.encodeIfPresent(music, forKey: .music)
        if !effects.isEmpty { try c.encode(effects, forKey: .effects) }
        try c.encode(look, forKey: .look)
        if !savedAngles.isEmpty { try c.encode(savedAngles, forKey: .savedAngles) }
    }

    /// Where the main view looks from at a moment: as set, moved as its step moves it.
    func view(at moment: ReelTimeline.Moment?) -> StageCamera {
        guard let moment, case .step(let i) = moment.part, steps.indices.contains(i) else { return camera.camera }
        return steps[i].tourLook(at: moment.local).apply(to: moved(i, at: moment))
    }

    /// Where step `i`'s view looks from as it starts (following on: where the step before ends).
    func startCamera(of i: Int) -> StageCamera {
        guard steps.indices.contains(i) else { return camera.camera }
        if steps[i].follows, let before = stepBefore(i) { return endCamera(of: before) ?? startCamera(of: before) }
        return saved(steps[i].startAngle)?.camera.camera ?? steps[i].camera?.camera ?? camera.camera
    }

    /// One of the reel's camera angles, if it's still kept.
    func saved(_ id: UUID?) -> ReelAngle? {
        id.flatMap { id in savedAngles.first { $0.id == id } }
    }

    /// Step `i`'s start (or end) linked to camera angle `id`: it follows it, changed.
    mutating func link(_ i: Int, end: Bool, to id: UUID) {
        guard steps.indices.contains(i), let angle = saved(id) else { return }
        ownCamera(i)
        if end {
            steps[i].endCamera = angle.camera
            steps[i].endAngle = id
        } else {
            steps[i].camera = angle.camera
            steps[i].startAngle = id
            steps[i].follows = false
        }
    }

    /// Step `i`'s view at `moment` made camera angle `id` (chosen there): its start, or its end once it's
    /// more than half way there, as turning it by hand would set.
    mutating func link(_ i: Int, to id: UUID, at moment: ReelTimeline.Moment) {
        guard steps.indices.contains(i) else { return }
        ownCamera(i)
        link(i, end: steps[i].endCamera != nil && moveShare(i, at: moment) >= 0.5, to: id)
    }

    /// Camera angle `id` forgotten: steps that were it keep where it looked from, as angles of their own.
    mutating func forgetAngle(_ id: UUID) {
        guard let angle = saved(id) else { return }
        for i in steps.indices {
            if steps[i].startAngle == id { steps[i].camera = angle.camera; steps[i].startAngle = nil }
            if steps[i].endAngle == id { steps[i].endCamera = angle.camera; steps[i].endAngle = nil }
        }
        savedAngles.removeAll { $0.id == id }
    }

    /// Where it ends up, if it moves (a step made before with a `move` goes where that takes it).
    func endCamera(of i: Int) -> StageCamera? {
        guard steps.indices.contains(i) else { return nil }
        if let end = steps[i].endCamera { return saved(steps[i].endAngle)?.camera.camera ?? end.camera }
        return steps[i].move == .none ? nil : steps[i].move.apply(to: startCamera(of: i), at: 1)
    }

    /// When step `i`'s view moves, in seconds into the step (in the reel), for a step `length` long.
    func moveSpan(_ i: Int, length: Double) -> (from: Double, length: Double) {
        guard steps.indices.contains(i) else { return (0, length) }
        let step = steps[i]
        // (Made before, with a `move`: over all of it.)
        if step.endCamera == nil || step.moveOver == .whole { return (0, max(0.01, length)) }
        if step.moveOver == .between {
            let from = min(max(0, step.moveFrom), max(0, length - 0.05))
            return (from, max(0.05, min(length, step.moveTo) - from))
        }
        let span = min(max(0.1, step.moveLength), max(0.1, length))
        return (length - span, span)
    }

    /// How far step `i`'s view has gone from its start towards its end at `moment` (0 to 1, not eased).
    func moveShare(_ i: Int, at moment: ReelTimeline.Moment) -> Double {
        let span = moveSpan(i, length: moment.length)
        return min(1, max(0, (moment.local - span.from) / span.length))
    }

    /// The key step just before `i` (the one it can follow on from), if it's a key step too.
    func stepBefore(_ i: Int) -> Int? {
        guard steps.indices.contains(i), i > 0, steps[i].kind == .key, steps[i - 1].kind == .key else { return nil }
        return i - 1
    }

    /// The key step just after `i`.
    func stepAfter(_ i: Int) -> Int? {
        guard steps.indices.contains(i), i + 1 < steps.count, steps[i].kind == .key, steps[i + 1].kind == .key else { return nil }
        return i + 1
    }

    /// Step `i` starts at `t`: the step before now ends there, and this one starts where its camera
    /// ended, so the two run on as one.
    mutating func start(_ i: Int, at t: Double) {
        guard steps.indices.contains(i) else { return }
        steps[i].start = min(t, steps[i].end - 0.05)
        if let before = stepBefore(i) {
            steps[before].end = max(steps[before].start + 0.05, steps[i].start)
            steps[i].follows = true
            steps[i].startAngle = nil
            steps[i].fade = false
        }
        sort()
    }

    /// Step `i` ends at `t`: the step after starts there, where this one's camera ends.
    mutating func end(_ i: Int, at t: Double) {
        guard steps.indices.contains(i) else { return }
        steps[i].end = max(t, steps[i].start + 0.05)
        if let after = stepAfter(i) {
            steps[after].start = min(steps[i].end, steps[after].end - 0.05)
            steps[after].follows = true
            steps[after].startAngle = nil
            steps[after].fade = false
        }
        sort()
    }

    /// Step `i`'s view at `moment`, as it moves from its start to its end (its tour not counted).
    func moved(_ i: Int, at moment: ReelTimeline.Moment) -> StageCamera {
        let start = startCamera(of: i)
        guard let end = endCamera(of: i) else { return start }
        return ReelCamera.blend(start, end, Ease.inOut(moveShare(i, at: moment)), way: steps[i].way)
    }

    /// Step `i`'s view set to look from `view` at `moment` (turned by hand there): its start, or its end
    /// once it's more than half way there. (A `move` made before becomes an end of its own first.)
    mutating func setView(_ i: Int, _ view: StageCamera, at moment: ReelTimeline.Moment) {
        guard steps.indices.contains(i) else { return }
        ownCamera(i)
        // (Turned by hand: an angle of its own now, no longer one of the reel's.)
        if steps[i].endCamera != nil, moveShare(i, at: moment) >= 0.5 {
            steps[i].endCamera = ReelCamera(view)
            steps[i].endAngle = nil
        } else {
            steps[i].camera = ReelCamera(view)
            steps[i].startAngle = nil
            steps[i].follows = false
        }
    }

    /// Step `i` given a start (and an end, where it moves) of its own: a `move` made before becomes them.
    mutating func ownCamera(_ i: Int) {
        guard steps.indices.contains(i) else { return }
        if steps[i].endCamera == nil, steps[i].move != .none, let end = endCamera(of: i) {
            steps[i].endCamera = ReelCamera(end)
            steps[i].moveOver = .whole
            steps[i].move = .none
        }
        if steps[i].camera == nil { steps[i].camera = ReelCamera(startCamera(of: i)) }
    }

    /// Step `i`'s camera (where it starts and ends, and when it moves) copied onto `targets`.
    mutating func copyCamera(_ i: Int, to targets: [Int]) {
        guard steps.indices.contains(i) else { return }
        let from = steps[i]
        let start = ReelCamera(startCamera(of: i)), end = endCamera(of: i).map(ReelCamera.init)
        for t in targets where steps.indices.contains(t) && t != i {
            steps[t].camera = start
            steps[t].endCamera = end
            steps[t].moveOver = from.endCamera == nil && from.move != .none ? .whole : from.moveOver
            steps[t].moveLength = from.moveLength
            steps[t].moveFrom = from.moveFrom
            steps[t].moveTo = from.moveTo
            steps[t].way = from.way
            steps[t].follows = false
            steps[t].startAngle = saved(from.startAngle) == nil ? nil : from.startAngle
            steps[t].endAngle = end == nil || saved(from.endAngle) == nil ? nil : from.endAngle
            steps[t].move = .none
        }
    }

    /// A step's title as shown: the ending's, empty, is the opening's again (when there is one).
    func title(of index: Int) -> ReelText {
        guard steps.indices.contains(index) else { return "" }
        var title = steps[index].title
        if steps[index].kind == .ending, let opening = steps.first(where: { $0.kind == .opening }) {
            for language in ReelLanguage.allCases where title[language].isEmpty { title[language] = opening.title[language] }
        }
        return title
    }

    /// The key steps (not the opening or the ending).
    var keyCount: Int { steps.filter { $0.kind == .key }.count }

    /// A key step's number (1 on), counting only key steps; nil for the opening and the ending.
    func number(of index: Int) -> Int? {
        guard steps.indices.contains(index), steps[index].kind == .key else { return nil }
        return steps[..<index].filter { $0.kind == .key }.count + 1
    }

    /// What a step's called in the app ("Step 3", "Opening", "Ending").
    func name(of index: Int) -> String {
        guard steps.indices.contains(index) else { return "" }
        switch steps[index].kind {
        case .opening: return String(localized: "Opening")
        case .ending: return String(localized: "Ending")
        case .key: return String(localized: "Step \(number(of: index) ?? index + 1)")
        }
    }

    /// Where the closing line comes: on the ending, or on the last step when there's none.
    func closes(_ index: Int) -> Bool {
        guard steps.indices.contains(index) else { return false }
        return steps.contains { $0.kind == .ending } ? steps[index].kind == .ending : index == steps.count - 1
    }

    /// The opening's or the ending's place, if it's there.
    func index(of kind: ReelStep.Kind) -> Int? { steps.firstIndex { $0.kind == kind } }

    /// The opening and the ending put over the whole of the clip's stretch, where they reach past it
    /// (made before the clip was known), and every step kept inside it.
    mutating func fit(to range: ClosedRange<Double>) {
        for i in steps.indices {
            let whole = steps[i].kind != .key && steps[i].end >= ReelStep.toTheEnd / 2
            steps[i].start = min(range.upperBound - 0.05, max(range.lowerBound, steps[i].start))
            steps[i].end = whole ? range.upperBound : min(range.upperBound, max(steps[i].start + 0.05, steps[i].end))
            if let at = steps[i].pauseAt { steps[i].pauseAt = min(steps[i].end, max(steps[i].start, at)) }
        }
    }

    /// Every piece of words in the reel.
    var texts: [ReelText] {
        [header, ending] + steps.flatMap { [$0.title, $0.subtitle, $0.tip] + $0.marks.map(\.label) }
    }

    /// The plan without where its views look from: turning a view isn't an edit to undo.
    var withoutCameras: ReelPlan {
        var plan = self
        plan.camera = ReelPlan().camera
        plan.second = ReelPlan().second
        plan.more = ReelPlan().more
        return plan
    }

    /// The plan with its views looking where another's do.
    func looking(as other: ReelPlan) -> ReelPlan {
        var plan = self
        plan.camera = other.camera
        plan.second = other.second
        plan.more = other.more
        return plan
    }

    /// Where a view looks from as set (1 to 3: the other views'; 0: the main one's, before its step moves it).
    func camera(_ view: Int) -> ReelCamera {
        switch view {
        case 0: camera
        case 1: second
        default: more.indices.contains(view - 2) ? more[view - 2] : second
        }
    }

    mutating func setCamera(_ view: Int, _ value: ReelCamera) {
        switch view {
        case 0: camera = value
        case 1: second = value
        default:
            while more.count < view - 1 { more.append(ReelCamera(.front)) }
            more[view - 2] = value
        }
    }

    /// Steps in the order they come: the opening first, the ending last, the key steps by where they start.
    mutating func sort() {
        func place(_ step: ReelStep) -> Int { step.kind == .opening ? 0 : step.kind == .key ? 1 : 2 }
        steps.sort { (place($0), $0.start) < (place($1), $1.start) }
    }

    /// Five steps spread over a stretch of the clip (Unit turn, Load, Drop & lag, Contact, Finish), each
    /// with marks to start from, on the side of the hand that holds the racket.
    mutating func startFiveKeys(over range: ClosedRange<Double>, hand: BodySide) {
        let s = hand == .left ? "Left" : "Right", o = hand == .left ? "Right" : "Left"
        let length = (range.upperBound - range.lowerBound) / 5
        func mark(_ kind: ReelMark.Kind, _ joint: String, to: String? = nil, label: ReelText? = nil, delay: Double = 0.15,
                  motion: ReelMark.Motion? = nil) -> ReelMark {
            var m = ReelMark(kind: kind, joint: joint)
            m.to = to
            if let label { m.label = label }
            if let motion { m.motion = motion }
            m.delay = delay
            return m
        }
        let racket = StageEditing.racket
        let keys: [(ReelText, ReelText, ReelText, [ReelMark])] = [
            (ReelText("UNIT TURN", "转体引拍"), ReelText("Free hand stays on the throat", "非持拍手扶住拍喉"), "",
             [mark(.halo, racket), mark(.ring, o + "Hand", delay: 0.4)]),
            (ReelText("LOAD", "蓄力"), ReelText("Free arm points at the ball", "非持拍手指向来球"), "",
             [mark(.arrow, o + "Arm", to: o + "Hand"), mark(.trail, racket, delay: 0)]),
            (ReelText("DROP & LAG", "落拍与滞后"), ReelText("Racket drops below the ball", "拍头沉到球的下方"), "",
             [mark(.guide, s + "Hand", label: ReelText("BALL HEIGHT", "球的高度")), mark(.halo, racket, delay: 0.35), mark(.trail, racket, delay: 0)]),
            (ReelText("CONTACT", "击球"), ReelText("In line with your front foot", "击球点与前脚对齐"), ReelText("OUT IN FRONT", "在身前击球"),
             [mark(.burst, racket, motion: .pop), mark(.plumb, racket, delay: 0.3)]),
            (ReelText("FINISH", "随挥"), ReelText("Wrap it over your shoulder", "收拍绕过肩膀"), "",
             [mark(.swing, "Spine2"), mark(.tag, s + "Hand", label: ReelText("OVER THE SHOULDER", "绕过肩膀"), delay: 0.4)]),
        ]
        let bookends = steps.filter { $0.kind != .key }
        steps = keys.enumerated().map { i, key in
            var step = ReelStep(start: range.lowerBound + Double(i) * length, end: range.lowerBound + Double(i + 1) * length - 0.001)
            step.title = key.0
            step.subtitle = key.1
            step.tip = key.2
            step.marks = key.3
            return step
        }
        // While stopped, the camera goes to look from where each key shows best (round towards the racket's
        // side first: a left-hander's the other way), with what to see there.
        func toward(_ shots: [ReelShot]) -> [ReelShot] {
            shots.map { var shot = $0; if hand == .left { shot.turn = -shot.turn }; return shot }
        }
        steps[0].tour = toward([ReelShot(turn: 180, tilt: 10, zoom: 1.1, note: ReelText("BACK TO THE NET", "背对球网"))])
        steps[2].tour = toward([ReelShot(turn: 90, zoom: 1.4, note: ReelText("RACKET TIP DOWN", "拍头朝下"))])
        steps[3].tour = toward(ReelShot.round)
        steps += bookends
        sort()
        if header == ReelPlan().header { header = ReelText("MY FOREHAND · 5 KEYS", "我的正手 · 5个要点") }
    }
}

enum ReelAngles: String, Codable, CaseIterable, Identifiable {
    case one, sideBySide, stacked, inset, three, four
    var id: String { rawValue }
    var title: String {
        switch self {
        case .one: "One"
        case .sideBySide: "Side by side"
        case .stacked: "Stacked"
        case .inset: "Inset"
        case .three: "Three"
        case .four: "Four"
        }
    }
    var symbol: String {
        switch self {
        case .one: "rectangle.portrait"
        case .sideBySide: "rectangle.split.2x1"
        case .stacked: "rectangle.split.1x2"
        case .inset: "pip"
        case .three: "rectangle.3.group"
        case .four: "rectangle.split.2x2"
        }
    }
}

/// A camera angle kept with the reel, by name.
struct ReelAngle: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var camera: ReelCamera

    /// Whether `view` looks from here (to the nearest degree, and 5 cm).
    func matches(_ view: StageCamera) -> Bool {
        ReelCamera.same(camera.camera, view, distance: true)
    }
}

/// A stage camera, kept in a file.
struct ReelCamera: Codable, Hashable {
    var yaw: Double, pitch: Double, distance: Double, panX: Double, panY: Double

    init(_ camera: StageCamera) {
        yaw = camera.yaw
        pitch = camera.pitch
        distance = camera.distance
        panX = camera.panX
        panY = camera.panY
    }

    var camera: StageCamera {
        var c = StageCamera(yaw: yaw, pitch: pitch, distance: distance)
        c.panX = panX
        c.panY = panY
        return c
    }

    /// A view as said: how far round, how high, how far away ("35° · up 12° · 4.6 m").
    /// Whether two views look from the same way round and as high (to the nearest degree), and as far if asked.
    static func same(_ a: StageCamera, _ b: StageCamera, distance: Bool) -> Bool {
        var round = (a.yaw - b.yaw).truncatingRemainder(dividingBy: 2 * .pi)
        if round > .pi { round -= 2 * .pi } else if round < -.pi { round += 2 * .pi }
        let degree = Double.pi / 180
        return abs(round) < degree && abs(a.pitch - b.pitch) < degree && (!distance || abs(a.distance - b.distance) < 0.05)
    }

    static func said(_ c: StageCamera) -> String {
        var round = (c.yaw * 180 / .pi).truncatingRemainder(dividingBy: 360)
        if round > 180 { round -= 360 } else if round <= -180 { round += 360 }
        return String(format: "%.0f° · up %.0f° · %.1f m", round, c.pitch * 180 / .pi, c.distance)
    }

    /// `t` of the way from `a` to `b` (0 to 1): round the way asked (the shorter way, or round to the left
    /// or the right, all the way round if they're the same), nearer by the same share each moment.
    static func blend(_ a: StageCamera, _ b: StageCamera, _ t: Double, way: ReelStep.Way = .shorter) -> StageCamera {
        var turn = (b.yaw - a.yaw).truncatingRemainder(dividingBy: 2 * .pi)
        switch way {
        case .shorter: if turn > .pi { turn -= 2 * .pi } else if turn < -.pi { turn += 2 * .pi }
        // (Round to the left: the yaw going down, as `ReelMove.orbitLeft`; the same angle, a whole turn.)
        case .left: if turn > -0.001 { turn -= 2 * .pi }
        case .right: if turn < 0.001 { turn += 2 * .pi }
        }
        var c = a
        c.yaw = a.yaw + turn * t
        c.pitch = a.pitch + (b.pitch - a.pitch) * t
        c.distance = a.distance * pow(b.distance / max(0.01, a.distance), t)
        c.panX = a.panX + (b.panX - a.panX) * t
        c.panY = a.panY + (b.panY - a.panY) * t
        return c
    }
}

struct ReelStep: Codable, Hashable, Identifiable {
    var id = UUID()
    /// The stretch of the clip it shows (the clip's own seconds).
    var start: Double
    var end: Double
    var title = ReelText("STEP", "要点")
    var subtitle: ReelText = ""
    /// A short tip in a pill, with a tick ("HAND UP"); empty: none.
    var tip: ReelText = ""
    var marks: [ReelMark] = []
    /// The movement stops for this long (seconds) at its key moment, so the marks and the tip can be read.
    var pause = 1.0
    /// The key moment it stops at (the clip's seconds); nil, the step's end.
    var pauseAt: Double?
    /// How fast it plays: 1, as filmed; 0.5, half as fast.
    var speed = 1.0
    /// How the view moves through it: still, round the body, in, out, up.
    var move = ReelMove.none
    /// Comes in from dark (off: straight on from what was before, as one video).
    var fade = false
    /// Where the camera goes while it's stopped: to each in turn (gliding round, nearer or further), held
    /// there with its words, then back to the step's view and on.
    var tour: [ReelShot] = []
    /// A key step, or the whole movement played first (the opening) or again at the end (the ending).
    var kind = Kind.key
    /// Where its view looks from as it starts (nil: the reel's own view, `ReelPlan.camera`).
    var camera: ReelCamera?
    /// Where its view ends up (nil: it stays where it started; or, made before, moves as `move` says).
    var endCamera: ReelCamera?
    /// When the view goes from one to the other: over its last seconds (`moveLength`), or all of it.
    var moveOver = MoveSpan.end
    var moveLength = 1.2
    /// The reel's camera angles its start and end are (`ReelPlan.savedAngles`): they follow them, changed;
    /// nil, an angle of its own. (`camera` and `endCamera` keep a copy, should the angle be forgotten.)
    var startAngle: UUID?
    var endAngle: UUID?
    /// Which way round the camera goes from its start to its end.
    var way = Way.shorter
    /// When it moves, set by hand (`MoveSpan.between`): seconds into the step, in the reel.
    var moveFrom = 0.0
    var moveTo = 1.0
    /// Starts where the step before ends (its camera then too): the two run on as one.
    var follows = false

    enum MoveSpan: String, Codable, CaseIterable { case end, whole, between }

    enum Way: String, Codable, CaseIterable, Identifiable {
        case shorter, left, right
        var id: String { rawValue }
        var title: String {
            switch self {
            case .shorter: "Shorter way"
            case .left: "Round left"
            case .right: "Round right"
            }
        }
    }

    enum Kind: String, Codable { case key, opening, ending }

    init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }

    /// A speed as said: ¼×, ½×, 1×, 2×, 1.5×.
    static func said(speed: Double) -> String {
        switch speed {
        case 0.25: "¼×"
        case 0.5: "½×"
        default: speed == speed.rounded() ? "\(Int(speed))×" : String(format: "%.2g×", speed)
        }
    }

    /// An end past any clip's: the opening and the ending made before the clip's known reach to its end
    /// (`ReelPlan.fit(to:)`).
    static let toTheEnd = 1_000_000.0

    /// The whole movement first, clean, with a big title.
    static func opening(title: ReelText = ReelText("MY FOREHAND SECRET", "我的正手秘诀"), over range: ClosedRange<Double>? = nil) -> ReelStep {
        var step = ReelStep(start: range?.lowerBound ?? 0, end: range?.upperBound ?? toTheEnd)
        step.kind = .opening
        step.title = title
        step.subtitle = ReelText("Watch it first", "先看完整动作")
        step.pause = 0
        return step
    }

    /// The whole movement again after the steps; with no title of its own, the opening's.
    static func ending(over range: ClosedRange<Double>? = nil) -> ReelStep {
        var step = ReelStep(start: range?.lowerBound ?? 0, end: range?.upperBound ?? toTheEnd)
        step.kind = .ending
        step.title = ""
        step.subtitle = ReelText("All together", "连起来看")
        step.pause = 0
        step.fade = true
        return step
    }

    private enum Keys: String, CodingKey { case id, start, end, title, subtitle, tip, marks, pause, pauseAt, speed, move, fade, tour, kind, camera, endCamera, moveOver, moveLength, startAngle, endAngle, way, moveFrom, moveTo, follows }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        start = try c.decode(Double.self, forKey: .start)
        end = try c.decode(Double.self, forKey: .end)
        title = try c.decodeIfPresent(ReelText.self, forKey: .title) ?? ""
        subtitle = try c.decodeIfPresent(ReelText.self, forKey: .subtitle) ?? ""
        tip = try c.decodeIfPresent(ReelText.self, forKey: .tip) ?? ""
        marks = try c.decodeIfPresent([ReelMark].self, forKey: .marks) ?? []
        pause = try c.decodeIfPresent(Double.self, forKey: .pause) ?? 1
        pauseAt = try c.decodeIfPresent(Double.self, forKey: .pauseAt)
        speed = try c.decodeIfPresent(Double.self, forKey: .speed) ?? 1
        move = try c.decodeIfPresent(ReelMove.self, forKey: .move) ?? .none
        fade = try c.decodeIfPresent(Bool.self, forKey: .fade) ?? false
        tour = try c.decodeIfPresent([ReelShot].self, forKey: .tour) ?? []
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .key
        camera = try c.decodeIfPresent(ReelCamera.self, forKey: .camera)
        endCamera = try c.decodeIfPresent(ReelCamera.self, forKey: .endCamera)
        moveOver = try c.decodeIfPresent(MoveSpan.self, forKey: .moveOver) ?? .end
        moveLength = try c.decodeIfPresent(Double.self, forKey: .moveLength) ?? 1.2
        startAngle = try c.decodeIfPresent(UUID.self, forKey: .startAngle)
        endAngle = try c.decodeIfPresent(UUID.self, forKey: .endAngle)
        way = try c.decodeIfPresent(Way.self, forKey: .way) ?? .shorter
        moveFrom = try c.decodeIfPresent(Double.self, forKey: .moveFrom) ?? 0
        moveTo = try c.decodeIfPresent(Double.self, forKey: .moveTo) ?? 1
        follows = try c.decodeIfPresent(Bool.self, forKey: .follows) ?? false
    }

    /// Where it stops, kept inside it.
    var stop: Double { min(end, max(start, pauseAt ?? end)) }

    /// How long it stays stopped, in the reel: its pause, then its camera's stops and the way back.
    var stopLength: Double {
        pause + (tour.isEmpty ? 0 : tour.reduce(0) { $0 + $1.travel + $1.hold } + ReelShot.back)
    }

    /// Seconds into the step (in the reel) when it stops.
    var reachesStop: Double {
        let length = (stop - start) / max(0.05, speed)
        return length > 0.001 ? length : 0
    }

    /// Seconds into the step (in the reel) when the camera has come to stop `index` of its tour.
    func arrives(at index: Int) -> Double {
        var t = reachesStop + pause
        for (i, shot) in tour.enumerated() {
            t += shot.travel
            if i == index { return t }
            t += shot.hold
        }
        return t
    }

    /// Where its camera is on its tour `local` seconds into the step (in the reel): turned, tilted and
    /// zoomed from the step's view; which stop it's held at, and for how long so far.
    func tourLook(at local: Double) -> ReelShot.Look {
        guard !tour.isEmpty else { return ReelShot.Look() }
        var u = local - reachesStop - pause
        guard u > 0 else { return ReelShot.Look() }
        var from = ReelShot.Look()
        for (i, shot) in tour.enumerated() {
            let to = ReelShot.Look(turn: shot.turn, tilt: shot.tilt, zoom: shot.zoom)
            if u < shot.travel { return from.blend(to, Ease.inOut(u / max(0.01, shot.travel))) }
            u -= shot.travel
            if u < shot.hold {
                var held = to
                held.stop = i
                held.held = u
                held.left = shot.hold - u
                return held
            }
            u -= shot.hold
            from = to
        }
        // Back to the step's view; gone round, on round to it (a whole turn) rather than back the way it came.
        let home = ReelShot.Look(turn: (from.turn / 360).rounded() * 360)
        if u < ReelShot.back { return from.blend(home, Ease.inOut(u / ReelShot.back)) }
        return ReelShot.Look()
    }
}

/// A place the camera goes while a step is stopped, from the step's own view: round the body, up or down,
/// nearer or further; how long it takes to get there and stays; the words shown while it's there.
struct ReelShot: Codable, Hashable, Identifiable {
    var id = UUID()
    /// Round the body, in degrees (more: round to the right; 360, all the way round).
    var turn: Double
    /// Up (more) or down, in degrees.
    var tilt = 0.0
    /// How near: 1, as the step's view; 1.5, half as near again (closer); 0.7, further.
    var zoom = 1.0
    /// Seconds to get there.
    var travel = 1.0
    /// Seconds there.
    var hold = 1.6
    /// What it says while it's there (empty: nothing).
    var note: ReelText = ""

    init(turn: Double, tilt: Double = 0, zoom: Double = 1, note: ReelText = "") {
        self.turn = turn
        self.tilt = tilt
        self.zoom = zoom
        self.note = note
    }

    /// Seconds to get back to the step's view after the last.
    static let back = 0.9

    /// Round the body in four: the side, from behind, the other side, from above, then on round to the start.
    static let round: [ReelShot] = [
        ReelShot(turn: 90, tilt: 5, zoom: 1.25, note: ReelText("SIDE ON", "侧面")),
        ReelShot(turn: 180, tilt: 0, zoom: 1, note: ReelText("FROM BEHIND", "背面")),
        ReelShot(turn: 270, tilt: 5, zoom: 1.25, note: ReelText("THE OTHER SIDE", "另一侧")),
        ReelShot(turn: 330, tilt: 35, zoom: 0.85, note: ReelText("FROM ABOVE", "俯视")),
    ]

    /// The camera somewhere on a tour, from the step's view.
    struct Look: Equatable {
        var turn = 0.0
        var tilt = 0.0
        var zoom = 1.0
        /// The stop it's held at, if it is, how long it's been there and how long is left.
        var stop: Int?
        var held = 0.0
        var left = 0.0

        func blend(_ other: Look, _ t: Double) -> Look {
            Look(turn: turn + (other.turn - turn) * t, tilt: tilt + (other.tilt - tilt) * t,
                 zoom: zoom * pow(other.zoom / zoom, t))
        }

        /// A view taken on the tour.
        func apply(to camera: StageCamera) -> StageCamera {
            var c = camera
            c.yaw += turn * .pi / 180
            c.pitch = min(1.45, max(-0.3, c.pitch + tilt * .pi / 180))
            c.distance /= max(0.2, zoom)
            return c
        }

        /// The step's view, given this one taken from it.
        func undo(_ camera: StageCamera) -> StageCamera {
            var c = camera
            c.yaw -= turn * .pi / 180
            c.pitch -= tilt * .pi / 180
            c.distance *= max(0.2, zoom)
            return c
        }

        /// This stop as a view turned by hand (`turned`) from the step's view (`base`).
        static func between(_ base: StageCamera, _ turned: StageCamera) -> (turn: Double, tilt: Double, zoom: Double) {
            var turn = (turned.yaw - base.yaw) * 180 / .pi
            turn = turn.truncatingRemainder(dividingBy: 360)
            if turn < 0 { turn += 360 }
            return (turn, (turned.pitch - base.pitch) * 180 / .pi, base.distance / max(0.05, turned.distance))
        }
    }
}

/// How the reel's view moves through a step, slowly, from where it was set to look from.
enum ReelMove: String, Codable, CaseIterable, Identifiable {
    case none, orbitLeft, orbitRight, pushIn, pullOut, rise
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "Still"
        case .orbitLeft: "Round to the left"
        case .orbitRight: "Round to the right"
        case .pushIn: "Push in"
        case .pullOut: "Pull out"
        case .rise: "Rise"
        }
    }
    var symbol: String {
        switch self {
        case .none: "camera"
        case .orbitLeft: "arrow.counterclockwise"
        case .orbitRight: "arrow.clockwise"
        case .pushIn: "plus.magnifyingglass"
        case .pullOut: "minus.magnifyingglass"
        case .rise: "arrow.up.to.line"
        }
    }

    /// The view `share` of the way through the move (eased in and out), from `camera`.
    func apply(to camera: StageCamera, at share: Double) -> StageCamera {
        let t = Ease.inOut(share)
        var c = camera
        switch self {
        case .none: break
        case .orbitLeft: c.yaw -= 0.6 * t
        case .orbitRight: c.yaw += 0.6 * t
        case .pushIn: c.distance *= 1 - 0.32 * t
        case .pullOut: c.distance *= 1 + 0.35 * t
        case .rise: c.pitch = min(1.4, c.pitch + 0.45 * t)
        }
        return c
    }

    /// Where the view was set to look from, given where it looks `share` of the way through.
    func undo(_ camera: StageCamera, at share: Double) -> StageCamera {
        let t = Ease.inOut(share)
        var c = camera
        switch self {
        case .none: break
        case .orbitLeft: c.yaw += 0.6 * t
        case .orbitRight: c.yaw -= 0.6 * t
        case .pushIn: c.distance /= 1 - 0.32 * t
        case .pullOut: c.distance /= 1 + 0.35 * t
        case .rise: c.pitch -= 0.45 * t
        }
        return c
    }
}

/// The whole movement, played before the steps or after them.
struct ReelBookend: Codable, Hashable {
    var on = true
    /// Its title, at the top as a step's is ("ALCARAZ'S FOREHAND SECRET"); at the end, empty says the
    /// opening's title again.
    var title: ReelText = ""
    /// The line under the title ("Watch it first").
    var subtitle: ReelText = ""
    var speed = 1.0
    /// A moment of dark between it and the steps: the opening's at its end, the ending's at its start
    /// (off: straight on, as one video).
    var fade = true

    init(title: ReelText, subtitle: ReelText = "", on: Bool = true) {
        self.title = title
        self.subtitle = subtitle
        self.on = on
    }

    private enum Keys: String, CodingKey { case on, title, subtitle, speed, fade }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        on = try c.decodeIfPresent(Bool.self, forKey: .on) ?? true
        title = try c.decodeIfPresent(ReelText.self, forKey: .title) ?? ""
        subtitle = try c.decodeIfPresent(ReelText.self, forKey: .subtitle) ?? ""
        speed = try c.decodeIfPresent(Double.self, forKey: .speed) ?? 1
        fade = try c.decodeIfPresent(Bool.self, forKey: .fade) ?? true
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(on, forKey: .on)
        try c.encode(title, forKey: .title)
        try c.encode(subtitle, forKey: .subtitle)
        try c.encode(speed, forKey: .speed)
        try c.encode(fade, forKey: .fade)
    }
}

// MARK: The reel's own time

/// The reel laid out in time: the opening, each step (playing up to its key moment, stopping there,
/// playing on), and the ending. Says, for any moment of the reel, which part it's in and which moment
/// of the clip shows.
struct ReelTimeline {
    enum Part: Hashable {
        case step(Int)
    }

    struct Piece {
        var part: Part
        var start: Double
        var length: Double
        var from: Double
        var to: Double
    }

    struct Moment {
        var part: Part
        /// The clip's seconds shown.
        var clip: Double
        /// Seconds since the part began, in the reel.
        var local: Double
        /// How far into the dip between parts (0: none, 1: dark).
        var dip: Double
        /// How long the part is, in the reel.
        var length: Double = 0
        /// How far through the part (0 to 1).
        var share: Double { length > 0 ? min(1, max(0, local / length)) : 0 }
    }

    private(set) var pieces: [Piece] = []
    private(set) var parts: [(part: Part, start: Double, length: Double)] = []
    /// The parts that come in from dark (the rest follow straight on, as one video).
    private(set) var fadesIn: Set<Part> = []
    var duration: Double { parts.last.map { $0.start + $0.length } ?? 0 }

    /// The seconds the dark dip between parts takes each side.
    static let dip = 0.14

    init(_ plan: ReelPlan, range: ClosedRange<Double>) {
        var t = 0.0
        func add(_ part: Part, _ from: Double, _ to: Double, speed: Double) {
            let length = to == from ? 0 : (to - from) / max(0.05, speed)
            guard length > 0.001 else { return }
            pieces.append(Piece(part: part, start: t, length: length, from: from, to: to))
            t += length
        }
        func hold(_ part: Part, at: Double, for seconds: Double) {
            guard seconds > 0.001 else { return }
            pieces.append(Piece(part: part, start: t, length: seconds, from: at, to: at))
            t += seconds
        }
        func open(_ part: Part, _ body: () -> Void) {
            let start = t
            body()
            if t > start { parts.append((part, start, t - start)) }
        }
        // (Kept inside the clip's stretch: an opening made before the clip was known reaches past it.)
        var plan = plan
        plan.fit(to: range)
        for (i, step) in plan.steps.enumerated() {
            open(.step(i)) {
                add(.step(i), step.start, step.stop, speed: step.speed)
                hold(.step(i), at: step.stop, for: step.stopLength)
                add(.step(i), step.stop, step.end, speed: step.speed)
            }
        }
        for (i, step) in plan.steps.enumerated() where step.fade { fadesIn.insert(.step(i)) }
    }

    func start(of part: Part) -> Double? { parts.first { $0.part == part }?.start }

    /// Every moment of the reel that shows the clip's `clip` seconds as it plays through it (in the opening,
    /// each step that takes it in, the ending): a sync point's places along the reel.
    func times(ofClip clip: Double) -> [Double] {
        pieces.compactMap { piece in
            guard piece.to > piece.from, clip >= piece.from, clip <= piece.to else { return nil }
            return piece.start + piece.length * (clip - piece.from) / (piece.to - piece.from)
        }
    }

    func at(_ time: Double) -> Moment? {
        guard let last = pieces.last else { return nil }
        let t = min(max(0, time), duration)
        let piece = pieces.last { $0.start <= t } ?? last
        let share = piece.length > 0 ? min(1, (t - piece.start) / piece.length) : 0
        let clip = piece.from + (piece.to - piece.from) * share
        let part = parts.first { $0.part == piece.part } ?? (piece.part, piece.start, piece.length)
        let local = t - part.start
        // Dark for a moment before a part that comes in from dark (not before the first).
        var dip = 0.0
        if part.start > 0.001, fadesIn.contains(part.part) { dip = max(dip, 1 - local / Self.dip) }
        if let at = parts.firstIndex(where: { $0.part == part.part }), at + 1 < parts.count, fadesIn.contains(parts[at + 1].part) {
            dip = max(dip, 1 - (part.start + part.length - t) / Self.dip)
        }
        return Moment(part: piece.part, clip: clip, local: local, dip: max(0, dip), length: part.length)
    }
}

/// Plays a reel in its own time, frame by frame, round and round.
@MainActor @Observable
final class ReelPlayer {
    var time = 0.0
    /// The moment being made into a video, when one is: the figures are posed for it without the
    /// screen redrawing for every frame (it's not watched).
    @ObservationIgnored var exporting: Double?
    private(set) var playing = false
    private var task: Task<Void, Never>?
    /// The reel's song, heard while it plays.
    var music: ReelMusic? {
        didSet { if music != oldValue { hear(total: lastTotal) } }
    }
    /// The reel's sound effects, heard as the time passes them.
    var effects: [ReelEffect] = []
    private let sound = ReelSound()
    private let effectSound = ReelEffectPlayer()
    private var lastTotal = 0.0

    private func hear(total: Double) {
        lastTotal = total
        sound.follow(music, time: time, total: total, playing: playing)
    }

    func play(length: @escaping @MainActor () -> Double) {
        guard !playing else { return }
        playing = true
        if time >= length() - 0.01 { time = 0 }
        hear(total: length())
        effectSound.passed(from: time - 0.001, to: time, effects: effects)
        task = Task { [weak self] in
            var last = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(15))
                guard let self, self.playing else { return }
                let now = ContinuousClock.now
                let step = now - last
                last = now
                let total = length()
                guard total > 0 else { continue }
                let before = self.time
                self.time += Double(step.components.seconds) + Double(step.components.attoseconds) / 1e18
                if self.time >= total { self.time = 0 }
                self.effectSound.passed(from: before, to: self.time, effects: self.effects)
                self.hear(total: total)
            }
        }
    }

    func pause() {
        playing = false
        task?.cancel()
        task = nil
        hear(total: lastTotal)
    }

    /// Quiet for good (the reel closed).
    func stop() {
        pause()
        sound.stop()
        effectSound.stop()
    }

    func toggle(length: @escaping @MainActor () -> Double) { playing ? pause() : play(length: length) }

    func seek(_ t: Double) { time = max(0, t) }

    /// One effect heard now (chosen or moved).
    func audition(_ effect: ReelEffect) { effectSound.sound(effect) }
}

/// A mark over the body, following a joint.
struct ReelMark: Codable, Hashable, Identifiable {
    var id = UUID()
    var kind: Kind
    /// The joint it's at (its whole name, `RightHand`, or `racket`).
    var joint: String
    /// A second joint: where an arrow or a line goes to, or which way a halo faces.
    var to: String?
    /// Words beside it (a guide line's "HEAD", a tag's).
    var label: ReelText = ""
    var motion = Motion.draw
    /// How big: a ring's or a halo's radius, a swing's reach (metres); a trail's length (seconds).
    var size = 0.14
    /// Seconds after its step starts that it comes in.
    var delay = 0.15
    var dashed = false

    enum Kind: String, Codable, CaseIterable, Identifiable {
        case ring, halo, burst, arrow, swing, guide, plumb, trail, angle, tag
        var id: String { rawValue }
        var title: String {
            switch self {
            case .ring: "Ring"
            case .halo: "Halo (3D)"
            case .burst: "Impact"
            case .arrow: "Arrow"
            case .swing: "Swing arrow (3D)"
            case .guide: "Guide line"
            case .plumb: "Line to the floor"
            case .trail: "Trail"
            case .angle: "Angle"
            case .tag: "Tag"
            }
        }
        var symbol: String {
            switch self {
            case .ring: "circle"
            case .halo: "circle.dashed"
            case .burst: "sun.max"
            case .arrow: "arrow.up.right"
            case .swing: "arrow.trianglehead.counterclockwise"
            case .guide: "minus"
            case .plumb: "arrow.down.to.line"
            case .trail: "scribble"
            case .angle: "angle"
            case .tag: "tag"
            }
        }
        var help: String {
            switch self {
            case .ring: "A ring round a joint that follows it, with a pulse going out."
            case .halo: "A ring in space round a joint, tilted as the view turns: round the racket or the hand, like an orbit."
            case .burst: "A burst of rays at a joint: for contact."
            case .arrow: "An arrow that curves from one joint to another (or out from one)."
            case .swing: "A curved arrow round a joint, in space: the way the arm or the body turns."
            case .guide: "A dashed line across the picture at a joint's height, with words: \"HEAD\", \"BALL HEIGHT\"."
            case .plumb: "A dashed line straight down from a joint to the floor: in line with the front foot."
            case .trail: "A glowing trail behind a joint: where it has just been."
            case .angle: "The joint's true angle in space, with an arc and its degrees."
            case .tag: "A pill with a tick and words, pointing at a joint."
            }
        }
        /// The joint a new mark of this kind starts at, for a right-hander.
        var startJoint: String {
            switch self {
            case .ring, .burst, .arrow, .trail, .tag: "RightHand"
            case .halo: StageEditing.racket
            case .swing: "Spine2"
            case .guide: "HeadTop_End"
            case .plumb: "RightHand"
            case .angle: "RightForeArm"
            }
        }
        var startSize: Double {
            switch self {
            case .ring: 0.12
            case .halo: 0.34
            case .burst: 0.12
            case .swing: 0.42
            case .trail: 0.45
            default: 0.14
            }
        }
    }

    enum Motion: String, Codable, CaseIterable, Identifiable {
        case draw, pop, pulse, fade
        var id: String { rawValue }
        var title: String {
            switch self {
            case .draw: "Draws on"
            case .pop: "Pops in"
            case .pulse: "Pulses"
            case .fade: "Fades in"
            }
        }
    }

    init(kind: Kind, joint: String? = nil) {
        self.kind = kind
        self.joint = joint ?? kind.startJoint
        size = kind.startSize
        switch kind {
        case .guide: label = ReelText("HEAD", "头部")
        case .tag: label = ReelText("HAND UP", "手抬起")
        case .burst: motion = .pop
        default: break
        }
        dashed = kind == .plumb || kind == .guide
    }
}

/// The joints a mark can be put at, by name.
enum ReelJoints {
    static let all: [(joint: String, name: String)] = [
        ("HeadTop_End", "Top of the head"), ("Head", "Head"), ("Neck", "Neck"), ("Spine2", "Chest"), ("Hips", "Hips"),
        ("RightArm", "Right shoulder"), ("RightForeArm", "Right elbow"), ("RightHand", "Right hand"),
        ("LeftArm", "Left shoulder"), ("LeftForeArm", "Left elbow"), ("LeftHand", "Left hand"),
        ("RightUpLeg", "Right hip"), ("RightLeg", "Right knee"), ("RightFoot", "Right ankle"), ("RightToe_End", "Right toes"),
        ("LeftUpLeg", "Left hip"), ("LeftLeg", "Left knee"), ("LeftFoot", "Left ankle"), ("LeftToe_End", "Left toes"),
        (StageEditing.racket, "Racket head"),
    ]

    static func name(_ joint: String) -> String { all.first { $0.joint == joint }?.name ?? joint }

    /// The joints either side of one, for its angle (the elbow: the shoulder and the hand).
    static func neighbours(_ joint: String) -> (String, String)? {
        let side = joint.hasPrefix("Left") ? "Left" : "Right"
        switch joint.replacingOccurrences(of: side, with: "") {
        case "ForeArm": return (side + "Arm", side + "Hand")
        case "Arm": return ("Spine2", side + "ForeArm")
        case "Leg": return (side + "UpLeg", side + "Foot")
        case "UpLeg": return ("Spine", side + "Leg")
        case "Foot": return (side + "Leg", side + "Toe_End")
        case "Hand": return (side + "ForeArm", StageEditing.racket)
        default: return nil
        }
    }
}

// MARK: Easing

enum Ease {
    static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    static func out(_ x: Double) -> Double { let p = 1 - clamp(x); return 1 - p * p * p }
    static func inOut(_ x: Double) -> Double { let p = clamp(x); return p * p * (3 - 2 * p) }
    /// Over and back, as a spring settles.
    static func back(_ x: Double) -> Double {
        let p = clamp(x) - 1, s = 1.9
        return 1 + p * p * ((s + 1) * p + s)
    }
}

// MARK: The marks over the stage

/// The marks of the step shown, drawn over one view of the stage.
struct ReelMarks: View {
    let projection: StageProjection
    let step: ReelStep?
    /// Seconds into the step.
    let time: Double
    let figure: String
    /// Where a joint was over the moments before: for trails (its poses, with how far it had travelled).
    let history: (Double) -> [(pose: Pose3D, shift: Vec3)]
    /// How big things are drawn: the canvas's width over 360.
    let scale: CGFloat
    /// The hand that holds the racket (`RightHand`): racket marks go to it where there's no racket.
    var hand = "RightHand"
    var language = ReelLanguage.en
    var color = Theme.accent
    /// Where words and tags may go (its own points): clear of the apps' buttons. Nil: anywhere in it.
    var safe: CGRect?

    private var room: CGRect { safe ?? CGRect(origin: .zero, size: projection.size).insetBy(dx: 6, dy: 6) }

    var body: some View {
        ZStack {
            if let step {
                ForEach(step.marks) { mark in
                    let p = (time - mark.delay) / 0.55
                    if p > 0 { draw(mark, progress: p) }
                }
            }
        }
    }

    /// A mark `progress` in (0 to 1 while it comes in; more after).
    @ViewBuilder private func draw(_ mark: ReelMark, progress p: Double) -> some View {
        let shown: Double = mark.motion == .draw ? Ease.out(p) : 1
        let fade: Double = mark.motion == .fade ? Ease.out(p) : (mark.motion == .draw ? min(1, p * 4) : min(1, p * 3))
        let grow: Double = mark.motion == .pop ? Ease.back(p) : 1
        let pulse: Double = mark.motion == .pulse ? 1 + 0.08 * sin((time - mark.delay) * 2 * .pi * 1.3) : 1
        let line = 1.9 * scale
        Group {
            switch mark.kind {
            case .ring: ring(mark, shown: shown, grow: grow * pulse, line: line)
            case .halo: halo(mark, shown: shown, line: line)
            case .burst: burst(mark, grow: grow * pulse, line: line)
            case .arrow: arrow(mark, shown: shown, line: line)
            case .swing: swing(mark, shown: shown, line: line)
            case .guide: guide(mark, shown: shown, line: line)
            case .plumb: plumb(mark, shown: shown, line: line)
            case .trail: trail(mark, line: line)
            case .angle: angle(mark, shown: shown, line: line)
            case .tag: tag(mark, grow: grow, line: line)
            }
        }
        .opacity(fade)
    }

    /// A joint's place; the racket's, where there's none, is the hand that holds it.
    private func world(_ joint: String) -> SIMD3<Float>? {
        projection.world(joint, of: figure) ?? (joint == StageEditing.racket ? projection.world(hand, of: figure) : nil)
    }
    private func point(_ joint: String) -> CGPoint? { world(joint).flatMap { projection.screen($0) } }

    private func stroke(_ dashed: Bool, _ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round,
                    dash: dashed ? [width * 2.6, width * 2.2] : [], dashPhase: dashed ? -CGFloat(time) * width * 9 : 0)
    }

    /// A glowing line: the colour, a bright core, and a soft light round it.
    private func glowing<S: Shape>(_ shape: S, style: StrokeStyle) -> some View {
        ZStack {
            shape.stroke(color, style: style)
                .shadow(color: color.opacity(0.9), radius: 2.5 * scale)
                .shadow(color: color.opacity(0.35), radius: 7 * scale)
            shape.stroke(Color.white.opacity(0.55), style: StrokeStyle(lineWidth: style.lineWidth * 0.32, lineCap: .round, lineJoin: .round,
                                                                       dash: style.dash, dashPhase: style.dashPhase))
        }
    }

    // A ring round the joint, sized in metres, with a pulse going out from it.
    @ViewBuilder private func ring(_ mark: ReelMark, shown: Double, grow: Double, line: CGFloat) -> some View {
        if let at = point(mark.joint), let w = world(mark.joint) {
            let r = CGFloat(mark.size) * projection.pointsPerMetre(at: w) * grow
            let wave = (time - mark.delay).truncatingRemainder(dividingBy: 1.4) / 1.4
            ZStack {
                glowing(Circle().trim(from: 0, to: shown).rotation(.degrees(-90)), style: stroke(mark.dashed, line))
                    .frame(width: 2 * r, height: 2 * r)
                Circle().stroke(color.opacity(0.7 * (1 - wave)), lineWidth: line * 0.6)
                    .frame(width: 2 * r * (1 + 0.6 * wave), height: 2 * r * (1 + 0.6 * wave))
                    .opacity(shown >= 1 ? 1 : 0)
            }
            .position(at)
        }
    }

    // A ring in space round the joint (or the racket's head), across the line to `to` (else lying flat).
    @ViewBuilder private func halo(_ mark: ReelMark, shown: Double, line: CGFloat) -> some View {
        if let centre = world(mark.joint) {
            let normal: SIMD3<Float> = {
                if let to = mark.to, let other = world(to), simd_length(other - centre) > 0.01 { return simd_normalize(other - centre) }
                if mark.joint == StageEditing.racket, projection.world(mark.joint, of: figure) != nil, let held = world(hand) { return simd_normalize(centre - held) }
                return [0.25, 1, 0.1]
            }()
            let points = projection.ring(at: centre, radius: Float(mark.size), normal: normal, points: 96)
            glowing(Polyline(points: points).trim(from: 0, to: shown), style: stroke(mark.dashed, line))
        }
    }

    // A burst of rays round a circle, turning slowly.
    @ViewBuilder private func burst(_ mark: ReelMark, grow: Double, line: CGFloat) -> some View {
        if let at = point(mark.joint), let w = world(mark.joint) {
            let r = CGFloat(mark.size) * projection.pointsPerMetre(at: w) * 0.6 * grow
            let turn = Angle.degrees((time - mark.delay) * 18)
            ZStack {
                glowing(Circle(), style: stroke(false, line)).frame(width: 2 * r, height: 2 * r)
                glowing(Rays(count: 10, inner: 1.35, outer: 2.0), style: stroke(false, line))
                    .frame(width: 2 * r, height: 2 * r)
                    .rotationEffect(turn)
                Circle().fill(Color.white.opacity(0.9)).frame(width: r * 0.45, height: r * 0.45)
                    .shadow(color: color, radius: 8 * scale)
            }
            .position(at)
        }
    }

    // An arrow curving from the joint to `to`, or out from the joint up and to the right.
    @ViewBuilder private func arrow(_ mark: ReelMark, shown: Double, line: CGFloat) -> some View {
        if let a = point(mark.joint) {
            let b = mark.to.flatMap(point) ?? CGPoint(x: a.x + 90 * scale, y: a.y - 60 * scale)
            let curve = Self.curve(from: a, to: b, bend: 0.28)
            // (Thinner where it starts, fuller towards its head: it seems to come out towards the view.)
            arrowed(Array(curve), shown: shown, dashed: mark.dashed, line: line, depth: curve.indices.map { 0.55 + 0.45 * CGFloat($0) / CGFloat(max(1, curve.count - 1)) })
        }
    }

    // A curved arrow round a joint, in space: most of a turn, lying flat round it.
    @ViewBuilder private func swing(_ mark: ReelMark, shown: Double, line: CGFloat) -> some View {
        if let centre = world(mark.joint) {
            // (Round the body, tipped towards the view so it reads as a curve, not a line seen edge-on.)
            let normal = simd_normalize(SIMD3<Float>(0, 1, 0) - projection.forward * 0.9)
            let ring = projection.ring(at: centre, radius: Float(mark.size), normal: normal, points: 72)
            let arc = Array(ring.prefix(Int(Double(ring.count) * 0.72)))
            // (Fuller on the near side of the turn, lower on the screen; thinner going round behind.)
            let ys = arc.map(\.y), low = ys.min() ?? 0, high = ys.max() ?? 1
            arrowed(arc, shown: shown, dashed: mark.dashed, line: line,
                    depth: arc.map { 0.55 + 0.6 * ($0.y - low) / max(1, high - low) })
        }
    }

    // A line across the picture at the joint's height, with its words at the right.
    @ViewBuilder private func guide(_ mark: ReelMark, shown: Double, line: CGFloat) -> some View {
        if let at = point(mark.joint) {
            let right = room.maxX
            let label = mark.label[language]
            let room = label.isEmpty ? 0 : label.reduce(CGFloat(14)) { $0 + ($1.unicodeScalars.first!.value > 0x2E80 ? 13 : 8.5) } * scale
            let from = CGPoint(x: projection.size.width * 0.06, y: at.y)
            let to = CGPoint(x: from.x + (right - room - 8 * scale - from.x) * shown, y: at.y)
            ZStack {
                glowing(Polyline(points: [from, to]), style: stroke(mark.dashed, line * 0.8))
                if !label.isEmpty {
                    Text(label.uppercased())
                        .font(.system(size: 11 * scale, weight: .heavy).width(.expanded))
                        .tracking(1.2 * scale)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.7), radius: 3)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(width: room, alignment: .leading)
                        .position(x: right - room / 2, y: at.y)
                        .opacity(Ease.out((shown - 0.8) / 0.2))
                }
            }
        }
    }

    // A line straight down from the joint to the floor, with a tick at each end.
    @ViewBuilder private func plumb(_ mark: ReelMark, shown: Double, line: CGFloat) -> some View {
        if let top = point(mark.joint), var under = world(mark.joint), let floor = { under.y = 0; return projection.screen(under) }() {
            let end = CGPoint(x: top.x + (floor.x - top.x) * shown, y: top.y + (floor.y - top.y) * shown)
            let tick = 9 * scale
            ZStack {
                glowing(Polyline(points: [top, end]), style: stroke(mark.dashed, line * 0.8))
                glowing(Polyline(points: [CGPoint(x: top.x - tick, y: top.y), CGPoint(x: top.x + tick, y: top.y)]), style: stroke(false, line * 0.8))
                if shown >= 1 {
                    glowing(Ellipse(), style: stroke(false, line * 0.7))
                        .frame(width: 34 * scale, height: 10 * scale)
                        .position(floor)
                }
            }
        }
    }

    // Where the joint has just been: a trail, thin and faint at its tail.
    @ViewBuilder private func trail(_ mark: ReelMark, line: CGFloat) -> some View {
        let joint = mark.joint == StageEditing.racket && projection.world(mark.joint, of: figure) == nil ? hand : mark.joint
        let points = projection.path(joint, of: figure, through: history(mark.size))
        if points.count > 2 {
            let n = points.count
            ZStack {
                ForEach(1..<n, id: \.self) { i in
                    let k = Double(i) / Double(n - 1)
                    Polyline(points: [points[i - 1], points[i]])
                        .stroke(color.opacity(0.1 + 0.8 * k), style: StrokeStyle(lineWidth: line * (0.3 + 1.0 * k), lineCap: .round))
                }
            }
            .shadow(color: color.opacity(0.8), radius: 3 * scale)
            .shadow(color: color.opacity(0.3), radius: 8 * scale)
        }
    }

    // The joint's angle in space: an arc between its two neighbours on the picture, and its degrees.
    @ViewBuilder private func angle(_ mark: ReelMark, shown: Double, line: CGFloat) -> some View {
        if let (n1, n2) = ReelJoints.neighbours(mark.joint), let v = world(mark.joint), let a = world(n1), let b = world(n2),
           let at = point(mark.joint), let pa = point(n1), let pb = point(n2) {
            let degrees = Double(acos(min(1, max(-1, simd_dot(simd_normalize(a - v), simd_normalize(b - v)))))) * 180 / .pi
            let r = 30 * scale
            let start = atan2(pa.y - at.y, pa.x - at.x), end = atan2(pb.y - at.y, pb.x - at.x)
            let sweep = Self.turn(end - start)
            let arc = (0...32).map { k -> CGPoint in
                let t = start + sweep * CGFloat(k) / 32 * CGFloat(shown)
                return CGPoint(x: at.x + cos(t) * r, y: at.y + sin(t) * r)
            }
            let middle = start + sweep / 2
            ZStack {
                glowing(Polyline(points: [pa, at, pb]), style: stroke(true, line * 0.6)).opacity(0.7)
                glowing(Polyline(points: arc), style: stroke(false, line))
                Text("\(Int((degrees * shown).rounded()))°")
                    .font(.system(size: 15 * scale, weight: .heavy).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7 * scale).padding(.vertical, 3 * scale)
                    .background(Color.black.opacity(0.55), in: Capsule())
                    .overlay(Capsule().stroke(color, lineWidth: 1.5 * scale))
                    .fixedSize()
                    .position(x: at.x + cos(middle) * r * 2.1, y: at.y + sin(middle) * r * 2.1)
            }
        }
    }

    // A pill with a tick and words, beside the joint, with a short line to it.
    @ViewBuilder private func tag(_ mark: ReelMark, grow: Double, line: CGFloat) -> some View {
        if let at = point(mark.joint) {
            let right = at.x < room.midX + room.width * 0.1
            // Kept inside the safe part of the view (made smaller where it's narrow).
            let wide = ReelPill.width(mark.label[language], scale: scale)
            let fits = min(1, room.width / max(1, wide))
            let half = wide * fits / 2
            let wanted = at.x + (right ? 1 : -1) * 104 * scale
            let pill = CGPoint(x: min(max(wanted, room.minX + half), room.maxX - half),
                               y: min(max(at.y - 38 * scale, room.minY + 14 * scale), room.maxY - 14 * scale))
            ZStack {
                glowing(Polyline(points: [at, CGPoint(x: pill.x + (right ? -1 : 1) * min(52 * scale, half), y: pill.y)]), style: stroke(false, line * 0.6))
                Circle().fill(color).frame(width: 9 * scale, height: 9 * scale).position(at)
                    .shadow(color: color, radius: 6 * scale)
                ReelPill(text: mark.label[language], scale: scale, color: color)
                    .scaleEffect(grow * fits)
                    .position(pill)
            }
        }
    }

    /// An arrow drawn on as far as `shown`: a solid ribbon, shaded as if round (lit from above, a dark
    /// edge under it, a shadow on what's behind), wider where it's nearer (`depth`, a width for each
    /// point), and a solid bevelled head. Dashed, a glowing line as before.
    @ViewBuilder private func arrowed(_ points: [CGPoint], shown: Double, dashed: Bool, line: CGFloat, depth: [CGFloat] = []) -> some View {
        let drawn = Polyline.prefix(points, Double(shown))
        if drawn.count > 1 {
            let tip = drawn[drawn.count - 1]
            let back = drawn[max(0, drawn.count - 4)]
            if dashed {
                ZStack {
                    glowing(Polyline(points: drawn), style: stroke(dashed, line))
                    glowing(ArrowHead(tip: tip, from: back, size: 13 * scale), style: stroke(false, line))
                }
            } else {
                // (The part drawn is the points' first ones: each keeps its own width.)
                let widths = drawn.indices.map { line * 2 * (depth.isEmpty ? 1 : depth[min(depth.count - 1, $0)]) }
                let end = widths.last ?? line * 2
                // (The ribbon stops where the head begins.)
                let headLength = end * 2.6
                let body = Self.trimmed(drawn, by: headLength * 0.7)
                let bodyWidths = Array(widths.prefix(body.count))
                let shape = ZStack {
                    Ribbon(points: body, widths: bodyWidths)
                        .fill(LinearGradient(colors: [color.mix(with: .white, by: 0.35), color, color.mix(with: .black, by: 0.45)],
                                             startPoint: .top, endPoint: .bottom))
                    Ribbon(points: body, widths: bodyWidths.map { $0 * 0.28 }, lift: bodyWidths.map { $0 * 0.2 })
                        .fill(Color.white.opacity(0.55))
                    SolidHead(tip: tip, from: back, width: end * 2.3, length: headLength)
                        .fill(LinearGradient(colors: [color.mix(with: .white, by: 0.3), color.mix(with: .black, by: 0.4)],
                                             startPoint: .top, endPoint: .bottom))
                    SolidHead(tip: tip, from: back, width: end * 2.3, length: headLength)
                        .stroke(Color.white.opacity(0.5), style: StrokeStyle(lineWidth: max(0.6, end * 0.12), lineJoin: .round))
                }
                shape
                    .shadow(color: .black.opacity(0.55), radius: 2 * scale, x: 0, y: 3 * scale)
                    .shadow(color: color.opacity(0.45), radius: 6 * scale)
            }
        }
    }

    /// The points with `length` taken off their end.
    static func trimmed(_ points: [CGPoint], by length: CGFloat) -> [CGPoint] {
        var left = length, out = points
        while out.count > 2, left > 0 {
            let a = out[out.count - 2], b = out[out.count - 1], d = hypot(b.x - a.x, b.y - a.y)
            if d <= left { out.removeLast(); left -= d } else {
                let t = (d - left) / d
                out[out.count - 1] = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                left = 0
            }
        }
        return out
    }

    /// An angle brought within half a turn either way.
    static func turn(_ a: CGFloat) -> CGFloat { a > .pi ? a - 2 * .pi : a < -.pi ? a + 2 * .pi : a }

    /// A curve from one point to another, bowed to one side by `bend` of the way between them.
    static func curve(from a: CGPoint, to b: CGPoint, bend: CGFloat) -> [CGPoint] {
        let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        let dx = b.x - a.x, dy = b.y - a.y
        let control = CGPoint(x: mid.x + dy * bend, y: mid.y - dx * bend)
        return (0...40).map { k in
            let t = CGFloat(k) / 40, u = 1 - t
            return CGPoint(x: u * u * a.x + 2 * u * t * control.x + t * t * b.x, y: u * u * a.y + 2 * u * t * control.y + t * t * b.y)
        }
    }
}

/// Lines through points.
struct Polyline: Shape {
    var points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        Path { p in
            guard let first = points.first else { return }
            p.move(to: first)
            for point in points.dropFirst() { p.addLine(to: point) }
        }
    }

    /// The first `fraction` of the way along the points.
    static func prefix(_ points: [CGPoint], _ fraction: Double) -> [CGPoint] {
        guard points.count > 1, fraction < 1 else { return points }
        let lengths = zip(points, points.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
        var left = lengths.reduce(0, +) * CGFloat(max(0, fraction))
        var out = [points[0]]
        for (i, length) in lengths.enumerated() {
            if left >= length {
                out.append(points[i + 1])
                left -= length
            } else {
                let t = length > 0 ? left / length : 0
                out.append(CGPoint(x: points[i].x + (points[i + 1].x - points[i].x) * t, y: points[i].y + (points[i + 1].y - points[i].y) * t))
                break
            }
        }
        return out
    }
}

/// A band along points, each its own width across, round at its start.
struct Ribbon: Shape {
    var points: [CGPoint]
    var widths: [CGFloat]
    /// Moved up the screen by this much at each point (a highlight above the band's middle).
    var lift: [CGFloat] = []

    func path(in rect: CGRect) -> Path {
        guard points.count > 1 else { return Path() }
        var left: [CGPoint] = [], right: [CGPoint] = []
        for i in points.indices {
            let a = points[max(0, i - 1)], b = points[min(points.count - 1, i + 1)]
            var dx = b.x - a.x, dy = b.y - a.y
            let d = max(0.0001, hypot(dx, dy)); dx /= d; dy /= d
            let w = (i < widths.count ? widths[i] : widths.last ?? 1) / 2
            let n = CGPoint(x: -dy, y: dx)
            let c = CGPoint(x: points[i].x, y: points[i].y - (i < lift.count ? lift[i] : 0))
            left.append(CGPoint(x: c.x + n.x * w, y: c.y + n.y * w))
            right.append(CGPoint(x: c.x - n.x * w, y: c.y - n.y * w))
        }
        return Path { p in
            p.move(to: left[0])
            for q in left.dropFirst() { p.addLine(to: q) }
            for q in right.reversed() { p.addLine(to: q) }
            p.closeSubpath()
            let w = (widths.first ?? 1) / 2
            p.addEllipse(in: CGRect(x: points[0].x - w, y: points[0].y - w, width: 2 * w, height: 2 * w))
        }
    }
}

/// A solid arrowhead at `tip`, pointing away from `from`, notched at its back.
struct SolidHead: Shape {
    var tip: CGPoint
    var from: CGPoint
    var width: CGFloat
    var length: CGFloat

    func path(in rect: CGRect) -> Path {
        let a = atan2(tip.y - from.y, tip.x - from.x)
        let along = CGPoint(x: cos(a), y: sin(a)), across = CGPoint(x: -sin(a), y: cos(a))
        let base = CGPoint(x: tip.x - along.x * length, y: tip.y - along.y * length)
        let notch = CGPoint(x: tip.x - along.x * length * 0.72, y: tip.y - along.y * length * 0.72)
        return Path { p in
            p.move(to: tip)
            p.addLine(to: CGPoint(x: base.x + across.x * width / 2, y: base.y + across.y * width / 2))
            p.addLine(to: notch)
            p.addLine(to: CGPoint(x: base.x - across.x * width / 2, y: base.y - across.y * width / 2))
            p.closeSubpath()
        }
    }
}

/// An open arrowhead at `tip`, pointing away from `from`.
struct ArrowHead: Shape {
    var tip: CGPoint
    var from: CGPoint
    var size: CGFloat

    func path(in rect: CGRect) -> Path {
        let a = atan2(tip.y - from.y, tip.x - from.x)
        return Path { p in
            p.move(to: CGPoint(x: tip.x - cos(a - 0.5) * size, y: tip.y - sin(a - 0.5) * size))
            p.addLine(to: tip)
            p.addLine(to: CGPoint(x: tip.x - cos(a + 0.5) * size, y: tip.y - sin(a + 0.5) * size))
        }
    }
}

/// Rays out from a circle: from `inner` to `outer` times its radius.
struct Rays: Shape {
    var count: Int
    var inner: CGFloat
    var outer: CGFloat

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY), r = min(rect.width, rect.height) / 2
        return Path { p in
            for k in 0..<count {
                let a = CGFloat(k) / CGFloat(count) * 2 * .pi
                p.move(to: CGPoint(x: c.x + cos(a) * r * inner, y: c.y + sin(a) * r * inner))
                p.addLine(to: CGPoint(x: c.x + cos(a) * r * outer, y: c.y + sin(a) * r * outer))
            }
        }
    }
}

/// A pill with a tick and words in it.
struct ReelPill: View {
    let text: String
    let scale: CGFloat
    var color = Theme.accent
    var size: CGFloat = 14
    var font = ReelFont.condensed

    /// About how wide it is (Chinese letters wider than English ones).
    static func width(_ text: String, scale: CGFloat) -> CGFloat {
        let letters = text.uppercased().reduce(CGFloat(0)) { sum, c in
            sum + (c.unicodeScalars.first.map { $0.value >= 0x2E80 } == true ? 14.6 : 8.6)
        }
        return (letters + 14 + 6 + 22) * scale
    }

    var body: some View {
        HStack(spacing: 6 * scale) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: size * scale, weight: .bold))
            Text(text.uppercased())
                .font(font.font(size * scale, weight: .heavy))
                .tracking(0.6 * scale)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 11 * scale).padding(.vertical, 6 * scale)
        .background(
            Capsule().fill(LinearGradient(colors: [color, color.opacity(0.78)], startPoint: .top, endPoint: .bottom)))
        .overlay(Capsule().stroke(Color.white.opacity(0.35), lineWidth: 1 * scale))
        .shadow(color: color.opacity(0.7), radius: 10 * scale)
        .fixedSize()
    }
}

// MARK: Titles

/// The words over the reel: the header and the progress along the top; in a step its number and its
/// title (lettered in 3D, swinging in), the line under it and its tip; the opening's and the ending's
/// title and line in the same place, and the closing line.
struct ReelTitles: View {
    let plan: ReelPlan
    let part: ReelTimeline.Part
    /// Seconds into the part shown.
    let time: Double
    let scale: CGFloat
    var color = Theme.accent
    /// Where the words can be dragged (in the reel's editor): told which, and how far (nil: let go).
    var drag: ((ReelTextRole, CGSize?) -> Void)?

    private var look: ReelWords { plan.look }

    /// A line of words moved by its nudge, and dragged where dragging is on.
    private func movable<V: View>(_ role: ReelTextRole, _ view: V) -> some View {
        let nudge = role == .header || role == .title ? ReelPoint(x: 0, y: 0) : look.nudge(role)
        return view
            .offset(x: nudge.x * scale, y: nudge.y * scale)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { drag?(role, $0.translation) }
                .onEnded { _ in drag?(role, nil) }, including: drag == nil ? .none : .all)
            .allowsHitTesting(drag != nil)
            .help(drag == nil ? "" : String(localized: "Drag to move the \(role.name.lowercased()) (the title moves the lines under it too)."))
    }
    private func tint(_ role: ReelTextRole) -> Color? { look[role].color.map(ReelPanel.color) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Darker behind the words, so they read over anything.
            LinearGradient(colors: [.black.opacity(0.55), .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: (look.bottom + 40) * scale)
                .frame(maxWidth: .infinity)
                .allowsHitTesting(false)
            movable(.header, topLine
                .frame(width: max(40, ReelFrame.size.width - look.top.x - 20) * scale, alignment: .leading))
                .offset(x: look.top.x * scale, y: look.top.y * scale)
            VStack(alignment: .leading, spacing: 0) {
                switch part {
                case .step(let index) where plan.steps.indices.contains(index):
                    let step = plan.steps[index]
                    // (The closing line comes on the ending, or on the last step when there's none.)
                    words(badge: plan.number(of: index), title: plan.title(of: index), subtitle: step.subtitle, tip: step.tip,
                          ending: plan.closes(index))
                default:
                    EmptyView()
                }
            }
            .frame(width: max(60, ReelFrame.size.width - look.words.x - 14) * scale, alignment: .leading)
            .offset(x: look.words.x * scale, y: look.words.y * scale)
            tourNote
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// While the camera's held at one of a step's stops, what it says there: low down, across the middle.
    @ViewBuilder private var tourNote: some View {
        if case .step(let index) = part, plan.steps.indices.contains(index) {
            let step = plan.steps[index]
            let at = step.tourLook(at: time)
            if let stop = at.stop, step.tour.indices.contains(stop), !step.tour[stop].note[plan.language].isEmpty {
                let shown = Ease.out(at.held / 0.35) * min(1, at.left / 0.25)
                let style = look[.tip]
                HStack(spacing: 7 * scale) {
                    Text("\(stop + 1)/\(step.tour.count)")
                        .font(.system(size: 12 * scale, weight: .black).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5 * scale).padding(.vertical, 2 * scale)
                        .background(color, in: Capsule())
                    Text(step.tour[stop].note[plan.language].uppercased())
                        .font(style.font.font(CGFloat(style.size + 7) * scale, weight: .heavy))
                        .tracking(0.6 * scale)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                }
                .padding(.horizontal, 12 * scale).padding(.vertical, 8 * scale)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 8 * scale, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8 * scale, style: .continuous).stroke(color.opacity(0.8), lineWidth: 1.2 * scale))
                .scaleEffect(0.85 + 0.15 * shown)
                .opacity(shown)
                .frame(width: ReelFrame.size.width * scale)
                .offset(y: ReelFrame.size.height * 0.76 * scale)
                .allowsHitTesting(false)
            }
        }
    }

    /// The small line along the top, with the dots.
    private var topLine: some View {
        let style = look[.header]
        let chinese = plan.language == .zh
        return HStack(alignment: .center) {
            // (Chinese at its own width: stretched and spaced, its letters drift apart.)
            Text(plan.header[plan.language].uppercased())
                .font(style.font.font(CGFloat(style.size + (chinese ? 1 : 0)) * scale, weight: .bold, wide: !chinese))
                .tracking((chinese || style.font != .condensed ? 0.4 : 1.4) * scale)
                .minimumScaleFactor(0.6)
                .foregroundStyle(tint(.header) ?? .white.opacity(0.85))
                .lineLimit(1)
            Spacer(minLength: 8 * scale)
            if plan.showsProgress, plan.keyCount > 1 { progress }
        }
    }

    /// A part's words: its number (a step's), its title lettered in 3D, the line under it, its tip, and the
    /// closing line where it comes.
    @ViewBuilder private func words(badge: Int?, title: ReelText, subtitle: ReelText, tip: ReelText, ending showsEnding: Bool) -> some View {
        let enter = Ease.out(time / 0.5)
        let big = look[.title]
        let size = CGFloat(big.size) * scale
        movable(.title, HStack(alignment: .center, spacing: size * 0.24) {
            if let badge {
            Text("\(badge)")
                .font(.system(size: size * 0.45, weight: .black).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: size * 0.78, height: size * 0.78)
                .background(Circle().fill(LinearGradient(colors: [color, color.opacity(0.7)], startPoint: .top, endPoint: .bottom)))
                .overlay(Circle().stroke(Color.white.opacity(0.4), lineWidth: 1 * scale))
                .shadow(color: color.opacity(0.8 * big.glow), radius: 8 * scale)
                .scaleEffect(Ease.back(time / 0.45))
            }
            Title3D(text: title[plan.language], size: size, depth: big.depth ? size * 0.15 : 0, color: color,
                    face: tint(.title) ?? .white, font: big.font, glow: big.glow)
                .rotation3DEffect(.degrees(-75 * (1 - enter)), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.6)
                .opacity(enter)
        })
        if !subtitle[plan.language].isEmpty {
            let style = look[.subtitle]
            movable(.subtitle, Text(subtitle[plan.language])
                .font(style.font.font(CGFloat(style.size) * scale, weight: .semibold))
                .foregroundStyle(tint(.subtitle) ?? .white.opacity(0.92))
                .shadow(color: .black.opacity(0.6), radius: 4 * scale)
                .padding(.top, 5 * scale)
                .offset(y: 10 * scale * (1 - Ease.out((time - 0.15) / 0.45)))
                .opacity(Ease.out((time - 0.15) / 0.45)))
        }
        if !tip[plan.language].isEmpty {
            let style = look[.tip]
            movable(.tip, ReelPill(text: tip[plan.language], scale: scale, color: tint(.tip) ?? color, size: CGFloat(style.size), font: style.font)
                .padding(.top, 9 * scale)
                .scaleEffect(Ease.back((time - 0.35) / 0.4), anchor: .leading)
                .opacity(time > 0.35 ? 1 : 0))
        }
        if showsEnding, !plan.ending[plan.language].isEmpty {
            movable(.ending, ending
                .padding(.top, 9 * scale)
                .opacity(Ease.out((time - 0.8) / 0.4))
                .offset(x: -14 * scale * (1 - Ease.out((time - 0.8) / 0.4))))
        }
    }

    private var ending: some View {
        let style = look[.ending]
        return Text(plan.ending[plan.language].uppercased())
            .font(style.font.font(CGFloat(style.size) * scale, weight: .heavy))
            .tracking(0.5 * scale)
            .foregroundStyle(.white)
            .padding(.horizontal, 9 * scale).padding(.vertical, 5 * scale)
            .background(tint(.ending) ?? color, in: RoundedRectangle(cornerRadius: 4 * scale, style: .continuous))
    }

    /// A segment for each step: the one shown long and lit, the ones before lit; all lit at the end.
    private var progress: some View {
        // (Only the key steps have dots: none lit in the opening, all in the ending.)
        let shown: Int = {
            guard case .step(let i) = part, plan.steps.indices.contains(i) else { return -1 }
            switch plan.steps[i].kind {
            case .opening: return -1
            case .ending: return plan.keyCount
            case .key: return (plan.number(of: i) ?? 1) - 1
            }
        }()
        return HStack(spacing: 4 * scale) {
            ForEach(0..<plan.keyCount, id: \.self) { i in
                Capsule()
                    .fill(i == shown ? color : Color.white.opacity(shown > i ? 0.75 : 0.3))
                    .frame(width: (i == shown ? 16 : 5) * scale, height: 5 * scale)
            }
        }
    }
}

/// Words lettered in 3D: a face (white) over sides stepping back in the accent's shades, a sheen across,
/// and a glow. With no depth, flat.
struct Title3D: View {
    let text: String
    let size: CGFloat
    let depth: CGFloat
    var color = Theme.accent
    var face = Color.white
    var font = ReelFont.condensed
    var glow = 1.0

    var body: some View {
        let words = Text(text.uppercased()).font(font.font(size, weight: .black, narrow: true))
        ZStack(alignment: .topLeading) {
            // The sides: copies stepping down and right, darker as they go back.
            if depth > 0 {
                ForEach((1...12).reversed(), id: \.self) { i in
                    let k = CGFloat(i) / 12
                    words
                        .foregroundStyle(color.mix(with: .black, by: 0.15 + 0.6 * k))
                        .offset(x: depth * k * 0.5, y: depth * k)
                }
            }
            // The face, with light falling from above.
            words
                .foregroundStyle(LinearGradient(colors: [face, face.mix(with: .black, by: 0.14)], startPoint: .top, endPoint: .bottom))
            // A sheen across it: the same words laid over, so it falls on each line where it is.
            words
                .foregroundStyle(LinearGradient(colors: [.clear, .white.opacity(0.9), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
                .blendMode(.plusLighter)
                .opacity(0.35)
        }
        .fixedSize(horizontal: false, vertical: true)
        .shadow(color: color.opacity(0.35 * glow), radius: size * 0.16)
        .shadow(color: .black.opacity(0.6), radius: size * 0.05, y: size * 0.1)
    }
}

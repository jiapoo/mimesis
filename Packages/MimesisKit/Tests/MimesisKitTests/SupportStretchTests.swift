import Foundation
import Testing
@testable import MimesisKit

/// The other hand on the racket: on in its stretch, eased on and off either side, kept with the clip.
@Suite struct SupportStretchTests {
    @Test func onInItsStretchEasedEitherSide() throws {
        let s = SupportStretch(start: 1, end: 2)
        #expect(s.weight(at: 1.5) == 1)
        #expect(s.weight(at: 1) == 1 && s.weight(at: 2) == 1)
        #expect(s.weight(at: 0.5) == 0 && s.weight(at: 2.5) == 0)
        let easing = s.weight(at: 2 + SupportStretch.ease / 2)
        #expect(easing > 0.3 && easing < 0.7)
        #expect([s].holding(1.5) == s && [s].holding(2.05) == nil)
        #expect([s].at(2.05) == s)
    }

    @Test func keptWithTheClip() throws {
        let s = SupportStretch(start: 0.2, end: 1.4, along: 0.24, shape: "pinch")
        let data = try JSONEncoder().encode(StoredAdjustments(hold: .init(), layers: [], look: .init(), supports: [s]))
        let back = try JSONDecoder().decode(StoredAdjustments.self, from: data)
        #expect(back.supports == [s])
        // (Older files, without it: none.)
        let old = try JSONDecoder().decode(StoredAdjustments.self, from: JSONEncoder().encode(StoredAdjustments(hold: .init(), layers: [], look: .init())))
        #expect(old.supports.isEmpty)
    }
}

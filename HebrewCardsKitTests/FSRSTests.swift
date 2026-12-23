import Foundation
import Testing
@testable import HebrewCardsKit

private final class BundleToken {}

struct FSRSTests {
    struct Step: Decodable {
        let rating: Int, elapsedDays: Int, phase: String, step: Int?
        let stability: Double, difficulty: Double, intervalSeconds: Int
    }

    /// ТЗ, раздел 12, пункт 1.
    @Test func matchesPyFSRSOnFiftySequences() throws {
        let url = try #require(Bundle(for: BundleToken.self).url(forResource: "fsrs", withExtension: "json"))
        let sequences = try JSONDecoder().decode([[Step]].self, from: Data(contentsOf: url))
        #expect(sequences.count == 50)
        for (n, sequence) in sequences.enumerated() {
            var memory: Memory?
            for (i, step) in sequence.enumerated() {
                let rating = try #require(Rating(rawValue: step.rating))
                let (next, interval) = FSRS.review(memory, rating: rating, elapsedDays: step.elapsedDays)
                let seconds = switch interval {
                case .minutes(let m): m * 60
                case .days(let d): d * 86400
                }
                #expect(abs(next.stability - step.stability) < 1e-6 * max(1, step.stability), "\(n)/\(i)")
                #expect(abs(next.difficulty - step.difficulty) < 1e-6, "\(n)/\(i)")
                #expect(next.phase.rawValue == step.phase, "\(n)/\(i)")
                #expect(next.step == step.step ?? 0, "\(n)/\(i)")
                #expect(seconds == step.intervalSeconds, "\(n)/\(i)")
                memory = next
            }
        }
    }
}

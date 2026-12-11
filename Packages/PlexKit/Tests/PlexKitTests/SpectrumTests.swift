import Foundation
import Testing
@testable import PlexKit

struct SpectrumTests {
    @Test func aSineLightsItsOwnBand() {
        let analyzer = SpectrumAnalyzer(bandCount: 16)
        let rate = 44_100.0
        let frequency = 1_000.0
        let samples = (0..<analyzer.size).map { Float(sin(2 * .pi * frequency * Double($0) / rate)) * 0.5 }
        let bands = samples.withUnsafeBufferPointer { analyzer.bands(of: $0, sampleRate: rate) }

        let edges = SpectrumAnalyzer.edges(bandCount: 16, sampleRate: rate)
        let expected = edges.firstIndex { $0.contains(frequency) }!
        #expect(bands.firstIndex(of: bands.max()!) == expected)
        #expect(bands[expected] > 0.8)
        // Far from the tone, close to silence.
        #expect(bands[0] < 0.3)
        #expect(bands[15] < 0.3)
    }

    @Test func silenceIsZero() {
        let analyzer = SpectrumAnalyzer(bandCount: 8)
        let samples = [Float](repeating: 0, count: analyzer.size)
        let bands = samples.withUnsafeBufferPointer { analyzer.bands(of: $0, sampleRate: 48_000) }
        #expect(bands.allSatisfy { $0 == 0 })
    }

    @Test func bandsCoverTheRangeWithoutGaps() {
        let edges = SpectrumAnalyzer.edges(bandCount: 10, sampleRate: 48_000)
        #expect(abs(edges.first!.lowerBound - 40) < 0.001)
        #expect(abs(edges.last!.upperBound - 16_000) < 0.5)
        for (a, b) in zip(edges, edges.dropFirst()) {
            #expect(abs(a.upperBound - b.lowerBound) < 0.001)
        }
    }

    @Test func levelsDecode() throws {
        let json = #"{"MediaContainer":{"size":3,"Level":[{"v":-20.5},{"v":-31},{"v":-60}]}}"#
        let levels = try JSONDecoder().decode(LevelsResponse.self, from: Data(json.utf8)).levels
        #expect(levels == [-20.5, -31, -60])
    }
}

import Foundation
import Testing
@testable import SegueKit

struct HotCueTests {
    let places = [CuePlace(kind: .start, time: 0.1), CuePlace(kind: .drop, time: 46), CuePlace(kind: .mixOut, time: 150)]

    @Test func eachKindOfSuggestionHasItsOwnPad() {
        var sheet = CueSheet()
        sheet.suggest(places)
        #expect(sheet.cues.map(\.letter) == ["A", "C", "F"])
        #expect(sheet.cues.allSatisfy { !$0.isMine })
        #expect(sheet[2]?.name == "Drop")
    }

    @Test func aNewSuggestionNeverChangesACueOfThePerson() {
        var sheet = CueSheet()
        sheet.suggest(places)
        sheet.move(2, to: 47)
        sheet.rename(0, to: "Kick")
        sheet.set(6, at: 61, name: "Vocal")
        sheet.suggest([CuePlace(kind: .start, time: 9), CuePlace(kind: .drop, time: 80), CuePlace(kind: .mixOut, time: 140)])
        #expect(sheet[2]?.time == 47 && sheet[2]?.isMine == true)
        #expect(sheet[0]?.time == 0.1 && sheet[0]?.name == "Kick")
        #expect(sheet[6]?.name == "Vocal")
        #expect(sheet[5]?.time == 140)
    }

    @Test func aSuggestionThatWasDeletedStaysAwayUntilThePersonAsks() {
        var sheet = CueSheet()
        sheet.suggest(places)
        sheet.remove(2)
        sheet.suggest(places)
        #expect(sheet[2] == nil)
        sheet.suggest(places, asked: true)
        #expect(sheet[2]?.time == 46)
    }

    @Test func suggestionsReplaceTheCuesOfThePersonOnlyWhenAskedTo() {
        var sheet = CueSheet()
        sheet.suggest(places)
        sheet.move(2, to: 80); sheet.set(1, at: 23); sheet.set(7, at: 46)
        #expect(sheet.ownInPlaceOfSuggestions.map(\.letter) == ["B", "C"])
        var kept = sheet
        kept.suggest(places, asked: true)
        #expect(kept[2]?.time == 80 && kept[1]?.time == 23)
        sheet.suggest(places, asked: true, replacing: true)
        #expect(sheet[2] == HotCue(pad: 2, time: 46, name: "Drop", isMine: false))
        #expect(sheet[1] == nil && sheet[7]?.time == 46 && sheet[7]?.isMine == true)
    }

    @Test func onePadGoesBackToItsSuggestion() {
        var sheet = CueSheet()
        sheet.suggest(places)
        sheet.move(2, to: 80); sheet.move(5, to: 151)
        sheet.reset(2, to: places[1])
        #expect(sheet[2]?.time == 46 && sheet[2]?.isMine == false && sheet[5]?.time == 151)
        sheet.reset(0, to: places[1])
        #expect(sheet[0]?.time == 0.1)
    }

    @Test func aNewCueIsNamedAfterItsPad() {
        var sheet = CueSheet()
        sheet.set(1, at: 23); sheet.set(6, at: 40)
        #expect(sheet.cues.map(\.name) == ["Build-up", "Cue G"])
        #expect(Set(HotCue.pads.map(HotCue.usualName)).count == 8)
    }

    @Test func aSuggestionBesideACueOfThePersonIsLeftOut() {
        var sheet = CueSheet()
        sheet.set(7, at: 46.05)
        sheet.suggest(places)
        #expect(sheet[2] == nil && sheet[7]?.time == 46.05)
    }

    @Test func theSheetSurvivesBeingSaved() throws {
        var sheet = CueSheet()
        sheet.suggest(places); sheet.remove(0); sheet.set(7, at: 3)
        let data = try #require(sheet.data)
        #expect(CueSheet(data: data) == sheet)
        #expect(CueSheet(data: Data("nonsense".utf8)) == nil)
    }

    @Test func oldMarksBecomeCues() {
        #expect(CueSheet(marks: [48, 12]).cues.map(\.letter) == ["G", "H"])
        #expect(CueSheet(marks: [48, 12]).cues.map(\.time) == [12, 48])
        #expect(CueSheet(marks: [1, 2, 3]).cues.map(\.letter) == ["A", "B", "C"])
        #expect(CueSheet(marks: Array(stride(from: 1, to: 12, by: 1))).cues.count == 8)
        #expect(CueSheet(marks: [5]).hasSuggestions == false)
    }

    @Test func oddTimesDoNoHarm() {
        var sheet = CueSheet()
        sheet.set(0, at: .nan); sheet.set(9, at: 3); sheet.set(1, at: -4)
        #expect(sheet.cues.map(\.time) == [0])
        sheet.cut(at: 0)
        #expect(sheet.cues.isEmpty)
    }
}

struct CuePlaceTests {
    @Test func aDropAndABreakdownAreFoundOnTheBar() throws {
        // Loud with hats from beat 64 to 127 and from 160 to 223, quiet before and between.
        let rate = AudioAnalysis.sampleRate, seconds = 124.0
        let quiet = ListeningTests.track(seconds: seconds, bpm: 120, level: 0.05)
        let first = ListeningTests.track(seconds: seconds, bpm: 120, hats: 64...127, level: 0.8), second = ListeningTests.track(seconds: seconds, bpm: 120, hats: 160...223, level: 0.8)
        let samples = quiet.indices.map { i -> Float in
            let beat = Int(Double(i) / rate * 2)
            return (64...127).contains(beat) ? first[i] : (160...223).contains(beat) ? second[i] : quiet[i]
        }
        let found = try #require(TrackStructure.find(samples, rate: rate, bpm: 120)).places
        func time(_ kind: CuePlace.Kind) -> Double { found.first { $0.kind == kind }?.time ?? -1 }
        #expect(abs(time(.drop) - 32) < 0.06 && abs(time(.breakdown) - 64) < 0.06 && abs(time(.secondDrop) - 80) < 0.06, "\(found)")
        #expect(time(.start) < 2.1 && time(.buildUp) < time(.drop) && time(.mixOut) > time(.secondDrop))
    }

    /// The low, middle and high level of each beat. Loud beats have a kick, soft ones only a bass.
    private func places(_ parts: [(beats: Int, level: [Double])]) -> [CuePlace.Kind: Int] {
        let beats = parts.flatMap { Array(repeating: $0.level, count: $0.beats) }
        func mean(_ a: Int, _ b: Int) -> [Double] {
            let part = beats[max(0, a)..<max(max(0, a) + 1, min(beats.count, b))]
            return (0..<3).map { band in part.reduce(0) { $0 + $1[band] } / Double(part.count) }
        }
        return Dictionary(uniqueKeysWithValues: CuePlace.find(count: beats.count, line: 0, novelty: beats.map { _ in 1 }, mean: mean).map { ($0.kind, $0.beat) })
    }

    @Test func aBassThatComesInEarlyIsNotTheDrop() {
        // Seen in a real song: a soft bass from the ninth bar, the kick eight bars later, and the biggest jump near the end.
        let quiet = [0.7, 3, 0.2], bass = [3.4, 3.3, 1.4], full = [4.5, 3.3, 2.5]
        let found = places([(32, quiet), (32, bass), (192, full), (96, bass), (32, quiet), (96, full), (32, quiet)])
        #expect(found[.drop] == 64, "\(found)")
        #expect(found[.secondDrop] == 384, "\(found)")
    }

    @Test func eachKindHasItsOwnPad() {
        #expect(Set(CuePlace.Kind.allCases.map(\.pad)).count == CuePlace.Kind.allCases.count)
    }

    @Test func aSongAt48KilohertzHasItsBeatsAtTheSamePlace() throws {
        let rate = 24_000.0, samples = (0..<Int(rate * 2)).map { Float(sin(2 * .pi * 100 * Double($0) / rate)) }
        let same = AudioAnalysis.resample(samples, from: rate)
        #expect(abs(Double(same.count) / AudioAnalysis.sampleRate - 2) < 0.001)
        #expect(same.enumerated().allSatisfy { abs($1 - Float(sin(2 * .pi * 100 * Double($0) / AudioAnalysis.sampleRate))) < 0.001 })
        #expect(AudioAnalysis.resample(samples, from: AudioAnalysis.sampleRate) == samples)
    }
}

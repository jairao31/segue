import Foundation
import Testing
@testable import SegueKit

@MainActor @Suite("The controller on the Learn page") struct DeckPanelTests {
    let panel = DeckPanel()

    private func reading(_ id: String) -> String { panel.choose(id); return panel.reading }
    private func isLit(_ id: String) -> Bool { panel.part(id).map(panel.isLit) ?? false }
    private func click(_ id: String) { panel.press(id); panel.release(id) }

    @Test func aKnobStaysInsideItsEndsAndClicksIntoTheMiddle() {
        panel.set("mixer.ch1.low", to: 3)
        #expect(panel.reading == "+6 dB")
        panel.set("mixer.ch1.low", to: -1)
        #expect(panel.reading == "−26 dB")
        panel.set("mixer.ch1.low", to: 0.49)
        #expect(panel.part("mixer.ch1.low")?.value == 0.5 && panel.reading == "0 dB")
    }

    @Test func movingAControlChoosesIt() {
        panel.set("mixer.crossfader", to: 0)
        #expect(panel.chosen == "mixer.crossfader" && panel.reading == "Channel 1, 100%")
        #expect(panel.part("mixer.ch1.low")?.value == 0.5)
    }

    @Test func theTempoSliderIsFasterAtTheBottom() {
        panel.set("left.tempo", to: 0)
        #expect(panel.reading == "+6.0% · range ±6")
        panel.set("left.tempo", to: 1)
        #expect(panel.reading == "−6.0% · range ±6")
    }

    /// The drill once said it the wrong way round.
    @Test func beatmatchingByEarMovesTheTempoSliderTheRightWay() throws {
        let steps = try #require(Drills.all.first { $0.id == "match-ear" }).steps
        let step = try #require(steps.first { $0.contains("TEMPO slider") })
        let ahead = try #require(step.range(of: "runs ahead")), behind = try #require(step.range(of: "falls behind"))
        #expect(step[ahead.upperBound..<behind.lowerBound].contains("slider up") && step[behind.upperBound...].contains("slide it down"))
    }

    @Test func shiftWithSyncChangesTheTempoRangeOfThatDeck() {
        panel.isShiftKeyDown = true
        click("left.sync")
        #expect(panel.reading == "Tempo range ±10" && !isLit("left.sync"))
        panel.isShiftKeyDown = false
        panel.set("left.tempo", to: 0)
        #expect(panel.reading == "+10.0% · range ±10")
        panel.set("right.tempo", to: 0)
        #expect(panel.reading == "+6.0% · range ±6")
    }

    @Test func theEffectSwitchHasThreePlaces() {
        for (value, name) in [(0.1, "Channel 1"), (0.4, "Channel 2"), (0.9, "Both channels")] {
            panel.set("mixer.fxchannel", to: value)
            #expect(panel.reading == name)
        }
        panel.nudge("mixer.fxchannel", -1)
        #expect(panel.reading == "Channel 2")
    }

    @Test func onePadModeAtATimeOnEachDeck() {
        click("left.padfx")
        #expect(isLit("left.padfx") && !isLit("left.hotcue") && isLit("right.hotcue"))
        click("left.padfx")
        #expect(isLit("left.padfx"))
    }

    @Test func aHotCueStaysLitInItsModeUntilShiftDeletesIt() {
        click("left.pad3")
        #expect(panel.reading == "Cue set" && isLit("left.pad3"))
        click("left.pad3")
        #expect(panel.reading == "Jumps to its cue")
        click("left.beatjump")
        #expect(!isLit("left.pad3"))
        click("left.hotcue")
        #expect(isLit("left.pad3"))
        click("left.shift")
        click("left.pad3")
        #expect(panel.reading == "Cue deleted" && !isLit("left.pad3"))
    }

    @Test func aLoopNeedsAStart() {
        click("left.out")
        #expect(panel.reading == "Press IN first" && !isLit("left.out"))
        click("left.in"); click("left.out")
        #expect(isLit("left.in") && isLit("left.out"))
        click("left.exit")
        #expect(!isLit("left.in") && !isLit("left.out") && !isLit("left.exit") && panel.reading == "Loop off")
        click("left.exit")
        #expect(isLit("left.in") && isLit("left.out") && !isLit("right.in"))
    }

    @Test func theWheelTurnsWhileTheDeckPlaysAndStopsUnderTheHand() {
        let now = Date.now
        panel.press("left.play", at: now)
        let wheel = panel.part("left.jog")!
        #expect(abs(wheel.angle(at: now + 0.9) - 180) < 0.001)
        #expect(panel.part("right.jog")!.angle(at: now + 1) == 0)
        panel.grab("left.jog", at: now + 0.9)
        #expect(abs(wheel.angle(at: now + 5) - 180) < 0.001 && panel.reading == "Holds the track")
        panel.turn("left.jog", by: -20)
        #expect(panel.reading == "Backward")
        panel.letGo("left.jog", at: now + 6)
        #expect(abs(wheel.angle(at: now + 6.1) - 180) < 0.001)
        panel.press("left.cue", at: now + 7)
        #expect(!isLit("left.play") && wheel.spinsSince == nil)
    }

    @Test func theMeterShowsTheSoundBeforeTheFader() {
        #expect(panel.meter(.a) == 0)
        click("left.play")
        #expect(panel.meter(.a) == 3 && panel.meter(.b) == 0)
        panel.set("mixer.ch1.fader", to: 0)
        #expect(panel.meter(.a) == 3)
        panel.set("mixer.ch1.trim", to: 1)
        #expect(panel.meter(.a) == DeckLayout.meterLightCount)
    }

    @Test func holdButtonsLightOnlyWhileHeld() {
        panel.press("mixer.fxselect")
        #expect(isLit("mixer.fxselect"))
        panel.release("mixer.fxselect")
        #expect(!isLit("mixer.fxselect"))
    }

    @Test func resetPutsEverythingBack() {
        #expect(panel.isAtStart)
        for part in panel.parts where part.control.base != "shift" {
            switch part.control.move {
            case .turn, .slide: panel.set(part.id, to: part.control.startValue == 0 ? 1 : 0)
            case .spin: panel.turn(part.id, by: 40)
            default: click(part.id)
            }
        }
        #expect(!panel.isAtStart)
        panel.resetAll()
        #expect(panel.isAtStart && panel.parts.allSatisfy(\.isAtStart))
        panel.set("mixer.ch1.hi", to: 0.2)
        panel.reset("mixer.ch1.hi")
        #expect(panel.isAtStart)
    }

    @Test func theArrowKeysReachEveryControl() {
        let first = panel.chosen
        var seen: Set<String> = []
        for _ in panel.parts { seen.insert(panel.chosen); panel.chooseNext(1) }
        #expect(seen.count == panel.parts.count && panel.chosen == first)
    }

    @Test func everySecondJobHasAShortName() {
        for control in DeckLayout.controls where control.shift != nil { #expect((control.shiftName ?? "").count < 14, "\(control.id)") }
        #expect(DeckLayout.control("left.in")?.shiftName == "IN ADJ" && DeckLayout.control("mixer.fxselect")?.shiftName == "With SHIFT")
    }
}

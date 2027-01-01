import SegueKit
import SwiftUI

/// The letter of a pad. Outlined when Segue suggested the cue, filled when the person set it.
struct CueLetter: View {
    let letter: String
    let key: CamelotKey?
    var isMine = false
    var isEmpty = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Space.xs)
        Text(letter).font(.caption.bold())
            .foregroundStyle(isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(isMine ? CamelotColor.onBar(key) : CamelotColor.bar(key)))
            .frame(width: 20, height: 20)
            .background(isMine ? CamelotColor.bar(key) : .clear, in: shape)
            .overlay { shape.strokeBorder(isEmpty ? AnyShapeStyle(Light.line) : AnyShapeStyle(CamelotColor.bar(key)), lineWidth: 1) }
            .accessibilityHidden(true)
    }
}

/// The Hot Cues tab of the Mix Finder: the song up close and as a whole, the eight pads, and the cue that is open.
struct HotCuesView: View {
    @Environment(AppModel.self) private var model
    let track: Track
    @State private var wave: Envelope?
    @FocusState private var isNaming: Bool

    var body: some View {
        @Bindable var model = model
        let sheet = track.cues, key = track.key
        VStack(alignment: .leading, spacing: Space.md) {
            CloseUp(track: track, wave: wave, cues: sheet.cues)
            Overview(track: track, wave: wave, cues: sheet.cues)
            HStack(spacing: Space.md) {
                PlayButton(track: track)
                CueClock(track: track)
                Spacer(minLength: 0)
                Button { model.snapsCues.toggle() } label: {
                    Label("Snap to Beat", systemImage: model.snapsCues ? "checkmark" : "circle.dotted")
                }
                .help("A cue you set or move goes exactly on the nearest beat, so it starts in time. Switch it off for a place between two beats (⌥⇧⌘S)").accessibilityAddTraits(model.snapsCues ? .isSelected : [])
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.sm), count: 4), spacing: Space.sm) {
                ForEach(HotCue.pads, id: \.self) { pad in Pad(track: track, pad: pad, cue: sheet[pad], isOpen: model.cuePad == pad && sheet[pad] != nil) }
            }
            if let pad = model.cuePad, let cue = sheet[pad] { editor(cue, key) } else { hint(sheet) }
            HStack(spacing: Space.lg) {
                legend("A", "Suggested by Segue", isMine: false, key)
                legend("A", "Set by you", isMine: true, key)
            }
            HStack(spacing: Space.sm) {
                Button("Suggest Cues", systemImage: "wand.and.stars") { Task { await model.suggestCues(for: track) } }
                    .help("Bring back what Segue suggested. It asks before it replaces a cue of yours (⌥⌘C)")
                Spacer(minLength: 0)
                Button("Export to rekordbox…") { model.beginRekordboxExport() }.help("Send this song, a folder, a playlist or the whole Crate to rekordbox, with the cues (⌥⌘X)")
            }.disabled(!track.fileExists)
            Divider()
            jobs
        }
        .ask(model.cueQuestion?.title ?? "", isPresented: Binding(get: { model.cueQuestion?.song == track.uuid }, set: { if !$0 { model.cueQuestion = nil } }),
             message: model.cueQuestion?.message ?? "", actions: questionActions)
        .task(id: "\(track.uuid)\(track.bpm)") {
            wave = model.waves.known(track)
            if wave == nil { wave = await model.waves.envelope(for: track) }
        }
        .onAppear { PadKeys.listen(for: model) }
        .onChange(of: track.uuid, initial: true) { model.cuePad = nil; model.cuesBefore = nil }
    }

    private func editor(_ cue: HotCue, _ key: CamelotKey?) -> some View {
        HStack(spacing: Space.sm) {
            CueLetter(letter: cue.letter, key: key, isMine: cue.isMine)
            TextField("Name", text: name(of: cue))
                .focused($isNaming).padding(.trailing, Space.lg).wellField().accessibilityLabel("Name of cue \(cue.letter)")
                .overlay(alignment: .trailing) { nameMenu(cue) }
            Group {
                if let place = model.suggestion(for: cue.pad, of: track) {
                    Button("Use Segue's Suggestion", systemImage: "arrow.uturn.backward") { model.useSuggestion(for: cue.pad, of: track) }
                        .help("Put \(cue.letter) back to Segue's suggestion: \(place.kind.name) at \(StatusText.duration(Int(place.time))) (⌃⌥⌘U)")
                }
                Button("One beat earlier", systemImage: "chevron.left") { model.nudgeCue(-1) }.help("Move this cue one beat earlier (⌃⌘←)")
                Button("One beat later", systemImage: "chevron.right") { model.nudgeCue(1) }.help("Move this cue one beat later (⌃⌘→)")
                Button("Delete cue", systemImage: "xmark") { model.deleteCue() }.help("Delete this cue (⌃⌥⌘D)")
            }.labelStyle(.iconOnly)
        }
    }

    private func name(of cue: HotCue) -> Binding<String> {
        Binding(get: { track.cues[cue.pad]?.name ?? "" }, set: { model.renameCue(cue.pad, in: track, to: $0) })
    }

    /// The usual names, at the end of the field. Any other name can be typed.
    private func nameMenu(_ cue: HotCue) -> some View {
        Menu {
            Picker("Name", selection: name(of: cue)) {
                ForEach(CuePlace.Kind.allCases, id: \.self) { Text("\($0.name)  (\(HotCue.letter($0.pad)))").tag($0.name) }
                Divider()
                ForEach(HotCue.moreNames, id: \.self) { Text($0).tag($0) }
            }.pickerStyle(.inline).labelsHidden()
            Divider()
            Button("Type a Name…") { isNaming = true }
        } label: {
            Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(.secondary).frame(width: 28, height: 28).contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("Choose a usual name, or type your own").accessibilityLabel("Usual names")
    }

    private var questionActions: [AskAction] {
        guard let question = model.cueQuestion else { return [] }
        return [AskAction(title: "Keep Mine", kind: .main) { model.bringBackCues(question.places, for: track, replacing: false) },
                AskAction(title: "Replace") { model.bringBackCues(question.places, for: track, replacing: true) }, .cancel()]
    }

    /// What each letter stands for. It is the same in every song.
    private var jobs: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("What each pad is for").font(.partTitle).accessibilityAddTraits(.isHeader)
            ForEach(CuePlace.Kind.allCases, id: \.self) { job([HotCue.letter($0.pad)], $0.name, $0.use) }
            job(["G", "H"], "Yours", "Any place you like, such as a vocal or a loop")
        }
    }

    private func job(_ letters: [String], _ name: String, _ use: String) -> some View {
        HStack(alignment: .top, spacing: Space.sm) {
            HStack(spacing: Space.xs) { ForEach(letters, id: \.self) { CueLetter(letter: $0, key: nil, isEmpty: true) } }.frame(width: 44, alignment: .leading)
            Text(name).fontWeight(.medium).frame(width: 76, height: 20, alignment: .leading)
            Text(use).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(minHeight: 20)
        }.font(.callout).accessibilityElement(children: .combine)
    }

    @ViewBuilder private func hint(_ sheet: CueSheet) -> some View {
        HStack(spacing: Space.sm) {
            if let before = model.cuesBefore, before.song == track.uuid {
                Text(before.change).foregroundStyle(.secondary)
                Button("Undo") { model.undoCueChange() }.controlSize(.small).help("Bring back the cues from before (⌃⌘Z)")
            } else if sheet.cues.isEmpty, model.analysingIDs.contains(track.uuid) {
                ProgressView().controlSize(.small)
                Text("Looking for good places…").foregroundStyle(.secondary)
            } else {
                Text("Click an empty pad to set a cue where the song is. Drag a letter to move it.").foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }.font(.callout).fixedSize(horizontal: false, vertical: true).frame(minHeight: 28)
    }

    private func legend(_ letter: String, _ words: String, isMine: Bool, _ key: CamelotKey?) -> some View {
        HStack(spacing: Space.sm) {
            CueLetter(letter: letter, key: key, isMine: isMine)
            Text(words).font(.callout).foregroundStyle(.secondary)
        }.accessibilityElement(children: .combine)
    }
}

private struct Pad: View {
    @Environment(AppModel.self) private var model
    @State private var hovering = false
    let track: Track
    let pad: Int
    let cue: HotCue?
    let isOpen: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Space.sm), letter = HotCue.letter(pad)
        Button { model.press(pad: pad, of: track) } label: {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack(spacing: Space.xs) {
                    CueLetter(letter: letter, key: track.key, isMine: cue?.isMine == true, isEmpty: cue == nil)
                    Spacer(minLength: 0)
                    if let cue { Text(StatusText.duration(Int(cue.time))).font(.callout).monospacedDigit().foregroundStyle(.secondary) }
                }
                Text(cue?.name ?? HotCue.job(pad)?.name ?? "Yours").font(.callout.weight(.medium)).lineLimit(1)
                    .foregroundStyle(cue == nil ? .secondary : .primary)
            }
            .padding(Space.sm).frame(maxWidth: .infinity, alignment: .leading)
            .background(hovering ? Light.raisedHover : cue == nil ? .clear : Light.raised, in: shape)
            .overlay {
                if isOpen { shape.strokeBorder(CamelotColor.bar(track.key), lineWidth: 2) }
                else if cue == nil { shape.strokeBorder(Light.raisedHover, style: StrokeStyle(lineWidth: 1, dash: [4, 4])) }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
        .help(cue.map { "Play from \($0.name.isEmpty ? "cue \(letter)" : $0.name) (\(pad + 1))" } ?? "Set \(HotCue.job(pad).map { "\(letter), \($0.name)," } ?? "cue \(letter)") where the song is (\(pad + 1))")
        .contextMenu {
            Button("Set Here") { model.setCue(pad, in: track) }
            if let place = model.suggestion(for: pad, of: track) {
                Button("Use Segue's Suggestion (\(StatusText.duration(Int(place.time))))") { model.useSuggestion(for: pad, of: track) }
            }
            if cue != nil { Button("Delete Cue") { model.cuePad = pad; model.deleteCue() } }
        }
        .accessibilityLabel(cue.map { "Cue \(letter), \($0.name), \(StatusText.duration(Int($0.time))), \($0.isMine ? "set by you" : "suggested")" } ?? "Cue \(letter), empty")
    }
}

private struct PlayButton: View {
    @Environment(AppModel.self) private var model
    let track: Track

    var body: some View {
        let isHere = model.player.id == track.uuid, plays = isHere && model.player.playing
        Button(plays ? "Pause" : "Play", systemImage: plays ? "pause.fill" : "play.fill") {
            if isHere { model.player.toggle() } else { model.preview(track, at: model.cueTime(track)) }
        }.labelStyle(.iconOnly).controlSize(.large).help(plays ? "Pause (Space)" : "Play from here (Space)")
    }
}

/// Reads the time by itself, so the pads are not drawn again while the song plays.
private struct CueClock: View {
    @Environment(AppModel.self) private var model
    let track: Track

    var body: some View {
        let time = Int(model.cueTime(track))
        Text(StatusText.duration(time)).font(.cardTitle).monospacedDigit()
            .accessibilityLabel("Time").accessibilityValue(StatusText.duration(time))
    }
}

/// Eight bars around the moment you hear, which stays in the middle.
private struct CloseUp: View {
    @Environment(AppModel.self) private var model
    let track: Track
    let wave: Envelope?
    let cues: [HotCue]
    @State private var dragStart: Double?
    @State private var pointer: CGPoint?

    var body: some View {
        let beat = wave?.structure?.beat ?? 60 / (track.bpmValue ?? 120), span = beat * 32
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .topLeading) {
                Strip(track: track, wave: wave, cues: cues, span: span, width: width)
                Capsule().fill(.primary).frame(width: 2).padding(.top, 20).offset(x: width / 2 - 1) // grid: ok the playhead is in the middle
                if let pointer { Under(track: track, place: pointer, span: span, size: proxy.size) }
            }
            .frame(width: width, height: proxy.size.height, alignment: .topLeading).clipped()
            .contentShape(.rect).pointerPlace($pointer)
            .gesture(DragGesture(minimumDistance: 2).onChanged { drag in
                pointer = drag.location
                let start = dragStart ?? model.cueTime(track)
                dragStart = start
                model.goTo(start - drag.translation.width / max(1, width) * span, in: track)
            }.onEnded { _ in dragStart = nil })
        }
        .frame(height: 112).background(Light.well).clipShape(.rect(cornerRadius: Space.sm))
        .help("The song up close. Drag it to find the exact place")
        .accessibilityElement().accessibilityLabel("Waveform up close")
        .accessibilityAdjustableAction { model.goTo(model.cueTime(track) + ($0 == .increment ? beat : -beat), in: track) }
    }

    /// The song slides under the pointer, so this reads the time by itself. Nothing shows before the start and after the end.
    private struct Under: View {
        @Environment(AppModel.self) private var model
        let track: Track
        let place: CGPoint
        let span: Double
        let size: CGSize

        var body: some View {
            let time = model.cueTime(track) + Double(place.x / max(1, size.width) - 0.5) * span
            if time >= 0, time <= Double(track.durationSeconds) { PointerTime(text: StatusText.exact(time), place: place, size: size) }
        }
    }
}

/// A drawing of three windows' width that slides with the time. It is made again only when the song leaves its middle part.
private struct Strip: View {
    @Environment(AppModel.self) private var model
    let track: Track
    let wave: Envelope?
    let cues: [HotCue]
    let span: Double
    let width: CGFloat

    var body: some View {
        let time = model.cueTime(track), page = Int((time / span).rounded(.down))
        Drawing(wave: wave, key: track.key, cues: cues, from: Double(page - 1) * span, length: span * 3, end: Double(track.durationSeconds))
            .equatable()
            .frame(width: width * 3)
            .offset(x: width / 2 - (time - Double(page - 1) * span) / span * width) // grid: ok the drawing follows the time
    }

    private struct Drawing: View, Equatable {
        let wave: Envelope?
        let key: CamelotKey?
        let cues: [HotCue]
        let from: Double
        let length: Double
        let end: Double

        static func == (a: Drawing, b: Drawing) -> Bool {
            a.from == b.from && a.length == b.length && a.cues == b.cues && a.key == b.key && a.end == b.end && a.wave?.peak == b.wave?.peak
        }

        var body: some View {
            Canvas { ctx, size in
                func x(_ time: Double) -> CGFloat { (time - from) / length * size.width }
                func time(_ x: CGFloat) -> Double { from + Double(x / size.width) * length }
                if let structure = wave?.structure, let first = structure.phrases.first {
                    let bar = structure.beat * 4
                    for n in Int(((from - first) / bar).rounded(.up))...Int(((from + length - first) / bar).rounded(.down)) {
                        let place = first + Double(n) * bar
                        guard place >= 0, place < end else { continue }
                        ctx.fill(Path(CGRect(x: x(place), y: 0, width: 1, height: size.height)), with: .color(.primary.opacity(n % 8 == 0 ? 0.4 : 0.14)))
                    }
                }
                let top: CGFloat = 20, middle = top + (size.height - top) / 2, step = length * 3 / Double(size.width)
                // The bars stand at the same moments in the next drawing, so nothing jumps.
                WaveDrawing.bands(ctx, from: x((from / step).rounded(.up) * step), to: size.width, middle: middle, reach: middle - top - 4, key: key) {
                    let now = time($0)
                    guard now >= 0, now < end, let wave else { return nil }
                    return wave.bar(at: now, length: step)
                }
                for cue in cues where cue.time > from - 1 && cue.time < from + length { WaveDrawing.flag(ctx, cue, at: x(cue.time), height: size.height, key: key) }
            }
        }
    }
}

/// The whole song with its cues. A click goes there, and a letter can be dragged.
private struct Overview: View {
    @Environment(AppModel.self) private var model
    let track: Track
    let wave: Envelope?
    let cues: [HotCue]
    /// The pad whose letter is dragged, or -1 while the drag moves the song.
    @State private var dragged: Int?
    @State private var pointer: CGPoint?

    var body: some View {
        let length = Double(max(1, track.durationSeconds)), key = track.key
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    let top: CGFloat = 20, middle = top + (size.height - top) / 2
                    WaveDrawing.bands(ctx, from: 0, to: size.width, middle: middle, reach: middle - top, key: key) {
                        WaveDrawing.bands(wave, at: Double($0 / size.width) * length, over: length * 3 / Double(size.width))
                    }
                    for cue in cues { WaveDrawing.flag(ctx, cue, at: cue.time / length * size.width, height: size.height, key: key) }
                }
                Here(track: track, length: length, width: width)
                if let pointer {
                    PointerTime(text: StatusText.duration(Int(min(max(0, pointer.x / width), 1) * length)), place: CGPoint(x: min(max(0, pointer.x), width - 1), y: pointer.y), size: proxy.size)
                }
            }
            .contentShape(.rect).pointerPlace($pointer)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                pointer = drag.location
                let hit = cues.min { abs($0.time / length * width - drag.startLocation.x) < abs($1.time / length * width - drag.startLocation.x) }
                    .flatMap { drag.startLocation.y < 22 && abs($0.time / length * width - drag.startLocation.x) < 12 ? $0.pad : nil }
                let pad = dragged ?? hit ?? -1
                dragged = pad
                let time = drag.location.x / width * length
                if pad < 0 { model.goTo(time, in: track) }
                else if abs(drag.translation.width) > 2 { model.moveCue(pad, in: track, to: time, saves: false) }
            }.onEnded { drag in
                if let pad = dragged, pad >= 0, let cue = track.cues[pad] {
                    model.cuePad = pad
                    model.goTo(cue.time, in: track)
                    model.saveChanges()
                }
                dragged = nil
            })
        }
        .frame(height: 60)
        .help("Click to go there. Drag a letter to move its cue")
        .accessibilityElement().accessibilityLabel("Seek in \(track.title)")
        .accessibilityAdjustableAction { model.goTo(model.cueTime(track) + ($0 == .increment ? 5 : -5), in: track) }
    }

    private struct Here: View {
        @Environment(AppModel.self) private var model
        let track: Track
        let length: Double
        let width: CGFloat

        var body: some View {
            Capsule().fill(.primary).frame(width: 2).padding(.top, 20)
                .offset(x: min(1, model.cueTime(track) / length) * width - 1) // grid: ok the playhead follows the time
                .allowsHitTesting(false)
        }
    }
}

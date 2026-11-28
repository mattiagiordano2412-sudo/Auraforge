import SwiftUI
import UIKit
import ImageIO

struct ForgeWorkoutState: Decodable, Equatable {
    enum Phase: String, Decodable { case active, rest, done }

    struct Countdown: Decodable, Equatable {
        let end: Double
        let paused: Bool
        let seconds: Int
        let total: Int

        func remaining(at date: Date) -> Int {
            if end <= 0 || paused { return seconds }
            return Int(max(0, min(86_400, ceil(end / 1_000 - date.timeIntervalSince1970))))
        }
    }

    struct Next: Decodable, Equatable {
        let name: String
        let setIndex: Int
        let setCount: Int
        let asset: String?
    }

    struct Summary: Decodable, Equatable {
        struct Group: Decodable, Equatable { let name: String; let points: Int }
        struct Logged: Decodable, Equatable { let name: String; let count: Int; let details: String }
        let minutes: Int
        let calories: Int?
        let sets: Int
        let records: [String]
        let groups: [Group]
        let logged: [Logged]
        let message: String
        let busy: Bool
    }

    let token: String
    let phase: Phase
    let routine: String
    let exercise: String
    let subtitle: String
    let technique: String
    let asset: String?
    let exerciseIndex: Int
    let exerciseCount: Int
    let setIndex: Int
    let setCount: Int
    let reps: Int
    let weight: Double
    let restSeconds: Int
    let timed: Bool
    let cardio: Bool
    let started: Bool
    let countdown: Countdown
    let next: Next?
    let hint: Double?
    let logged: Int
    let summary: Summary?
}

struct ForgeActiveWorkout: View {
    let state: ForgeWorkoutState
    var store: ForgeSurfaceStore
    @State private var commandPending = false
    @State private var editor: Editor?
    @State private var exit = false
    @State private var correction = ""
    @State private var weightText = ""
    @FocusState private var editingCorrection: Bool

    private enum Editor: String, Identifiable {
        case weight, rest
        var id: String { rawValue }
    }

    private var disabled: Bool { commandPending || state.summary?.busy == true }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 9)
                .padding(.bottom, 14)
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Color.clear.frame(height: 0).id("workout-top")
                        switch state.phase {
                        case .active: if state.cardio { cardio } else { strength }
                        case .rest: recovery
                        case .done: if let summary = state.summary { recap(summary) }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                    .frame(maxWidth: 540)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: state.phase) { _ in
                    editingCorrection = false
                    scroll.scrollTo("workout-top", anchor: .top)
                }
                .onChange(of: state.exerciseIndex) { _ in scroll.scrollTo("workout-top", anchor: .top) }
            }
            if !editingCorrection {
                footer
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(Color.forgeInk)
            }
        }
        .disabled(disabled)
        .sheet(item: $editor) { current in editorSheet(current) }
        .confirmationDialog("Sessione in corso", isPresented: $exit, titleVisibility: .visible) {
            if state.phase != .done {
                Button("Termina e vai al riepilogo") { run("finishEarly") }
            }
            Button("Esci senza salvare", role: .destructive) { run("discard") }
            Button("Continua", role: .cancel) {}
        } message: {
            Text("Serie registrate: \(state.logged)")
        }
        .accessibilityIdentifier("workout.session")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(state.routine).font(.subheadline).foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button {
                    exit = true
                } label: {
                    Label("Esci", systemImage: "xmark")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 11)
                        .frame(minHeight: 44)
                        .background(Color.forgeCard, in: Capsule())
                }
                .buttonStyle(ForgePress())
                .accessibilityIdentifier("workout.exit")
            }
            HStack(spacing: 6) {
                ForEach(1...max(1, state.exerciseCount), id: \.self) { index in
                    Capsule().fill(index <= state.exerciseIndex ? Color.forgeCoral : Color.forgeCard)
                        .frame(height: 4)
                }
            }
            .accessibilityLabel("Esercizio \(state.exerciseIndex) di \(state.exerciseCount)")
            .accessibilityIdentifier("workout.progress")
        }
    }

    private var strength: some View {
        VStack(alignment: .leading, spacing: 14) {
            title(state.exercise, caption: "Serie \(state.setIndex) di \(state.setCount)  ·  \(state.subtitle)",
                  id: "workout.strength")
            ForgeExerciseMedia(asset: state.asset, directory: store.directory)
            HStack(spacing: 12) {
                control("Diminuisci", symbol: "minus", id: "workout.decrement") { run("decrement") }
                VStack(spacing: 3) {
                    Text(state.reps.formatted()).font(.system(.largeTitle, design: .rounded, weight: .semibold))
                        .monospacedDigit().accessibilityIdentifier("workout.reps")
                    Text(state.timed ? "secondi" : "ripetizioni").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                control("Aumenta", symbol: "plus", id: "workout.increment") { run("increment") }
            }
            .padding(12)
            .workoutCard()
            HStack(spacing: 12) {
                metricButton("Carico", value: "\(format(state.weight)) kg", icon: "scalemass", id: "workout.weight") {
                    weightText = format(state.weight)
                    editor = .weight
                }
                metricButton("Recupero", value: "\(state.restSeconds) s", icon: "timer", id: "workout.rest-setting") {
                    editor = .rest
                }
            }
            if let hint = state.hint {
                Button { run("applyProgression") } label: {
                    Label("Prova \(format(hint)) kg", systemImage: "arrow.up.right")
                }
                .buttonStyle(.bordered)
            }
            DisclosureGroup("Tecnica") {
                Text(state.technique).font(.subheadline).foregroundStyle(.secondary).padding(.top, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.tint(Color.forgeCoral)
        }
    }

    private var cardio: some View {
        VStack(alignment: .leading, spacing: 15) {
            title(state.exercise, caption: state.subtitle, id: "workout.cardio")
            WorkoutClock(countdown: state.countdown, label: "Ritmo comodo", compact: true)
            ForgeExerciseMedia(asset: state.asset, directory: store.directory)
            Text(state.technique).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var recovery: some View {
        VStack(alignment: .leading, spacing: 17) {
            title("Recupero", caption: nil, id: "workout.rest")
            WorkoutClock(countdown: state.countdown,
                         label: state.countdown.paused ? "In pausa" : "Tempo rimasto")
            HStack(spacing: 9) {
                control("Togli 30 secondi", symbol: "minus", id: "workout.rest-less") { run("lessRest") }
                control(state.countdown.paused ? "Riprendi recupero" : "Metti in pausa",
                        symbol: state.countdown.paused ? "play.fill" : "pause.fill", id: "workout.rest-pause") {
                    run("pauseRest")
                }
                control("Aggiungi 30 secondi", symbol: "plus", id: "workout.rest-more") { run("moreRest") }
            }.frame(maxWidth: .infinity)
            if let next = state.next {
                HStack(spacing: 13) {
                    if let asset = next.asset, let image = store.asset("exercise/" + asset + ".png") {
                        Image(uiImage: image).resizable().scaledToFit().frame(width: 51, height: 51)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("PROSSIMA SERIE").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        Text(next.name).font(.headline)
                        Text("Serie \(next.setIndex) di \(next.setCount)").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                }.padding(14).workoutCard()
            }
        }
    }

    private func recap(_ summary: ForgeWorkoutState.Summary) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            title("Allenamento completato", caption: nil, id: "workout.recap")
            HStack(spacing: 8) {
                metric("Durata", "\(summary.minutes) min")
                metric("Serie", summary.sets.formatted()).accessibilityIdentifier("workout.recap.sets")
                if let calories = summary.calories { metric("Stima energia", "\(calories) kcal") }
            }
            if !summary.records.isEmpty {
                Label("Record personale · " + summary.records.joined(separator: ", "), systemImage: "medal.fill")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.forgeCoral)
            }
            if !summary.groups.isEmpty {
                Text("XP muscolari").font(.title3.weight(.semibold))
                VStack(spacing: 10) {
                    ForEach(summary.groups.indices, id: \.self) { index in
                        let group = summary.groups[index]
                        HStack {
                            Text(group.name)
                            Spacer()
                            Text("+\(group.points) XP").foregroundStyle(Color.forgeCoral).monospacedDigit()
                        }.font(.subheadline)
                    }
                }.padding(14).workoutCard()
            }
            Text("Esercizi svolti").font(.title3.weight(.semibold))
            ForEach(summary.logged.indices, id: \.self) { index in
                let row = summary.logged[index]
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(row.name).font(.headline)
                        Spacer()
                        Text("\(row.count) serie").foregroundStyle(.secondary)
                    }
                    Text(row.details).font(.subheadline).foregroundStyle(.secondary)
                }.padding(13).workoutCard()
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Correggi il riepilogo con il Trainer").font(.headline)
                TextField("Es. Ho fatto 10 ripetizioni nell’ultima serie", text: $correction, axis: .vertical)
                    .lineLimit(2...4)
                    .focused($editingCorrection)
                Button("Aggiorna riepilogo") {
                    editingCorrection = false
                    run("correction", value: correction)
                }
                .buttonStyle(.borderedProminent)
                .disabled(correction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if !summary.message.isEmpty {
                    Text(summary.message).font(.subheadline).accessibilityIdentifier("workout.message")
                }
            }.padding(14).workoutCard()
        }
    }

    @ViewBuilder private var footer: some View {
        switch state.phase {
        case .active:
            if state.cardio {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let finished = state.countdown.remaining(at: max(context.date, .now)) <= 0
                    HStack(spacing: 10) {
                        mainButton(finished ? "Timer terminato" : state.countdown.paused ? "Riprendi" : state.started ? "Pausa" : "Avvia timer",
                                   id: "workout.cardio-timer", filled: !state.started) { run("cardioToggle") }
                            .disabled(finished)
                        mainButton("Completa cardio", id: "workout.cardio-done", filled: state.started) { run("cardioDone") }
                            .disabled(!state.started)
                    }
                }
            } else {
                mainButton("Completa serie", id: "workout.complete") { run("doneSet") }
            }
        case .rest:
            mainButton("Salta recupero", id: "workout.rest-skip") { run("skipRest") }
        case .done:
            mainButton(state.summary?.busy == true ? "Attendi…" : "Salva allenamento", id: "workout.save") { run("save") }
        }
    }

    private func editorSheet(_ kind: Editor) -> some View {
        NavigationStack {
            Form {
                switch kind {
                case .weight:
                    TextField("Chilogrammi", text: $weightText).keyboardType(.decimalPad)
                        .accessibilityIdentifier("workout.weight-input")
                    Button("Salva carico") {
                        guard let weight = parsedWeight else { return }
                        editor = nil
                        run("weight", value: weight)
                    }.disabled(parsedWeight == nil).accessibilityIdentifier("workout.weight-save")
                case .rest:
                    ForEach([0,30,45,60,90,120,180,300], id: \.self) { seconds in
                        Button {
                            editor = nil
                            run("recovery", value: seconds)
                        } label: {
                            HStack {
                                Text(seconds == 0 ? "Nessun recupero" : "\(seconds) secondi")
                                Spacer()
                                if state.restSeconds == seconds { Image(systemName: "checkmark") }
                            }
                        }.accessibilityIdentifier("workout.rest-choice.\(seconds)")
                    }
                }
            }
            .navigationTitle(kind == .weight ? "Carico" : "Recupero")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { editor = nil } } }
        }
        .presentationDetents(kind == .weight ? [.medium] : [.medium, .large])
        .tint(Color.forgeCoral)
    }

    private var parsedWeight: Double? {
        let text = weightText.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(text), value.isFinite, (0...500).contains(value) else { return nil }
        return value
    }

    private func run(_ command: String, value: Any = 0) {
        guard !disabled else { return }
        commandPending = true
        Task { @MainActor in
            _ = await store.workoutCommand?(command, state.token, value)
            commandPending = false
        }
    }

    private func title(_ name: String, caption: String?, id: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(name).font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(id)
            if let caption { Text(caption).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func control(_ label: String, symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 52, height: 48)
                .background(Color.forgeCard, in: RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(ForgePress())
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private func metricButton(_ label: String, value: String, icon: String, id: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Label(label, systemImage: icon).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.headline).monospacedDigit()
            }.frame(maxWidth: .infinity, alignment: .leading).padding(13).workoutCard()
        }
        .buttonStyle(ForgePress())
        .accessibilityIdentifier(id)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12).workoutCard()
            .accessibilityElement(children: .combine)
    }

    private func mainButton(_ label: String, id: String, filled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.headline).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(filled ? Color.forgeInk : Color.forgePaper)
                .background(filled ? Color.forgeCoral : Color.forgeCard, in: RoundedRectangle(cornerRadius: 15))
        }
        .buttonStyle(ForgePress())
        .accessibilityIdentifier(id)
    }

    private func format(_ weight: Double) -> String {
        weight.formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
    }
}

private extension View {
    func workoutCard() -> some View {
        background(Color.forgeCard, in: RoundedRectangle(cornerRadius: 17))
    }
}

private struct WorkoutClock: View {
    let countdown: ForgeWorkoutState.Countdown
    let label: String
    var compact = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let seconds = countdown.remaining(at: max(context.date, .now))
            let progress = Double(seconds) / Double(max(1, countdown.total))
            ZStack {
                if !compact {
                    Circle().stroke(Color.forgeCard, lineWidth: 10)
                    Circle().trim(from: 0, to: CGFloat(max(0, min(1, progress))))
                        .stroke(Color.forgeCoral, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                VStack(spacing: 4) {
                    Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
                        .font(.system(size: compact ? 43 : 52, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .accessibilityLabel("\(seconds / 60) minuti, \(seconds % 60) secondi")
                        .accessibilityIdentifier("workout.countdown")
                    Text(label).font(.caption).foregroundStyle(.secondary)
                }.padding(15)
            }
            .frame(width: compact ? nil : 180, height: compact ? 92 : 180)
            .frame(maxWidth: .infinity)
            .background(compact ? Color.forgeCard : .clear, in: RoundedRectangle(cornerRadius: 17))
        }
    }
}

struct ForgeGIFClip {
    let frames: [UIImage]
    let times: [Double]
    let duration: Double
    let name: String

    static func load(_ url: URL, name: String, crop: CGRect? = nil) -> Self? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard (2...120).contains(count) else { return nil }

        var frames: [UIImage] = []
        var times: [Double] = []
        var elapsed = 0.0
        let options = [kCGImageSourceShouldCache: true, kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        for i in 0..<count {
            guard let original = CGImageSourceCreateImageAtIndex(source, i, options) else { continue }
            let frame: CGImage
            if let crop, original.width == 384, original.height == 384 {
                frame = original.cropping(to: crop) ?? original
            } else {
                frame = original
            }
            let properties = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let raw = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? NSNumber)?.doubleValue ??
                (gif?[kCGImagePropertyGIFDelayTime] as? NSNumber)?.doubleValue ?? 0.10
            frames.append(UIImage(cgImage: frame))
            elapsed += raw < 0.025 ? 0.10 : min(0.30, raw)
            times.append(elapsed)
        }
        guard frames.count > 1, elapsed > 0 else { return nil }
        return Self(frames: frames, times: times, duration: elapsed, name: name)
    }

    func frame(at time: TimeInterval) -> UIImage {
        let current = max(0, time).truncatingRemainder(dividingBy: duration)
        return frames[times.firstIndex(where: { $0 > current }) ?? frames.count - 1]
    }
}

private struct ForgeExerciseMedia: View {
    let asset: String?
    let directory: URL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var clip: ForgeGIFClip?
    @State private var start: Date = .now

    var body: some View {
        Group {
            if let asset {
                let url = directory.appendingPathComponent("exercise/" + asset + ".png")
                if let clip, clip.name == asset, !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1 / 24, paused: scenePhase != .active)) { context in
                        Image(uiImage: clip.frame(at: context.date.timeIntervalSince(start)))
                            .resizable().scaledToFit()
                    }
                } else if let poster = UIImage(contentsOfFile: url.path) {
                    Image(uiImage: poster).resizable().scaledToFit()
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: asset == nil ? 0 : 164)
        .background(asset == nil ? Color.clear : Color.forgeCard, in: RoundedRectangle(cornerRadius: 17))
        .accessibilityHidden(true)
        .task(id: reduceMotion ? nil : asset) {
            clip = nil
            guard let asset, !reduceMotion else { return }
            let file = directory.appendingPathComponent("exercise/" + asset + ".gif")
            let loaded = await Task.detached(priority: .utility) { ForgeGIFClip.load(file, name: asset) }.value
            guard !Task.isCancelled else { return }
            start = .now
            clip = loaded
        }
    }
}

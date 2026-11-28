import SwiftUI
import UIKit

struct ForgeSurfaceState: Decodable, Equatable {
    struct Macro: Decodable, Equatable { let label: String; let value: Int }
    struct Meal: Decodable, Equatable, Identifiable {
        let id: String; let index: Int; let name: String; let time: String; let photo: Bool; let kcal: Int
    }
    struct Exercise: Decodable, Equatable, Identifiable {
        let index: Int; let name: String; let details: String
        var id: Int { index }
    }
    struct Day: Decodable, Equatable, Identifiable {
        let day: Int; let label: String; let workout: Bool; let selected: Bool
        var id: Int { day }
    }
    struct Event: Decodable, Equatable, Identifiable { let id: String; let label: String; let detail: String; let date: String }
    struct Link: Decodable, Equatable { let label: String; let action: String; let id: String }
    struct Shortcut: Decodable, Equatable, Identifiable {
        let label: String; let action: String; let target: String; let art: String
        var id: String { art }
    }
    struct Message: Decodable, Equatable, Identifiable {
        let id: String; let text: String; let coach: Bool; let pending: Bool
    }
    struct Rank: Decodable, Equatable, Identifiable {
        let name: String; let xp: Int; let rank: Int; let title: String; let color: String; let start: Int; let goal: Int?
        let history: [Event]
        var id: String { name }
    }
    struct Mission: Decodable, Equatable, Identifiable {
        let id: String; let title: String; let current: Int; let target: Int; let xp: Int; let group: String; let claimed: Bool
    }

    let training: ForgeWorkoutState?
    let route: String
    let visible: Bool
    let date: String
    let steps: Int
    let stepGoal: Int
    let energy: Int
    let energyGoal: Int
    let macros: [Macro]
    let meals: [Meal]
    let workoutDone: Bool
    let workoutName: String
    let dayName: String
    let duration: String
    let hasPlan: Bool
    let exercises: [Exercise]
    let days: [Day]
    let studyMinutes: Int
    let grade: String
    let gradeCount: Int
    let schoolTasks: [Event]
    let mission: Link
    let missions: [Mission]
    let level: Int
    let xp: Int
    let studyXP: Int
    let studyRank: String
    let ranks: [Rank]
    let recentWorkouts: [Event]
    let shortcuts: [Shortcut]
    let coachPending: Bool
    let coachReply: String
    let coachUntil: Double
    let coachDraft: String
    let coachEvent: String
    let coachEventUntil: Double
    let chat: [Message]
    let glass: Bool
    let intensity: Double
    let motion: String
    let haptics: Bool
    let sound: Bool
    let checkIn: Bool
    let adminOverride: Bool
    let young: Bool
}

@MainActor final class ForgeSurfaceStore: ObservableObject {
    @Published var state: ForgeSurfaceState?
    @Published var glassPreference: Bool?
    var setGlassPreference: ((Bool) -> Void)?
    var workoutCommand: ((String, String, Any) async -> Bool)?
    let directory: URL
    var dispatch: ((String, String, Int, Bool) -> Void)?
    var settings: ((String, Any) -> Void)?
    var refresh: (() async -> Void)?
    var send: ((String) async -> Bool)?
    var loadPhoto: ((String) async -> UIImage?)?
    private var assets: [String: UIImage] = [:]

    init(directory: URL) { self.directory = directory }

    func perform(_ action: String, _ id: String = "", index: Int = 0, detail: Bool = false) {
        dispatch?(action, id, index, detail)
    }

    func asset(_ relative: String) -> UIImage? {
        if let cached = assets[relative] { return cached }
        guard let image = UIImage(contentsOfFile: directory.appendingPathComponent(relative).path) else { return nil }
        assets[relative] = image
        return image
    }
}

extension Color {
    static let forgeInk = Color(red: 0.048, green: 0.046, blue: 0.058)
    static let forgeCard = Color(red: 0.095, green: 0.088, blue: 0.112)
    static let forgeCoral = Color(red: 1, green: 0.33, blue: 0.39)
    static let forgePaper = Color(red: 1, green: 0.97, blue: 0.96)

    init(forgeHex hex: String) {
        let code = UInt32(hex.dropFirst(), radix: 16) ?? 0xff5563
        self.init(red: Double(code >> 16) / 255, green: Double((code >> 8) & 255) / 255, blue: Double(code & 255) / 255)
    }
}

struct ForgePress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.84 : 1)
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.96 : 1)
            .animation(reduceMotion ? .easeOut(duration: 0.13) : .spring(response: 0.32, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

struct ForgeNativeSurface: View {
    @ObservedObject var store: ForgeSurfaceStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var preferences = false
    @State private var draft = ""
    @State private var sending = false
    @State private var reaction = false
    @State private var anatomy = false
    @State private var showWeek = false
    @State private var route = "home"
    @State private var visibleRoutes = ["home"]
    @State private var transitioningFrom: String?
    @State private var forward = true
    @State private var switchTask: Task<Void, Never>?
    @FocusState private var chatFocused: Bool
    private let routes = ["cibo","allenamento","home","studio","trainer","missioni","progressi"]

    var body: some View {
        GeometryReader { bounds in
            ZStack {
                Color.forgeInk.ignoresSafeArea()
                if let state = store.state {
                    let training = state.visible ? state.training : nil
                    ForEach(visibleRoutes, id: \.self) { key in
                        let active = key == route && training == nil
                        // Retain each visited scroll view when changing tabs.
                        page(key, state: state, width: bounds.size.width)
                            .opacity(active ? 1 : 0)
                            .offset(x: reduceMotion || active ? 0 : (key == transitioningFrom ? (forward ? -22 : 22) : 0))
                            .allowsHitTesting(active)
                            .accessibilityHidden(!active)
                            .zIndex(active ? 1 : 0)
                    }
                    if let training {
                        ForgeActiveWorkout(state: training, store: store)
                            .zIndex(2)
                    }
                }
            }
        }
        .foregroundStyle(Color.forgePaper)
        .preferredColorScheme(.dark)
        .onChange(of: store.state?.route) { key in
            guard let key, routes.contains(key), key != route else { return }
            forward = (routes.firstIndex(of: key) ?? 0) >= (routes.firstIndex(of: route) ?? 0)
            transitioningFrom = route
            chatFocused = false
            if !visibleRoutes.contains(key) { visibleRoutes.append(key) }
            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.36, dampingFraction: 0.84)) { route = key }
            switchTask?.cancel()
            switchTask = Task {
                try? await Task.sleep(nanoseconds: 500_000_000)
                if !Task.isCancelled { transitioningFrom = nil }
            }
        }
        .onChange(of: store.state?.coachDraft) { value in
            if draft.isEmpty, let value, !value.isEmpty { draft = value }
        }
        .sheet(isPresented: $preferences) {
            ForgeAppearanceSheet(store: store) {
                preferences = false
                store.perform("settings")
            }
        }
        .sheet(isPresented: $anatomy) {
            if let state = store.state { ForgeMuscleRanked(store: store, ranks: state.ranks) }
        }
    }

    private func page(_ key: String, state: ForgeSurfaceState, width: CGFloat) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                heading(title(key), date: state.date, settings: key == "home")
                switch key {
                case "cibo": food(state)
                case "allenamento": gym(state)
                case "studio": study(state)
                case "trainer": trainer(state)
                case "missioni": missions(state)
                case "progressi": progress(state)
                default: home(state, width: width)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 96)
            .frame(maxWidth: 590)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await store.refresh?() }
        .accessibilityIdentifier("surface." + key)
    }

    private func title(_ key: String) -> String {
        ["cibo":"Cibo","allenamento":"Palestra","studio":"Studio","trainer":"Trainer",
         "missioni":"Missioni","progressi":"Progressione"][key] ?? "AuraForge"
    }

    private func heading(_ title: String, date: String, settings: Bool) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(date.prefix(1).uppercased() + String(date.dropFirst())).font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(title).font(.system(.largeTitle, design: .default, weight: .semibold))
                    .tracking(-1.2).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("heading." + title)
            }
            Spacer(minLength: 0)
            if settings {
                Button { preferences = true } label: {
                    Image(systemName: "gearshape").font(.title3.weight(.medium))
                        .frame(width: 48, height: 48)
                        .background(Color.forgeCard, in: Circle())
                }
                .buttonStyle(ForgePress())
                .accessibilityLabel("Impostazioni")
                .accessibilityIdentifier("surface.settings")
            }
        }
    }

    private func home(_ state: ForgeSurfaceState, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 30)
                    .fill(Color.forgeCard)
                RoundedRectangle(cornerRadius: 30)
                    .fill(RadialGradient(colors: [Color.forgeCoral.opacity(0.28), .clear],
                                         center: .init(x: 0.77, y: 0.54), startRadius: 4, endRadius: width * 0.56))
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Livello \(state.level)").font(.caption.weight(.semibold)).foregroundStyle(Color.forgeCoral)
                        animatedNumber(state.xp).font(.system(.largeTitle, design: .rounded, weight: .semibold))
                        Text("XP totali").font(.subheadline).foregroundStyle(.secondary)
                        Button { store.perform("tab", "progressi") } label: {
                            Label("Progressione", systemImage: "arrow.up.right")
                                .font(.footnote.weight(.semibold)).padding(.vertical, 9)
                        }
                        .buttonStyle(ForgePress())
                    }
                    .padding(.leading, 17)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    ForgeCoachView(directory: store.directory, preference: state.motion, behavior: state.workoutDone ? "done" : "idle",
                                   active: route == "home" && state.visible)
                        .frame(width: min(max(120, width * 0.53), 240), height: 216)
                        .contentShape(Rectangle())
                        .onTapGesture { store.perform("trainerOpen") }
                        .accessibilityAction { store.perform("trainerOpen") }
                }
                .padding(.trailing, 4).padding(.vertical, 7)
            }
            if state.adminOverride {
                row("Valori indicativi", "Obiettivo impostato manualmente", icon: "exclamationmark.circle.fill") { store.perform("adminNotice") }
            }
            HStack(spacing: 10) {
                metric("Passi", value: state.steps, unit: "", icon: "figure.walk", progress: Double(state.steps) / Double(max(1,state.stepGoal))) {
                    store.perform("openMission", "steps")
                }
                metric("Pasti", value: state.meals.count, unit: "", icon: "fork.knife") { store.perform("goFood") }
                metric("Studio", value: state.studyMinutes, unit: "min", icon: "book") { store.perform("tab", "studio") }
            }
            row("Registra un pasto", state.young ? "Diario di oggi" : "\(state.energy.formatted()) kcal registrate", icon: "plus.circle.fill") { store.perform("goFood") }
            row(state.workoutDone ? "Allenamento completato" : "Allenamento", state.workoutName, icon: state.workoutDone ? "checkmark.circle" : "dumbbell") {
                store.perform("homePriorityWorkout")
            }
            row(state.mission.label, "In agenda", icon: "calendar") { store.perform(state.mission.action, state.mission.id) }
            row("Missioni", "Oggi, settimanali e speciali", icon: "flag.checkered") { store.perform("tab", "missioni") }
            if state.checkIn { row("Check-in della domenica", icon: "checkmark.circle") { store.perform("weeklyCheck") } }
        }
    }

    private func food(_ state: ForgeSurfaceState) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            card {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    animatedNumber(state.energy).font(.system(.largeTitle, design: .rounded, weight: .semibold))
                    Text(state.energyGoal > 0 ? "/ \(state.energyGoal.formatted()) kcal" : "kcal registrate")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if state.energyGoal > 0 { bar(Double(state.energy) / Double(state.energyGoal)) }
                HStack(alignment: .top, spacing: 8) {
                    ForEach(state.macros, id: \.label) { macro in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(macro.label).font(.caption).foregroundStyle(.secondary)
                            Text("\(macro.value) g").font(.subheadline.weight(.semibold))
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            HStack(spacing: 10) {
                primary("Descrivi", icon: "text.alignleft") { store.perform("describe") }
                primary("Foto", icon: "camera") { store.perform("photo") }
            }
            Text("Diario di oggi").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if state.meals.isEmpty {
                Text("Nessun pasto registrato oggi.").foregroundStyle(.secondary)
            }
            ForEach(state.meals) { meal in
                Button { store.perform("editMeal", index: meal.index) } label: {
                    HStack(spacing: 12) {
                        if meal.photo { ForgeMealPhoto(id: meal.id, loader: store.loadPhoto) }
                        VStack(alignment: .leading, spacing: 5) {
                            Text(meal.name).font(.body.weight(.semibold))
                            if !meal.time.isEmpty { Text(meal.time).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Text("\(meal.kcal) kcal").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .padding(13).frame(minHeight: 58)
                    .background(Color.forgeCard, in: RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(ForgePress())
                .contextMenu { Button { store.perform("editMeal", index: meal.index) } label: { Label("Apri / modifica", systemImage: "pencil") } }
            }
            row("Diario completo", "Preferiti e storico", icon: "list.bullet") { store.perform("goFood", detail: true) }
            row("Piano nutrizionale", icon: "doc.text") { store.perform("professionalEdit") }
        }
    }

    private func gym(_ state: ForgeSurfaceState) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            card {
                Text(state.dayName).font(.subheadline.weight(.medium)).foregroundStyle(Color.forgeCoral)
                Text(state.workoutName.isEmpty ? (state.hasPlan ? "Giorno di recupero" : "La tua scheda") : state.workoutName).font(.title2.weight(.semibold))
                if !state.duration.isEmpty { Label(state.duration, systemImage: "clock").font(.subheadline).foregroundStyle(.secondary) }
                if state.workoutDone { Label("Allenamento registrato oggi", systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(.green) }
            }
            if !state.exercises.isEmpty {
                primary("Inizia allenamento", icon: "play.fill") { store.perform("startWorkout") }
                    .accessibilityIdentifier("workout.start")
                ForEach(state.exercises) { exercise in
                    row(exercise.name, exercise.details, icon: "dumbbell") { store.perform("exPreview", index: exercise.index) }
                }
                row("Modifica scheda", icon: "slider.horizontal.3") { store.perform("manualRoutine") }
            } else if state.hasPlan {
                primary("Aggiungi con Trainer", icon: "plus") { store.perform("gymRestCoach") }
            }
            if state.hasPlan {
                DisclosureGroup("Programma settimanale", isExpanded: $showWeek) {
                    VStack(spacing: 7) {
                        ForEach(state.days) { day in
                            row(day.label, day.workout ? "Allenamento" : "Recupero", icon: day.selected ? "largecircle.fill.circle" : "circle") {
                                store.perform("nativeGymDay", index: day.day)
                            }
                        }
                    }.padding(.top, 10)
                }.padding(14).background(Color.forgeCard, in: RoundedRectangle(cornerRadius: 18))
            }
            row(state.hasPlan ? "Gestisci programma" : "Configura scheda", icon: "calendar.badge.clock") {
                store.perform("goWorkout", detail: true)
            }
            row("Storico allenamenti", icon: "clock.arrow.circlepath") { store.perform("history") }
        }
    }

    private func study(_ state: ForgeSurfaceState) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                metric("Studio oggi", value: state.studyMinutes, unit: "min", icon: "book") { store.perform("lifeStudyView", "focus") }
                Button { store.perform("lifeStudyView", "grades") } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Image(systemName: "chart.bar.xaxis").foregroundStyle(Color.forgeCoral).padding(.bottom, 4)
                        Text(state.grade).font(.title2.monospacedDigit().weight(.semibold))
                        Text("Media · \(state.gradeCount) voti").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(13)
                    .background(Color.forgeCard, in: RoundedRectangle(cornerRadius: 18))
                }.buttonStyle(ForgePress())
            }
            Text("Prossimi impegni").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if state.schoolTasks.isEmpty {
                Text("L’agenda è libera.").foregroundStyle(.secondary)
            }
            ForEach(state.schoolTasks) { event in
                row(event.label, event.date + " · " + event.detail, icon: "calendar") {
                    store.perform("lifeSchoolDetail", event.id)
                }
            }
            row("Agenda", "Compiti e verifiche", icon: "calendar") { store.perform("lifeStudyView", "agenda") }
            row("Studio assistito", icon: "text.book.closed") { store.perform("lifeSchoolLearn") }
            row("Aiuto compiti", icon: "questionmark.bubble") { store.perform("lifeSchoolHelp", "explain") }
            row("Ripasso e flashcard", icon: "rectangle.on.rectangle") { store.perform("lifeStudyView", "main", detail: true) }
            row("Registro Axios", icon: "arrow.triangle.2.circlepath") { store.perform("lifeAxios") }
        }
    }

    private func trainer(_ state: ForgeSurfaceState) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                    ForgeCoachView(directory: store.directory, preference: state.motion,
                                   behavior: state.coachPending ? "working" : reaction ? "tapped" : "rest",
                                   active: route == "trainer" && state.visible)
                        .frame(width: 140, height: 168).onTapGesture {
                            reaction.toggle()
                        }
                    TimelineView(.periodic(from: .now, by: 1)) { timeline in
                        let now = timeline.date.timeIntervalSince1970 * 1_000
                        let reply = state.coachPending ? "Sto pensando…" : now < state.coachUntil ? state.coachReply : now < state.coachEventUntil ? state.coachEvent : ""
                        if !reply.isEmpty {
                            ScrollView {
                                Text(reply).font(.subheadline).lineSpacing(3)
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                            }
                            .frame(maxHeight: 138)
                            .background(Color.forgeCard, in: RoundedRectangle(cornerRadius: 18))
                            .accessibilityIdentifier("trainer.speech")
                        }
                    }
            }
            HStack(alignment: .top, spacing: 10) {
                ForEach(state.shortcuts) { item in
                    Button { store.perform(item.action, item.target) } label: {
                        VStack(spacing: 6) {
                            if let image = store.asset("lifeart/" + item.art + ".png") {
                                Image(uiImage: image).resizable().scaledToFit().frame(height: 54).accessibilityHidden(true)
                            }
                            Text(item.label).font(.footnote.weight(.semibold)).multilineTextAlignment(.center)
                        }.frame(maxWidth: .infinity, minHeight: 90)
                            .padding(.horizontal, 5).padding(.vertical, 7)
                            .background(Color.forgeCard, in: RoundedRectangle(cornerRadius: 20))
                    }
                    .buttonStyle(ForgePress()).accessibilityIdentifier("trainer.shortcut." + item.art)
                }
            }
            ForEach(state.chat.suffix(6)) { message in
                Text(message.pending ? "Elaborazione…" : message.text).font(.subheadline).lineSpacing(3)
                    .textSelection(.enabled)
                    .padding(12).frame(maxWidth: .infinity, alignment: message.coach ? .leading : .trailing)
                    .background(message.coach ? Color.forgeCard : Color.forgeCoral.opacity(0.18), in: RoundedRectangle(cornerRadius: 17))
            }
            HStack(spacing: 10) {
                if chatFocused {
                    Button { chatFocused = false } label: {
                        Image(systemName: "keyboard.chevron.compact.down").frame(width: 44, height: 44)
                    }.buttonStyle(ForgePress()).accessibilityLabel("Chiudi tastiera").accessibilityIdentifier("trainer.keyboard.dismiss")
                }
                TextField("Scrivi un messaggio…", text: $draft, axis: .vertical)
                    .lineLimit(1...4).submitLabel(.send).focused($chatFocused)
                    .onSubmit { sendMessage() }
                    .padding(12).background(Color.forgeCard, in: RoundedRectangle(cornerRadius: 16))
                    .accessibilityIdentifier("trainer.input")
                Button(action: sendMessage) {
                    Image(systemName: "arrow.up").font(.headline).frame(width: 46, height: 46)
                        .background(Color.forgeCoral, in: Circle()).foregroundStyle(Color.forgeInk)
                }.buttonStyle(ForgePress()).accessibilityLabel("Invia")
                    .disabled(state.coachPending || sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            HStack {
                Button { store.perform("coachHistory") } label: { Label("Conversazioni", systemImage: "clock.arrow.circlepath") }
                Spacer()
                Button { store.perform("trainerOpen", detail: true) } label: { Label("Allega foto", systemImage: "paperclip") }
            }.font(.footnote.weight(.medium)).buttonStyle(ForgePress())
        }
    }

    private func progress(_ state: ForgeSurfaceState) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            card {
                Text("Livello \(state.level)").font(.title.weight(.semibold))
                Text("\(state.xp.formatted()) XP totali").foregroundStyle(.secondary)
                bar(Double(state.xp % 100) / 100)
            }
            row("Muscle Ranked", "Progressione di tutti gli allenamenti", icon: "figure.strengthtraining.traditional") { anatomy = true }
            row("Study Ranked", "\(state.studyRank) · \(state.studyXP.formatted()) XP", icon: "book.closed") { store.perform("afpHub") }
            row("Achievement e skill tree", "Titoli, ricompense e personalizzazioni", icon: "trophy") { store.perform("afpHub") }
            row("Record personali", icon: "medal") { store.perform("fxOpen", "Records") }
            row("Foto e misurazioni", icon: "chart.xyaxis.line") { store.perform("tab", "progressi", detail: true) }
            if !state.recentWorkouts.isEmpty {
                Text("Ultimi allenamenti").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                ForEach(state.recentWorkouts) { workout in
                    row(workout.label, workout.date + (workout.detail.isEmpty ? "" : " · " + workout.detail), icon: "dumbbell") { store.perform("history") }
                }
            }
        }
    }

    private func missions(_ state: ForgeSurfaceState) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            ForEach(["Oggi","Questa settimana","Speciali"], id: \.self) { group in
                Text(group).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                ForEach(state.missions.filter { $0.group == group }) { mission in
                    card {
                        HStack {
                            Text(mission.title).font(.headline)
                            Spacer(minLength: 3)
                            Text("+\(mission.xp) XP").font(.subheadline.weight(.semibold)).foregroundStyle(Color.forgeCoral)
                        }
                        bar(Double(mission.current) / Double(max(1, mission.target)))
                        HStack {
                            Text("\(min(mission.current, mission.target)) / \(mission.target)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Spacer()
                            if mission.claimed { Label("Riscattata", systemImage: "checkmark").font(.caption).foregroundStyle(.green) }
                            else if mission.current >= mission.target {
                                Button("Riscatta") { store.perform("afpClaim", mission.id) }.buttonStyle(.bordered)
                            }
                        }
                    }
                }
            }
            row("Abitudini e disciplina", icon: "checklist") { store.perform("tab", "missioni", detail: true) }
            row("Missioni fitness", icon: "figure.walk") { store.perform("goMissions") }
        }
    }

    private func sendMessage() {
        let message = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty, !sending, store.state?.coachPending == false else { return }
        sending = true
        chatFocused = false
        Task {
            if await store.send?(message) == true, draft.trimmingCharacters(in: .whitespacesAndNewlines) == message { draft = "" }
            sending = false
        }
    }

    @ViewBuilder private func animatedNumber(_ value: Int) -> some View {
        if #available(iOS 17.0, *) {
            Text(value.formatted()).monospacedDigit()
                .contentTransition(.numericText(value: Double(value)))
                .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.85), value: value)
        } else { Text(value.formatted()).monospacedDigit() }
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 11, content: content)
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.forgeCard, in: RoundedRectangle(cornerRadius: 22))
    }

    private func metric(_ title: String, value: Int, unit: String, icon: String, progress: Double? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon).font(.subheadline.weight(.semibold)).foregroundStyle(Color.forgeCoral).accessibilityHidden(true)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    animatedNumber(value).font(.title3.weight(.semibold))
                    if !unit.isEmpty { Text(unit).font(.caption).foregroundStyle(.secondary) }
                }
                Text(title).font(.caption).foregroundStyle(.secondary)
                if let progress { bar(progress) }
                else { Color.clear.frame(height: 4).accessibilityHidden(true) }
            }.frame(maxWidth: .infinity, minHeight: 80, alignment: .topLeading)
              .padding(11).background(Color.forgeCard, in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(ForgePress())
    }

    private func bar(_ fraction: Double) -> some View {
        ProgressView(value: min(max(fraction, 0), 1)).tint(Color.forgeCoral)
            .animation(reduceMotion ? nil : .spring(response: 0.44, dampingFraction: 0.8), value: fraction)
    }

    private func primary(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(Color.forgeInk)
                .background(Color.forgeCoral, in: RoundedRectangle(cornerRadius: 17))
        }.buttonStyle(ForgePress())
    }

    private func row(_ title: String, _ detail: String = "", icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.body.weight(.medium)).foregroundStyle(Color.forgeCoral)
                    .frame(width: 38, height: 38).background(Color.forgeCoral.opacity(0.09), in: RoundedRectangle(cornerRadius: 11))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.body.weight(.medium))
                    if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
            }.padding(.horizontal, 12).padding(.vertical, 9)
                .background(Color.forgeCard, in: RoundedRectangle(cornerRadius: 16))
        }.buttonStyle(ForgePress())
    }
}

private struct ForgeAppearanceSheet: View {
    @ObservedObject var store: ForgeSurfaceStore
    @Environment(\.dismiss) private var dismiss
    let openAllSettings: () -> Void
    @State private var glass: Bool

    init(store: ForgeSurfaceStore, openAllSettings: @escaping () -> Void) {
        self.store = store
        self.openAllSettings = openAllSettings
        _glass = State(initialValue: store.glassPreference ?? store.state?.glass ?? true)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let state = store.state {
                    Section("Aspetto e interazioni") {
                        Toggle("Liquid Glass", isOn: $glass)
                            .accessibilityIdentifier("settings.glass")
                            .onChange(of: glass) { store.setGlassPreference?($0) }
                        if glass {
                            LabeledContent("Intensità del vetro") {
                                Slider(value: setting("premiumGlass", value: state.intensity), in: 0...100, step: 5)
                                    .accessibilityLabel("Intensità del vetro")
                            }
                        }
                        Picker("Animazione mascotte", selection: setting("coachMotion", value: state.motion)) {
                            Text("Automatica").tag("auto")
                            Text("Sempre animata").tag("always")
                            Text("Disattivata").tag("off")
                        }
                        Toggle("Feedback aptico", isOn: setting("vibration", value: state.haptics))
                        Toggle("Suoni di interazione", isOn: setting("sound", value: state.sound))
                    }
                    Section {
                        Button("Tutte le impostazioni", action: openAllSettings)
                    }
                }
            }
            .navigationTitle("Impostazioni").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { dismiss() }.accessibilityIdentifier("settings.done") } }
            .tint(Color.forgeCoral)
        }
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }

    private func setting<T>(_ key: String, value: T) -> Binding<T> {
        Binding(get: {
            guard let state = store.state else { return value }
            let fields: [String: Any] = ["premiumGlass":state.intensity,"coachMotion":state.motion,"vibration":state.haptics,"sound":state.sound]
            return fields[key] as? T ?? value
        }, set: { store.settings?(key, $0) })
    }

}

private struct ForgeMealPhoto: View {
    let id: String
    let loader: ((String) async -> UIImage?)?
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
            }
        }.task(id: id) { image = await loader?(id) }
    }
}

final class ForgeCoachContainer: UIView {
    let actor: ForgeCoachActor
    init(directory: URL) {
        actor = ForgeCoachActor(directory: directory.appendingPathComponent("gif"))
        super.init(frame: .zero)
        addSubview(actor)
    }
    required init?(coder: NSCoder) { nil }
    override func layoutSubviews() {
        super.layoutSubviews()
        actor.frame = bounds
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { actor.pause() } else { actor.resume() }
    }
}

private struct ForgeCoachView: UIViewRepresentable {
    let directory: URL
    let preference: String
    let behavior: String
    let active: Bool
    func makeUIView(context: Context) -> ForgeCoachContainer { ForgeCoachContainer(directory: directory) }
    func updateUIView(_ view: ForgeCoachContainer, context: Context) {
        if active { view.actor.updateNative(preference: preference, behavior: behavior) }
        else { view.actor.suspendNative() }
    }
    static func dismantleUIView(_ view: ForgeCoachContainer, coordinator: ()) { view.actor.hide() }
}

private struct ForgeMuscleRanked: View {
    @ObservedObject var store: ForgeSurfaceStore
    let ranks: [ForgeSurfaceState.Rank]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var back = false
    @State private var selected = "Petto"
    private let frontPoints: [(String, CGFloat, CGFloat)] = [
        ("Spalle",0.30,0.20),("Petto",0.58,0.226),("Bicipiti",0.75,0.29),
        ("Addominali",0.51,0.35),("Quadricipiti",0.41,0.52),("Polpacci",0.64,0.77)
    ]
    private let backPoints: [(String, CGFloat, CGFloat)] = [
        ("Spalle",0.32,0.20),("Schiena",0.50,0.285),("Tricipiti",0.72,0.29),
        ("Glutei",0.43,0.446),("Femorali",0.59,0.574),("Polpacci",0.39,0.75)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 15) {
                    Picker("Vista anatomica", selection: $back) {
                        Text("Fronte").tag(false)
                        Text("Retro").tag(true)
                    }.pickerStyle(.segmented)
                    let anatomy = back ? "anatomy-back" : "anatomy-front"
                    if let image = store.asset("native/" + anatomy + ".png") {
                        map(image)
                    }
                    if let muscle = ranks.first(where: { $0.name == selected }) {
                        details(muscle)
                        if !muscle.history.isEmpty {
                            VStack(alignment: .leading, spacing: 9) {
                                Text("Storico · " + muscle.name).font(.headline)
                                ForEach(muscle.history) { event in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(event.label).font(.subheadline)
                                            Text(event.date).font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text(event.detail).font(.caption.weight(.semibold)).foregroundStyle(Color.forgeCoral)
                                    }
                                }
                            }.padding(13).background(Color.forgeCard, in: RoundedRectangle(cornerRadius: 15))
                        }
                    }
                    VStack(spacing: 6) { ForEach(ranks) { rank in
                        Button { choose(rank.name) } label: {
                            HStack {
                                Circle().fill(Color(forgeHex: rank.color)).frame(width: 9, height: 9)
                                Text(rank.name).font(.subheadline.weight(.medium))
                                Spacer()
                                Text(rank.title + " · " + rank.xp.formatted() + " XP").font(.caption).foregroundStyle(.secondary)
                            }.padding(10).frame(minHeight: 44)
                                .background(selected == rank.name ? Color.forgeCoral.opacity(0.15) : Color.forgeCard, in: RoundedRectangle(cornerRadius: 10))
                        }.buttonStyle(ForgePress())
                    } }
                    Text("I rank descrivono la progressione in AuraForge.").font(.caption).foregroundStyle(.secondary)
                    Button("Apri storico muscolare") {
                        dismiss()
                        store.perform("muscleDetails")
                    }.buttonStyle(.bordered)
                }.padding(18)
            }.background(Color.forgeInk).navigationTitle("Muscle Ranked").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { dismiss() } } }
                .onChange(of: back) { isBack in
                    if !(isBack ? backPoints : frontPoints).contains(where: { $0.0 == selected }) {
                        selected = isBack ? "Schiena" : "Petto"
                    }
                }
        }.preferredColorScheme(.dark).tint(Color.forgeCoral)
    }

    private func map(_ image: UIImage) -> some View {
        Image(uiImage: image).resizable().scaledToFit().accessibilityHidden(true)
            .overlay {
                GeometryReader { rect in
                    ForEach(Array((back ? backPoints : frontPoints).enumerated()), id: \.offset) { _, point in
                        let color = ranks.first(where: { $0.name == point.0 }).map { Color(forgeHex: $0.color) } ?? .forgeCoral
                        Button { choose(point.0) } label: {
                            Circle().fill(color).frame(width: 14, height: 14)
                                .padding(5).background(Color.forgeInk.opacity(0.78), in: Circle())
                                .overlay(Circle().stroke(color, lineWidth: selected == point.0 ? 2 : 0))
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }.buttonStyle(ForgePress()).accessibilityLabel(point.0)
                            .position(x: rect.size.width * point.1, y: rect.size.height * point.2)
                    }
                }
            }.frame(width: 300 * image.size.width / image.size.height, height: 300)
            .frame(maxWidth: .infinity)
            .background(RadialGradient(colors: [Color.forgeCoral.opacity(0.18), Color.forgeCard],
                                      center: .center, startRadius: 6, endRadius: 150), in: RoundedRectangle(cornerRadius: 20))
    }

    private func details(_ muscle: ForgeSurfaceState.Rank) -> some View {
        HStack {
            if let art = store.asset("native/rank-\(muscle.rank).png") {
                Image(uiImage: art).resizable().scaledToFit().frame(width: 58, height: 58).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 7) {
                Text(muscle.name).font(.headline)
                Text(muscle.title + " · " + muscle.xp.formatted() + " XP").font(.subheadline).foregroundStyle(Color(forgeHex: muscle.color))
                if let goal = muscle.goal {
                    ProgressView(value: Double(max(0, muscle.xp - muscle.start)), total: Double(max(1, goal - muscle.start)))
                    Text("\(max(0, goal - muscle.xp).formatted()) XP al prossimo rank").font(.caption).foregroundStyle(.secondary)
                } else { Text("Rank massimo").font(.caption).foregroundStyle(.secondary) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(13).background(Color.forgeCard, in: RoundedRectangle(cornerRadius: 15))
    }

    private func choose(_ value: String) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.82)) { selected = value }
    }
}

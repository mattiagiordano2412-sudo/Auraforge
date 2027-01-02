import Foundation
import CryptoKit

#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
#endif

// Typed updates can recompose supported native UI, tune workflows and replace
// exercise media. They cannot execute code, change credentials or access records.
enum ForgeUpdateError: LocalizedError {
    case unconfigured, endpoint, transport, tooLarge, badSignature, invalid, stale, incompatible, corrupt
    var errorDescription: String? {
        switch self {
        case .unconfigured: return "Canale di aggiornamento non configurato."
        case .endpoint: return "Indirizzo del canale non valido. È richiesto HTTPS."
        case .transport: return "Canale non raggiungibile o risposta non valida."
        case .tooLarge: return "Pacchetto dati troppo grande."
        case .badSignature: return "Firma digitale non valida. Nessuna modifica applicata."
        case .invalid: return "Formato o contenuti del pacchetto non validi."
        case .stale: return "Versione precedente o già installata."
        case .incompatible: return "Serve una versione più recente dell’app (nuova IPA)."
        case .corrupt: return "Pacchetto locale non verificabile. Si usa il catalogo incluso."
        }
    }
}

struct ForgeUpdateConfig {
    let endpoint: URL?
    let publicKey: Curve25519.Signing.PublicKey?
    // The owner-controlled project's read-only public feed; no tokens in the app.
    // GitHub HTTPS/repository access controls authorize this narrowly typed channel.
    static let projectFeed = "https://raw.githubusercontent.com/mattiagiordano2412-sudo/Auraforge/ci/ios-b73/UpdateDocs/feed-v2.json"
    static func make(_ values: [String: Any]) throws -> Self {
        guard let encoded = values["AuraUpdatePublicKey"] as? String,
              let key = Data(base64Encoded: encoded), key.count == 32,
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: key)
        else { throw ForgeUpdateError.unconfigured }
        var endpoint: URL?
        if let location = values["AuraUpdateEndpoint"] as? String, !location.isEmpty {
            guard let c = URLComponents(string: location),
                  c.scheme?.lowercased() == "https",
                  let host = c.host, !host.isEmpty,
                  c.user == nil, c.password == nil, c.fragment == nil, c.query == nil,
                  let url = c.url else { throw ForgeUpdateError.endpoint }
            endpoint = url
        }
        return .init(endpoint: endpoint, publicKey: publicKey)
    }
    static func active() throws -> Self {
        // Only the signed app bundle or iOS managed app configuration establishes trust.
        // Never allow an imported or downloaded manifest to choose its own signing key.
        let managed = UserDefaults.standard.dictionary(forKey: "com.apple.configuration.managed") ?? [:]
        if managed["AuraUpdatePublicKey"] != nil || managed["AuraUpdateEndpoint"] != nil {
            return try make(managed)
        }
        let info = Bundle.main.infoDictionary ?? [:]
        if info["AuraUpdatePublicKey"] == nil, info["AuraUpdateProjectFeed"] as? String == projectFeed,
           let url = URL(string: projectFeed) {
            return .init(endpoint: url, publicKey: nil)
        }
        return try make(info)
    }
    static var appBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
    }
    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }
}

struct ForgeUpdateFood: Codable {
    let name: String
    let kcal, protein, carbs, fat: Double
    var key: String { Self.key(name) }
    static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "it_IT"))
    }
    var isValid: Bool {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned == name && !cleaned.isEmpty && cleaned.count <= 100
            && name.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
            && !name.lowercased().contains("gsk_")
            && kcal.isFinite && (0...1000).contains(kcal)
            && [protein, carbs, fat].allSatisfy { $0.isFinite && (0...100).contains($0) }
            && protein + carbs + fat <= 105
            && !(kcal == 0 && protein + carbs + fat > 0)
    }
    var food: Food { Food(name, kcal, protein, carbs, fat) }
}
struct ForgeUpdatePayload: Codable {
    let schema: Int
    let catalogVersion: Int
    let minimumAppBuild: Int
    let latestAppBuild: Int
    let foods: [ForgeUpdateFood]
    let releaseNotes: String
    var runtime: ForgeRuntimePolicy? = nil
    var media: [ForgeExerciseMedia]? = nil
    var features: ForgeFeaturePack? = nil
    var videos:[ForgeExerciseVideo]? = nil
    var policy: ForgeRuntimePolicy { runtime ?? .baseline }
    func validate() throws {
        guard (1...3).contains(schema), (schema >= 2 || (runtime == nil && media == nil)), (schema == 3 || (features == nil && videos == nil)), (1...1_000_000_000).contains(catalogVersion),
              (1...1_000_000_000).contains(minimumAppBuild),
              (minimumAppBuild...1_000_000_000).contains(latestAppBuild),
              foods.count <= 5000,
              releaseNotes.count <= 2000,
              releaseNotes.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters.contains($0) || $0 == "\n"
              }),
              foods.allSatisfy({ $0.isValid }) else { throw ForgeUpdateError.invalid }
        let incomingNames = Set(foods.map(\.key))
        guard incomingNames.count == foods.count, policy.valid, features?.valid ?? true else { throw ForgeUpdateError.invalid }
        if let videos=videos {
            guard videos.count<=24,Set(videos.map(\.asset)).count==videos.count,
                  Set(videos.map(\.asset)).isDisjoint(with:Set((media ?? []).map(\.asset))),
                  videos.allSatisfy({$0.valid}),
                  videos.reduce(0,{$0+$1.mp4.count})+(media ?? []).reduce(0,{$0+$1.gif.count})<=10_000_000
            else{throw ForgeUpdateError.invalid}
        }
        if let media = media {
            guard media.count <= 24, Set(media.map(\.asset)).count == media.count,
                  media.allSatisfy({ $0.valid }),
                  media.reduce(0, { $0 + $1.gif.count }) <= 10_000_000
            else { throw ForgeUpdateError.invalid }
        }
    }
    func validateAdditions() throws {
        guard Set(foods.map(\.key)).isDisjoint(with: Set(ForgeUpdateStore.baseFoodNames)) else {
            throw ForgeUpdateError.invalid
        }
    }
}
struct ForgeUpdateEnvelope: Codable {
    let payload: Data
    let signature: Data
}

// This envelope protects against accidental corruption, not an independent
// signature. It is accepted only from the bundle-pinned HTTPS project feed.
struct ForgeProjectEnvelope: Codable {
    let payload: Data
    let sha256: Data
}
struct ForgeUpdateStore {
    static let maxBytes = 18_000_000
    #if DEBUG
    private static let testFolder = "AuraForgeUpdate-Test-"+UUID().uuidString
    #endif
    static let baseFoodNames = foods.map { ForgeUpdateFood.key($0.name) }
    let folder: URL
    let key: Curve25519.Signing.PublicKey?
    let appBuild: Int
    // A single atomic file holds both the signed catalogue and its version.
    // Keep counters and content in the same commit, rather than separate preferences.
    var current: URL { folder.appendingPathComponent(key == nil ? "project-runtime-v2.json" : "catalogue-signed-v1.json") }
    static func standard(_ config: ForgeUpdateConfig) throws -> Self {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
        var folderName = "AuraForgeUpdates"
        #if DEBUG
        if ProcessInfo.processInfo.environment["FORGE_UI_TEST"] == "1" { folderName = testFolder }
        #endif
        return .init(folder: support.appendingPathComponent(folderName, isDirectory: true),
                     key: config.publicKey, appBuild: ForgeUpdateConfig.appBuild)
    }
    static func boundedRead(_ url: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var bytes = Data()
        while let chunk = try handle.read(upToCount: 65_536), !chunk.isEmpty {
            guard bytes.count <= maxBytes - chunk.count else { throw ForgeUpdateError.tooLarge }
            bytes.append(chunk)
        }
        return bytes
    }
    func verify(_ bytes: Data) throws -> ForgeUpdatePayload {
        guard bytes.count <= Self.maxBytes else { throw ForgeUpdateError.tooLarge }
        let raw: Data
        if let key = key {
            let envelope = try JSONDecoder().decode(ForgeUpdateEnvelope.self, from: bytes)
            guard envelope.payload.count <= Self.maxBytes, envelope.signature.count == 64,
                  key.isValidSignature(envelope.signature, for: envelope.payload) else {
                throw ForgeUpdateError.badSignature
            }
            raw = envelope.payload
        } else {
            let envelope = try JSONDecoder().decode(ForgeProjectEnvelope.self, from: bytes)
            guard envelope.payload.count <= Self.maxBytes, envelope.sha256.count == 32,
                  Data(SHA256.hash(data: envelope.payload)) == envelope.sha256 else {
                throw ForgeUpdateError.corrupt
            }
            raw = envelope.payload
        }
        let payload = try JSONDecoder().decode(ForgeUpdatePayload.self, from: raw)
        if payload.schema >= 2 {
            guard let object = try JSONSerialization.jsonObject(with: raw) as? [String:Any],
                  Set(object.keys).isSubset(of: ["schema","catalogVersion","minimumAppBuild","latestAppBuild","foods","releaseNotes","runtime","media","features","videos"]) else { throw ForgeUpdateError.invalid }
            if let runtime = object["runtime"] as? [String:Any] {
                let allowed = Set(["homeOrder","mealOrder","moneyOrder","navOrder","headerSize","headingSize","calorieSize","ringSize","spacing","homeSpacing","cardRadius","cardPadding","buttonHeight","workoutTitleSize","demoHeight","showPreviousSet","autoAdvance","weightStep","restExtension","recipeServings","recipeStyle","photoAction","addAction","techniqueAction","alternativeAction","recipeAction"])
                guard Set(runtime.keys) == allowed else { throw ForgeUpdateError.invalid }
            }
        }
        try payload.validate()
        return payload
    }
    func installed() throws -> ForgeUpdatePayload? {
        guard FileManager.default.fileExists(atPath: current.path) else { return nil }
        do {
            // An IPA upgrade never weakens integrity checks. An unsupported
            // previously installed catalogue falls back to the bundled catalogue.
            let payload = try verify(Self.boundedRead(current))
            guard payload.minimumAppBuild <= appBuild else { throw ForgeUpdateError.incompatible }
            return payload
        } catch { throw ForgeUpdateError.corrupt }
    }
    func additions() throws -> [Food] {
        guard let pack = try installed() else { return [] }
        guard pack.minimumAppBuild <= appBuild else { throw ForgeUpdateError.incompatible }
        // A subsequent native IPA may incorporate a previously added food; the
        // new built-in entry always wins, without resetting the replay guard.
        let builtIn = Set(Self.baseFoodNames)
        return pack.foods.filter { !builtIn.contains($0.key) }.map(\.food)
    }
    func install(_ bytes: Data, fromProjectFeed: Bool = false) throws {
        guard key != nil || fromProjectFeed else { throw ForgeUpdateError.badSignature }
        let payload = try verify(bytes)
        try payload.validateAdditions()
        guard payload.minimumAppBuild <= appBuild else { throw ForgeUpdateError.incompatible }
        let installedVersion = try installed()?.catalogVersion ?? 0
        guard payload.catalogVersion > installedVersion else { throw ForgeUpdateError.stale }
        // Verify before writing, and replace atomically. Failed validation or a write
        // error leaves the previous valid catalogue untouched; user diary is separate.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #if os(iOS)
        try bytes.write(to: current, options: [.atomic, .completeFileProtection])
        #else
        try bytes.write(to: current, options: [.atomic])
        #endif
    }
}

private final class ForgeInstalledCache {
    static let shared = ForgeInstalledCache()
    private let lock = NSLock()
    private var loaded = false
    private var payload: ForgeUpdatePayload?
    func read(refresh: Bool = false) -> ForgeUpdatePayload? {
        lock.lock(); defer { lock.unlock() }
        if !loaded || refresh {
            loaded = true
            if let config = try? ForgeUpdateConfig.active(), let store = try? ForgeUpdateStore.standard(config) {
                payload = try? store.installed()
            } else { payload = nil }
        }
        return payload
    }
}
func forgeInstalledUpdate(refresh: Bool = false) -> ForgeUpdatePayload? {
    ForgeInstalledCache.shared.read(refresh: refresh)
}
func forgeFoods() -> [Food] {
    let builtIn = Set(ForgeUpdateStore.baseFoodNames)
    return foods + (forgeInstalledUpdate()?.foods.filter { !builtIn.contains($0.key) }.map(\.food) ?? [])
}

#if os(iOS)
// Explicitly refuse redirects. HTTPS requests have no cookies, credentials,
// identifiers, health records or diary information attached.
private final class ForgeUpdateNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
enum ForgeUpdateNetwork {
    static func fetch(_ url: URL) async throws -> Data {
        let options = URLSessionConfiguration.ephemeral
        options.timeoutIntervalForRequest = 20
        options.timeoutIntervalForResource = 35
        options.httpShouldSetCookies = false
        options.httpCookieStorage = nil
        options.urlCredentialStorage = nil
        options.urlCache = nil
        let session = URLSession(configuration: options, delegate: ForgeUpdateNoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (source, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              response.url == url else { throw ForgeUpdateError.transport }
        guard response.expectedContentLength < 0 ||
                response.expectedContentLength <= Int64(ForgeUpdateStore.maxBytes) else {
            throw ForgeUpdateError.tooLarge
        }
        var bytes = Data()
        for try await byte in source {
            guard bytes.count < ForgeUpdateStore.maxBytes else { throw ForgeUpdateError.tooLarge }
            bytes.append(byte)
        }
        return bytes
    }
}

@MainActor struct ForgeUpdateScreen: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appStore: ForgeStore
    @State private var status = "Pronto per verificare gli aggiornamenti."
    @State private var installedVersion = 0
    @State private var candidate: ForgeUpdatePayload? = nil
    @State private var candidateBytes: Data? = nil
    @State private var checking = false
    @State private var confirm = false
    @State private var importFile = false
    @State private var online = false
    @State private var signedImportAvailable = false
    @State private var projectCandidate = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Label("Aggiornamenti", systemImage: "arrow.triangle.2.circlepath")
                        .font(.system(size: 28, weight: .bold))
                    VStack(alignment: .leading, spacing: 8) {
                        Text("App \(ForgeUpdateConfig.appVersion) · B\(ForgeUpdateConfig.appBuild)")
                            .font(.system(size: 20, weight: .semibold))
                        Text(installedVersion == 0 ? "Contenuti inclusi" : "Update v\(installedVersion)")
                            .foregroundColor(subtle)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16).background(panel, in: RoundedRectangle(cornerRadius: 16))
                    if checking { ProgressView("Verifica in corso…") }
                    Text(status).foregroundColor(subtle).accessibilityIdentifier("updates.status")
                    Button { Task { await check() } } label: {
                        Label("Controlla aggiornamenti", systemImage: "arrow.clockwise")
                    }.buttonStyle(ForgeButtonStyle(primary: true)).disabled(!online || checking)
                    if signedImportAvailable {
                        Button { importFile = true } label: {
                            Label("Importa pacchetto firmato", systemImage: "doc.badge.plus")
                        }.buttonStyle(ForgeButtonStyle()).disabled(checking)
                    }
                    if let pack = candidate {
                        Divider().overlay(rule)
                        Text("Update v\(pack.catalogVersion)").font(.title2.bold())
                        Text(projectCandidate ? "Canale GitHub del progetto (HTTPS)" : "Firma digitale verificata")
                            .accessibilityIdentifier("updates.provenance")
                        Text("\(pack.foods.count) alimenti · \((pack.media?.count ?? 0)+(pack.videos?.count ?? 0)) animazioni · \(pack.features?.pages.count ?? 0) schermate aggiuntive")
                            .foregroundColor(acid)
                        if !pack.releaseNotes.isEmpty {
                            // Render as literal text, not Markdown, and never as an HTML/web view.
                            Text(verbatim: pack.releaseNotes).foregroundColor(subtle)
                        }
                        if pack.latestAppBuild > ForgeUpdateConfig.appBuild {
                            Text("Disponibile app B\(pack.latestAppBuild). Per installare modifiche native occorre una nuova IPA firmata.")
                                .font(.footnote).foregroundColor(.orange)
                        }
                        if pack.minimumAppBuild <= ForgeUpdateConfig.appBuild && pack.catalogVersion > installedVersion {
                            Button("Installa aggiornamento") { confirm = true }
                                .buttonStyle(ForgeButtonStyle(primary: true)).disabled(checking)
                        }
                    }
                    Text("Aggiorna schermate, regole, strumenti, flussi, animazioni e cataloghi. Nuove API native o modifiche al binario richiedono ancora una nuova IPA firmata.")
                        .font(.footnote).foregroundColor(subtle)
                }.padding(22).frame(maxWidth: 510, alignment: .leading)
                .frame(maxWidth: .infinity)
            }.background(obsidian.ignoresSafeArea())
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() } } }
        }
        .task { refresh(); if online { await check() } }
        .confirmationDialog("Installare l’aggiornamento verificato?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Installa") { install() }
            Button("Annulla", role: .cancel) {}
        } message: { Text("Impostazioni e contenuti dell’app verranno aggiornati. Pasti, allenamenti, obiettivi e backup non cambiano.") }
        .fileImporter(isPresented: $importFile, allowedContentTypes: [.json]) { result in
            clearCandidate()
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                guard signedImportAvailable else { throw ForgeUpdateError.badSignature }
                try inspect(ForgeUpdateStore.boundedRead(url), fromProjectFeed: false)
            } catch { status = error.localizedDescription }
        }
    }

    private func refresh() {
        do {
            let config = try ForgeUpdateConfig.active()
            online = config.endpoint != nil; signedImportAvailable = config.publicKey != nil
            let store = try ForgeUpdateStore.standard(config)
            installedVersion = try store.installed()?.catalogVersion ?? 0
            status = online ? "Canale pronto. Verifica gli aggiornamenti quando vuoi."
                : "Verifica con chiave configurata. Nessun indirizzo del canale: puoi importare un pacchetto firmato."
        } catch { status = error.localizedDescription }
    }
    private func clearCandidate() { candidate = nil; candidateBytes = nil; projectCandidate = false }
    private func inspect(_ bytes: Data, fromProjectFeed: Bool) throws {
        let config = try ForgeUpdateConfig.active()
        let store = try ForgeUpdateStore.standard(config)
        guard config.publicKey != nil || fromProjectFeed else { throw ForgeUpdateError.badSignature }
        let pack = try store.verify(bytes)
        projectCandidate = fromProjectFeed && config.publicKey == nil
        installedVersion = try store.installed()?.catalogVersion ?? 0
        guard pack.catalogVersion >= installedVersion else { throw ForgeUpdateError.stale }
        if pack.minimumAppBuild <= ForgeUpdateConfig.appBuild && pack.catalogVersion > installedVersion {
            try pack.validateAdditions()
        }
        candidate = pack
        candidateBytes = bytes
        if pack.minimumAppBuild > ForgeUpdateConfig.appBuild {
            status = ForgeUpdateError.incompatible.localizedDescription
        } else if pack.catalogVersion == installedVersion {
            status = "L’app è già aggiornata."
        } else {
            status = "Aggiornamento verificato. Installa quando vuoi."
        }
    }
    private func check() async {
        guard !checking else { return }
        clearCandidate(); checking = true
        defer { checking = false }
        do {
            let config = try ForgeUpdateConfig.active()
            guard let url = config.endpoint else { throw ForgeUpdateError.unconfigured }
            #if DEBUG
            if ProcessInfo.processInfo.environment["FORGE_UI_TEST"] == "1" {
                if ProcessInfo.processInfo.environment["FORGE_UI_UPDATE"] == "1" {
                    var policy=ForgeRuntimePolicy.baseline
                    policy.photoAction="Foto pasto"
                    policy.homeOrder=[.actions,.energy,.training,.balance]
                    policy.recipeServings=3
                    let fields=[ForgeFeatureField(id:"portion",label:"Porzioni",kind:.number,minimum:1,maximum:10,step:1,initial:2)]
                    let calculation=ForgeRule(instructions:[.init(op:.input,key:"portion"),.init(op:.constant,value:100),.init(op:.multiply)])
                    let page=ForgeFeaturePage(id:"fixture",title:"Calcolo test",fields:fields,blocks:[.init(id:"input",kind:.field,field:"portion"),.init(id:"result",kind:.result,title:"Totale",unit:"kcal",rule:calculation)])
                    let pack=ForgeUpdatePayload(schema:3,catalogVersion:1,minimumAppBuild:84,latestAppBuild:84,foods:[],releaseNotes:"Fixture test locale",runtime:policy,features:.init(pages:[page]))
                    let raw=try JSONEncoder().encode(pack)
                    let bytes=try JSONEncoder().encode(ForgeProjectEnvelope(payload:raw,sha256:Data(SHA256.hash(data:raw))))
                    try inspect(bytes,fromProjectFeed:true)
                } else { status="Test offline"; }
                return
            }
            #endif
            try inspect(await ForgeUpdateNetwork.fetch(url), fromProjectFeed: config.publicKey == nil && url.absoluteString == ForgeUpdateConfig.projectFeed)
        } catch { status = error.localizedDescription }
    }
    private func install() {
        guard let bytes = candidateBytes else { return }
        do {
            let config = try ForgeUpdateConfig.active()
            let store = try ForgeUpdateStore.standard(config)
            try store.install(bytes, fromProjectFeed: projectCandidate) // Re-validate provenance, version and content.
            appStore.reloadUpdate()
            installedVersion = try store.installed()?.catalogVersion ?? 0
            status = "Update v\(installedVersion) installato. I tuoi dati sono intatti."
            clearCandidate()
        } catch { status = error.localizedDescription; clearCandidate() }
    }
}
#endif

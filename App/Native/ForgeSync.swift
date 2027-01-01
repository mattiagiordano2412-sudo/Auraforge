import Foundation

// Each copy is a complete validated snapshot rather than a mutable shared database.
// Keeping immutable versions lets devices diverge without silently discarding data.
struct ForgeSnapshot: Codable, Identifiable {
    let id: UUID
    let created: Date
    let device: UUID
    let state: ForgeState
    var filename: String {
        String(format: "%013lld", Int64(created.timeIntervalSince1970 * 1000)) + "-" + device.uuidString + "-" + id.uuidString + ".json"
    }
}

enum ForgeSyncError: LocalizedError {
    case unavailable, interrupted, conflict, damaged, downloadPending, storage
    var errorDescription: String? {
        switch self {
        case .unavailable: return "iCloud non disponibile. Controlla iCloud Drive e la configurazione della firma dell’app."
        case .interrupted: return "Operazione interrotta. Nessun dato locale è stato modificato."
        case .conflict: return "Versione iCloud in conflitto. Non verrà sovrascritta o ripristinata automaticamente."
        case .damaged: return "Copia non valida. Nessun dato locale è stato modificato."
        case .downloadPending: return "Download iCloud avviato. Riprova tra poco."
        case .storage: return "Non è stato possibile conservare una copia locale. Il ripristino è stato annullato."
        }
    }
}

struct ForgeSnapshotVault {
    let folder: URL
    let retention: Int
    init(folder: URL, retention: Int = 12) { self.folder = folder; self.retention = max(2, retention) }
    static func decode(_ bytes: Data) throws -> ForgeSnapshot {
        guard bytes.count < 50_000_000 else { throw ForgeSyncError.damaged }
        let snapshot = try JSONDecoder().decode(ForgeSnapshot.self, from: bytes)
        guard snapshot.created.timeIntervalSince1970.isFinite,
              snapshot.created.timeIntervalSince1970 >= 0,
              snapshot.created.timeIntervalSince1970 < 253_402_300_799 else { throw ForgeSyncError.damaged }
        try snapshot.state.validate()
        return snapshot
    }
    static func read(_ url: URL) throws -> ForgeSnapshot {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0, size < 50_000_000 else { throw ForgeSyncError.damaged }
        return try decode(Data(contentsOf: url))
    }
    static func writeProtected(_ bytes: Data, to url: URL) throws {
        #if os(iOS)
        try bytes.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try bytes.write(to: url, options: [.atomic])
        #endif
    }
    static func ensureDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    func list() throws -> [ForgeSnapshot] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: folder.path) else { return [] }
        let files = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
        return files.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let snap = try? Self.read(url), snap.filename == url.lastPathComponent else { return nil }
            return snap
        }.sorted { ($0.created, $0.id.uuidString) > ($1.created, $1.id.uuidString) }
    }
    /// Writes and verifies a new copy before removing old, valid copies only.
    @discardableResult
    func record(_ state: ForgeState, device: UUID, now: Date = Date()) throws -> ForgeSnapshot {
        try state.validate()
        guard now.timeIntervalSince1970.isFinite, now.timeIntervalSince1970 >= 0, now.timeIntervalSince1970 < 253_402_300_799 else { throw ForgeSyncError.damaged }
        try Self.ensureDirectory(folder)
        let old = try list()
        if let latest = old.first, latest.state == state { return latest }
        let copy = ForgeSnapshot(id: UUID(), created: now, device: device, state: state)
        let url = folder.appendingPathComponent(copy.filename)
        guard !FileManager.default.fileExists(atPath: url.path) else { throw ForgeSyncError.conflict }
        try Self.writeProtected(JSONEncoder().encode(copy), to: url)
        let verified = try Self.read(url)
        guard verified.id == copy.id && verified.state == state else { throw ForgeSyncError.damaged }
        // Never rotate away this newly written copy, even if a clock was set back.
        for item in old.dropFirst(retention - 1) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(item.filename))
        }
        return verified
    }
}

#if canImport(SwiftUI) && os(iOS)
import SwiftUI

struct ForgeCloudCopy: Identifiable {
    let url: URL
    let created: Date
    let device: String
    var id: String { url.lastPathComponent }
}

/// All iCloud file I/O runs on one worker. There is deliberately no auto-import.
final class ForgeCloudWorker {
    static let containerID = "iCloud.it.auraforge.personal"
    private let queue = DispatchQueue(label: "it.auraforge.icloud", qos: .utility)
    private let lock = NSLock()
    private var generation = UUID()
    private var enabled = false
    private var identity: Data?
    static func accountIdentity() -> Data? {
        // Apple’s opaque ubiquity identity token is archivable. Compare archived
        // bytes conservatively, without decoding any untrusted objects.
        guard let token = FileManager.default.ubiquityIdentityToken else { return nil }
        return try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: false)
    }

    @discardableResult func setEnabled(_ value: Bool, identity: Data? = nil) -> UUID {
        lock.lock(); defer { lock.unlock() }
        enabled = value; self.identity = identity; generation = UUID()
        return generation
    }
    private func allowed(_ token: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return enabled && generation == token && identity != nil && identity == Self.accountIdentity()
    }
    private func directory() throws -> URL {
        guard let base = FileManager.default.url(forUbiquityContainerIdentifier: Self.containerID) else { throw ForgeSyncError.unavailable }
        return base.appendingPathComponent("Documents/AuraForgeSnapshots", isDirectory: true)
    }
    private func coordinate<T>(_ url: URL, writing: Bool = false, operation: @escaping (URL) throws -> T) throws -> T {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var err: NSError?
        var outcome: Result<T, Error>?
        if writing {
            coordinator.coordinate(writingItemAt: url, options: [], error: &err) { coordinated in
                outcome = Result { try operation(coordinated) }
            }
        } else {
            coordinator.coordinate(readingItemAt: url, options: [], error: &err) { coordinated in
                outcome = Result { try operation(coordinated) }
            }
        }
        if let err = err { throw err }
        guard let outcome = outcome else { throw ForgeSyncError.interrupted }
        return try outcome.get()
    }
    private func list(_ folder: URL) throws -> [ForgeCloudCopy] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: folder.path) else { return [] }
        let items: [ForgeCloudCopy] = try coordinate(folder) { dir in
            try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: []).compactMap { url in
                // iCloud may expose a placeholder with filename ".<name>.icloud".
                var name = url.lastPathComponent
                if name.hasPrefix(".") && name.hasSuffix(".icloud") { name = String(name.dropFirst().dropLast(7)) }
                guard name.hasSuffix(".json"), name.count == 92 else { return nil }
                let ts = String(name.prefix(13))
                guard let ms = Int64(ts), ms >= 0,
                      let device = UUID(uuidString: String(name.dropFirst(14).prefix(36))),
                      UUID(uuidString: String(name.dropFirst(51).prefix(36))) != nil else { return nil }
                return ForgeCloudCopy(url: dir.appendingPathComponent(name), created: Date(timeIntervalSince1970: Double(ms)/1000), device: String(device.uuidString.prefix(8)))
            }
        }
        // Some providers expose both the original and a placeholder briefly.
        var unique: [String: ForgeCloudCopy] = [:]
        for item in items { unique[item.id] = item }
        return unique.values.sorted { ($0.created, $0.id) > ($1.created, $1.id) }
    }
    func refresh(token: UUID, completion: @escaping (Result<[ForgeCloudCopy], Error>) -> Void) {
        queue.async {
            let result = Result {
                guard self.allowed(token) else { throw ForgeSyncError.interrupted }
                return try self.list(self.directory())
            }
            DispatchQueue.main.async { completion(result) }
        }
    }
    func publish(_ copy: ForgeSnapshot, token: UUID, completion: @escaping (Result<[ForgeCloudCopy], Error>) -> Void) {
        queue.async {
            let result = Result {
                guard self.allowed(token) else { throw ForgeSyncError.interrupted }
                let dir = try self.directory()
                try self.coordinate(dir, writing: true) { path in try ForgeSnapshotVault.ensureDirectory(path) }
                let target = dir.appendingPathComponent(copy.filename)
                let bytes = try JSONEncoder().encode(copy)
                try self.coordinate(target, writing: true) { path in
                    guard self.allowed(token) else { throw ForgeSyncError.interrupted }
                    // If the same immutable name already exists, ALREADY-present content is
                    // accepted only when identity and all data match. Never replace a file.
                    if FileManager.default.fileExists(atPath: path.path) {
                        let rv = try path.resourceValues(forKeys: [.ubiquitousItemHasUnresolvedConflictsKey])
                        guard rv.ubiquitousItemHasUnresolvedConflicts != true else { throw ForgeSyncError.conflict }
                        let prior = try ForgeSnapshotVault.read(path)
                        guard prior.id == copy.id, prior.state == copy.state else { throw ForgeSyncError.conflict }
                        return
                    }
                    // Publish by moving an atomically prepared, unique temporary file.
                    // moveItem refuses to overwrite an existing destination.
                    let stage = path.deletingLastPathComponent().appendingPathComponent(".stage-" + UUID().uuidString)
                    defer { try? FileManager.default.removeItem(at: stage) }
                    try bytes.write(to: stage, options: .atomic)
                    guard self.allowed(token) else { throw ForgeSyncError.interrupted }
                    try FileManager.default.moveItem(at: stage, to: path)
                }
                return try self.list(dir)
            }
            DispatchQueue.main.async { completion(result) }
        }
    }
    func fetch(_ item: ForgeCloudCopy, token: UUID, completion: @escaping (Result<ForgeSnapshot, Error>) -> Void) {
        queue.async {
            let result = Result {
                guard self.allowed(token) else { throw ForgeSyncError.interrupted }
                let url = item.url
                let rv = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey, .ubiquitousItemHasUnresolvedConflictsKey])
                guard rv?.ubiquitousItemHasUnresolvedConflicts != true else { throw ForgeSyncError.conflict }
                if rv?.ubiquitousItemDownloadingStatus == .notDownloaded || !FileManager.default.fileExists(atPath: url.path) {
                    try FileManager.default.startDownloadingUbiquitousItem(at: url)
                    throw ForgeSyncError.downloadPending
                }
                return try self.coordinate(url) { path in
                    let values = try path.resourceValues(forKeys: [.ubiquitousItemHasUnresolvedConflictsKey])
                    guard values.ubiquitousItemHasUnresolvedConflicts != true else { throw ForgeSyncError.conflict }
                    let snapshot = try ForgeSnapshotVault.read(path)
                    guard snapshot.filename == item.id else { throw ForgeSyncError.damaged }
                    return snapshot
                }
            }
            DispatchQueue.main.async { completion(result) }
        }
    }
}

@MainActor final class ForgeSyncController: ObservableObject {
    @Published private(set) var local: [ForgeSnapshot] = []
    @Published private(set) var cloud: [ForgeCloudCopy] = []
    @Published private(set) var optedIn = false
    @Published private(set) var status = "Disattivato"
    @Published private(set) var localError: String?
    @Published private(set) var busy = false
    private let vault: ForgeSnapshotVault
    private let vaultQueue = DispatchQueue(label:"it.auraforge.local-backups",qos:.utility)
    private let settings: URL
    private let device: UUID
    private let worker = ForgeCloudWorker()
    private var token: UUID?

    init(folder: URL) {
        vault = ForgeSnapshotVault(folder: folder.appendingPathComponent("Backups", isDirectory: true))
        settings = folder.appendingPathComponent("icloud.optin")
        let deviceURL = folder.appendingPathComponent("backup-device")
        if let value = try? String(contentsOf: deviceURL, encoding: .utf8), let id = UUID(uuidString: value) { device = id }
        else {
            device = UUID()
            try? ForgeSnapshotVault.ensureDirectory(folder)
            try? ForgeSnapshotVault.writeProtected(Data(device.uuidString.utf8), to: deviceURL)
        }
        if let identity = try? Data(contentsOf: settings), !identity.isEmpty,
           identity == ForgeCloudWorker.accountIdentity() {
            optedIn = true; token = worker.setEnabled(true, identity: identity); status = "Da aggiornare"
        }
        refreshLocal()
    }
    func refreshLocal() {
        let vault=self.vault
        vaultQueue.async { let result=Result{try vault.list()};DispatchQueue.main.async { [weak self] in
            guard let self=self else{return};switch result{case .success(let rows):self.local=rows;self.localError=nil;case .failure(let error):self.localError=error.localizedDescription}
        }}
    }
    /// Archive saving is synchronous and atomic; redundant snapshot I/O is off the UI thread.
    func recordSaved(_ value: ForgeState) {
        let vault=self.vault,device=self.device,consentToken=self.token
        vaultQueue.async {
            let result=Result{let copy=try vault.record(value,device:device);return (copy,try vault.list())}
            DispatchQueue.main.async { [weak self] in
                guard let self=self else{return}
                switch result {
                case .success(let pair):self.local=pair.1;self.localError=nil;if let consentToken=consentToken,self.optedIn,self.token==consentToken{self.publish(pair.0,token:consentToken)}
                case .failure(let error):self.localError="Salvataggio principale riuscito, copia automatica non riuscita: "+error.localizedDescription
                }
            }
        }
    }
    /// A failed safety copy must block replacement; serialize behind outstanding background backups.
    func preserveBeforeRestore(_ value: ForgeState) throws {
        let vault=self.vault,device=self.device
        do { _ = try vaultQueue.sync{try vault.record(value,device:device)};refreshLocal() }
        catch { throw ForgeSyncError.storage }
    }
    /// Preserve unreadable bytes verbatim, but never offer them as restorable data.
    func preserveUnreadableArchive(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let quarantine = vault.folder.appendingPathComponent("Quarantine", isDirectory: true)
        try ForgeSnapshotVault.ensureDirectory(quarantine)
        let preserved = quarantine.appendingPathComponent(UUID().uuidString + ".invalid")
        let bytes = try Data(contentsOf: url)
        try ForgeSnapshotVault.writeProtected(bytes, to: preserved)
        guard try Data(contentsOf: preserved) == bytes else { throw ForgeSyncError.storage }
    }
    /// Call only after explicit user consent. Existing local archive is offered as a version.
    func enable(current: ForgeState) {
        guard !optedIn else { refreshCloud(); return }
        do {
            try ForgeSnapshotVault.ensureDirectory(settings.deletingLastPathComponent())
            guard let identity = ForgeCloudWorker.accountIdentity() else { throw ForgeSyncError.unavailable }
            try ForgeSnapshotVault.writeProtected(identity, to: settings)
            optedIn = true
            let newToken = worker.setEnabled(true, identity: identity); token = newToken
            let vault=self.vault,device=self.device;let copy = try vaultQueue.sync{try vault.record(current, device: device)}
            refreshLocal()
            publish(copy, token: newToken)
        } catch { status = error.localizedDescription }
    }
    func disable() {
        _ = worker.setEnabled(false); token = nil; optedIn = false; busy = false
        do {
            if FileManager.default.fileExists(atPath: settings.path) { try ForgeSnapshotVault.writeProtected(Data(), to: settings) }
            cloud = []; status = "Disattivato. Le copie già su iCloud restano nel tuo account."
        } catch { status = "iCloud fermato per questa sessione. Impossibile salvare la disattivazione; riprova." }
    }
    func refreshCloud() {
        guard optedIn, let token = token else { return }
        busy = true; status = "Controllo iCloud…"
        worker.refresh(token: token) { [weak self] result in self?.finish(result, token: token, published: false) }
    }
    func syncNow(_ current: ForgeState) {
        guard optedIn, let token = token else { return }
        do { let vault=self.vault,device=self.device;let copy = try vaultQueue.sync{try vault.record(current, device: device)}; refreshLocal(); publish(copy, token: token) }
        catch { status = error.localizedDescription }
    }
    private func publish(_ copy: ForgeSnapshot, token: UUID) {
        busy = true; status = "Preparazione copia iCloud…"
        worker.publish(copy, token: token) { [weak self] result in self?.finish(result, token: token, published: true) }
    }
    private func finish(_ result: Result<[ForgeCloudCopy], Error>, token: UUID, published: Bool) {
        guard optedIn, self.token == token else { return }
        busy = false
        switch result {
        case .success(let items):
            cloud = items; status = published ? "Copia presente in iCloud Drive; il trasferimento è gestito da iOS." : "Copie iCloud rilevate. Nessuna importazione automatica."
        case .failure(let error): status = error.localizedDescription
        }
    }
    func preview(_ item: ForgeCloudCopy, completion: @escaping (ForgeSnapshot) -> Void) {
        guard optedIn, let token = token else { return }
        busy = true; status = "Apertura copia…"
        worker.fetch(item, token: token) { [weak self] result in
            guard let self = self, self.optedIn, self.token == token else { return }
            self.busy = false
            switch result {
            case .success(let copy): self.status = "Copia verificata."; completion(copy)
            case .failure(let error): self.status = error.localizedDescription
            }
        }
    }
}

struct SyncBackupScreen: View {
    @ObservedObject var sync: ForgeSyncController
    let current: () -> ForgeState
    let restore: (ForgeState) -> Bool
    var canWrite: () -> Bool = { true }
    @State private var selected: ForgeSnapshot?
    @State private var confirmRestore = false
    @State private var confirmEnable = false
    @State private var restoreResult: String?
    private func date(_ value: Date) -> String { value.formatted(date: .abbreviated, time: .shortened) }
    private func select(_ copy: ForgeSnapshot) {
        guard !canWrite() || copy.state != current() else { restoreResult = "La copia coincide con i dati attuali."; return }
        selected = copy; restoreResult = nil; confirmRestore = true
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                Text("Backup automatici").font(.title2.bold())
                Text("Ogni salvataggio valido conserva fino a 12 versioni sul dispositivo. Nessun dato viene inviato senza il tuo consenso.").font(.subheadline).foregroundColor(subtle)
                if let error = sync.localError { Text(error).font(.footnote).foregroundColor(.orange) }
                if sync.local.isEmpty { Text("Nessuna copia disponibile.").foregroundColor(subtle) }
                ForEach(sync.local) { item in
                    ForgeRow(symbol: "clock.arrow.circlepath", title: date(item.created), subtitle: "\(item.state.meals.count) pasti · \(item.state.workouts.count) sessioni · \(item.state.money.count) movimenti") { select(item) }
                }
                Divider().overlay(rule)
                Text("iCloud Drive").font(.title2.bold())
                Text("Salva copie private nel tuo account iCloud, inclusi allenamenti, alimentazione, peso e finanze. Ogni versione rimane separata: nessun conflitto viene sovrascritto e nessun dato remoto sostituisce quelli locali senza conferma.").font(.subheadline).foregroundColor(subtle)
                Text(sync.status).font(.footnote).foregroundColor(sync.optedIn ? acid : subtle)
                if !canWrite() { Text("Prima ripristina una copia valida. Il salvataggio su iCloud dell’archivio non leggibile è bloccato.").font(.footnote).foregroundColor(.orange) }
                if sync.optedIn {
                    Button("Disattiva iCloud") { sync.disable() }.buttonStyle(ForgeButtonStyle())
                    Button { sync.syncNow(current()) } label: { Label("Salva una copia ora", systemImage: "icloud.and.arrow.up") }.buttonStyle(ForgeButtonStyle(primary: true)).disabled(sync.busy || !canWrite())
                    Button { sync.refreshCloud() } label: { Label("Aggiorna elenco", systemImage: "arrow.clockwise") }.buttonStyle(ForgeButtonStyle()).disabled(sync.busy)
                    if sync.busy { ProgressView() }
                    ForEach(sync.cloud) { item in
                        ForgeRow(symbol: "icloud.and.arrow.down", title: date(item.created), subtitle: "Dispositivo \(item.device)") { sync.preview(item) { select($0) } }.disabled(sync.busy)
                    }
                } else {
                    Button { confirmEnable = true } label: { Label("Attiva iCloud", systemImage: "icloud") }.buttonStyle(ForgeButtonStyle(primary: true)).disabled(!canWrite())
                    Text("Richiede iCloud Drive e un’app firmata con il contenitore iCloud autorizzato.").font(.caption).foregroundColor(subtle)
                }
                if let result = restoreResult { Text(result).font(.footnote).foregroundColor(acid) }
            }.padding(20)
        }
        .background(obsidian)
        .navigationTitle("Backup e sync")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { sync.refreshLocal(); if sync.optedIn { sync.refreshCloud() } }
        .confirmationDialog("Attivare iCloud?", isPresented: $confirmEnable, titleVisibility: .visible) {
            Button("Attiva e salva copia") { sync.enable(current: current()) }
            Button("Annulla", role: .cancel) {}
        } message: { Text("I dati personali dell’archivio saranno salvati nel tuo iCloud Drive, se disponibile. Puoi disattivare l’invio in qualsiasi momento.") }
        .confirmationDialog("Ripristinare questa versione?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Ripristina", role: .destructive) {
                if let item = selected {
                    restoreResult = restore(item.state) ? "Versione ripristinata." : "Ripristino non riuscito; i dati locali non sono stati sostituiti."
                }
                selected = nil
            }
            Button("Annulla", role: .cancel) { selected = nil }
        } message: {
            if let item = selected { Text("\(date(item.created)) · \(item.state.meals.count) pasti, \(item.state.workouts.count) sessioni, \(item.state.money.count) movimenti. I dati correnti saranno sostituiti solo dopo averne salvato una copia di sicurezza.") }
        }
    }
}
#endif

import Foundation
import CryptoKit

/// Full Web directory releases for the personal, sideloaded AuraForge build.
/// The native binary and entitlements never change through this channel.
final class ForgeWebUpdater {
    struct Entry: Codable {
        let path: String
        let size: Int
        let sha256: String
    }
    struct Manifest: Codable {
        let schema: Int
        let version: String
        let build: Int
        let minNativeBuild: Int
        let files: [Entry]
    }
    struct Release {
        let manifest: Manifest
        let directory: URL
    }
    static let source = URL(string: "https://raw.githubusercontent.com/mattiagiordano2412-sudo/Auraforge/overhaul/ios-premium-20261228/")!
    private let root: URL
    private let bundled: URL
    let nativeBuild: Int
    let nativeVersion: String
    private let fm = FileManager.default
    private let session: URLSession
    private(set) var active: Release?
    private(set) var trial: Release?
    private(set) var offered: Manifest?
    private(set) var busy = false
    var webDirectory: URL { trial?.directory ?? active?.directory ?? bundled }
    var build: Int { trial?.manifest.build ?? active?.manifest.build ?? nativeBuild }
    var version: String { trial?.manifest.version ?? active?.manifest.version ?? nativeVersion }
    private var pointer: URL { root.appendingPathComponent("active.json") }
    private var candidatePointer: URL { root.appendingPathComponent("trial.json") }

    init(root: URL, bundled: URL, nativeVersion: String, nativeBuild: Int, transport: URLSession? = nil) {
        self.root = root; self.bundled = bundled
        self.nativeVersion = nativeVersion; self.nativeBuild = nativeBuild
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil; config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 20; config.timeoutIntervalForResource = 35
        session = transport ?? URLSession(configuration: config)
        // A process that died before acknowledging a trial must never boot it again.
        try? fm.removeItem(at: candidatePointer)
        if let m = try? JSONDecoder().decode(Manifest.self, from: Data(contentsOf: pointer)),
           m.build > nativeBuild, m.minNativeBuild <= nativeBuild, (try? Self.validate(m)) != nil {
            let folder = root.appendingPathComponent("release-\(m.build)", isDirectory: true)
            if (try? verify(m, at: folder)) != nil { active = Release(manifest: m, directory: folder) }
        }
        // Remove abandoned stages and obsolete releases. Never touch the archive.
        if let urls = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            for url in urls where url.lastPathComponent.hasPrefix("stage-") || (url.lastPathComponent.hasPrefix("release-") && url != active?.directory) { try? fm.removeItem(at: url) }
        }
    }

    static func validate(_ m: Manifest) throws {
        guard m.schema == 1, m.build > 0, m.build <= 99999999, m.minNativeBuild > 0, m.minNativeBuild <= m.build,
              m.version.range(of: #"^[0-9]{1,5}\.[0-9]{1,5}\.[0-9]{1,5}$"#, options: .regularExpression) != nil,
              (1...256).contains(m.files.count) else { throw failure("Manifesto non valido") }
        var paths = Set<String>(), total = 0
        let allowed = Set(["html","js","css","json","png","gif","webp","jpg","jpeg","svg","txt","woff","woff2","ico"])
        for f in m.files {
            let components = f.path.split(separator: "/", omittingEmptySubsequences: false)
            guard !components.isEmpty, f.path.count <= 180,
                  components.allSatisfy({ $0.range(of: #"^[A-Za-z0-9_-][A-Za-z0-9_.-]*$"#, options: .regularExpression) != nil && $0 != "." && $0 != ".." }),
                  allowed.contains((f.path as NSString).pathExtension.lowercased()), paths.insert(f.path.lowercased()).inserted,
                  f.size > 0, f.size <= 10_000_000,
                  f.sha256.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil else { throw failure("File di aggiornamento non valido") }
            total += f.size
            guard total <= 80_000_000 else { throw failure("Aggiornamento troppo grande") }
        }
        guard paths.contains("index.html"), paths.contains("auraforge-ui-state.js"), paths.contains("auraforge-update.js") else { throw failure("Pacchetto web incompleto") }
        // Reject file/directory collisions before creating any paths.
        for path in paths {
            let segments = path.split(separator:"/")
            for i in 1..<segments.count where paths.contains(segments.prefix(i).joined(separator:"/")) { throw failure("Percorsi incompatibili") }
        }
    }
    private static func failure(_ text: String) -> NSError {
        NSError(domain:"AuraForge.Update",code:1,userInfo:[NSLocalizedDescriptionKey:text])
    }
    static func matches(_ data: Data, _ file: Entry) -> Bool {
        data.count == file.size && SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined() == file.sha256
    }
    private func verify(_ m: Manifest, at folder: URL) throws {
        for entry in m.files {
            let url = folder.appendingPathComponent(entry.path)
            let data = try Data(contentsOf:url,options:.mappedIfSafe)
            guard Self.matches(data,entry) else { throw Self.failure("Verifica del pacchetto non riuscita") }
        }
    }
    private func fetch(_ path: String, limit: Int) async throws -> Data {
        let url = Self.source.appendingPathComponent(path)
        var request = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:20)
        request.setValue("no-cache",forHTTPHeaderField:"Cache-Control")
        let (data,response) = try await session.data(for:request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.absoluteString == url.absoluteString, data.count <= limit else { throw Self.failure("Download non valido o non disponibile") }
        return data
    }
    @MainActor func check() async -> [String:Any] {
        if busy { return status("busy") }
        busy = true; defer { busy = false }
        do {
            let data = try await fetch("updates/web-manifest.json",limit:150_000)
            let m = try JSONDecoder().decode(Manifest.self,from:data)
            try Self.validate(m)
            offered = m.build > build ? m : nil
            if m.build <= build { return status("current") }
            return status(m.minNativeBuild > nativeBuild ? "native" : "available", manifest:m)
        } catch { offered = nil; return status("error") }
    }
    func status(_ state: String, manifest: Manifest? = nil) -> [String:Any] {
        var result: [String:Any] = ["state":state,"version":version,"build":build,"nativeBuild":nativeBuild]
        if let manifest { result["latestVersion"] = manifest.version; result["latestBuild"] = manifest.build }
        return result
    }
    @MainActor func install() async throws {
        guard !busy, trial == nil, let m = offered, m.build > build, m.minNativeBuild <= nativeBuild else { throw Self.failure("Controlla prima gli aggiornamenti") }
        busy = true; defer { busy = false }
        try Self.validate(m)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        let stage = root.appendingPathComponent("stage-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:stage,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:stage) }
        // All assets are verified; no partial overlay is ever loaded.
        for chunkStart in stride(from:0,to:m.files.count,by:6) {
            let chunk = Array(m.files[chunkStart..<min(chunkStart+6,m.files.count)])
            try await withThrowingTaskGroup(of:Void.self) { group in
                for file in chunk {
                    group.addTask { [self] in
                        let bytes = try await fetch("src/App/Web/"+file.path,limit:file.size)
                        guard Self.matches(bytes,file) else { throw Self.failure("Integrità non valida: "+file.path) }
                        let target = stage.appendingPathComponent(file.path)
                        try fm.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
                        try bytes.write(to:target,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
                    }
                }
                try await group.waitForAll()
            }
        }
        try verify(m,at:stage)
        let destination = root.appendingPathComponent("release-\(m.build)",isDirectory:true)
        if fm.fileExists(atPath:destination.path) { try fm.removeItem(at:destination) }
        try fm.moveItem(at:stage,to:destination)
        try JSONEncoder().encode(m).write(to:candidatePointer,options:.atomic)
        trial = Release(manifest:m,directory:destination)
        offered = nil
    }
    func confirmTrial() throws {
        guard let trial else { return }
        try JSONEncoder().encode(trial.manifest).write(to:pointer,options:.atomic)
        let old = active
        active = trial; self.trial = nil
        try? fm.removeItem(at:candidatePointer)
        if let old, old.directory != active?.directory { try? fm.removeItem(at:old.directory) }
    }
    func rejectTrial() {
        guard let trial else { return }
        self.trial = nil
        try? fm.removeItem(at:candidatePointer)
        try? fm.removeItem(at:trial.directory)
    }
}

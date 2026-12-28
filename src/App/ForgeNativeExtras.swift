import Foundation
import WidgetKit
import ActivityKit
import UIKit

@MainActor
final class ForgeNativeExtras {
    static let shared = ForgeNativeExtras()
    private let cloudQueue = DispatchQueue(label: "it.auraforge.cloud", qos: .utility)
    private let autoKey = "forge.cloud.auto"
    private var lastCloudAttempt = Date.distantPast
    private var cloudRevision = 0
    private struct TimerBatch {
        let end:Date
        let title:String
        let reply:(Any?,String?) -> Void
    }
    private var timerBatches = ForgeLatestBatchQueue<Bool,TimerBatch>()

    func widget(_ m: [String: Any]) -> Bool {
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ForgeSnapshot.group) != nil,
              let defaults = UserDefaults(suiteName: ForgeSnapshot.group) else { return false }
        let snapshot = ForgeSnapshot(date: Date(), workouts: m["workouts"] as? Bool ?? false,
            steps: max(0, min(200000, m["steps"] as? Int ?? 0)),
            tasks: max(0, min(1000, m["tasks"] as? Int ?? 0)),
            studied: max(0, min(1440, m["studied"] as? Int ?? 0)))
        if let old = defaults.data(forKey:"snapshot"), let x = try? JSONDecoder().decode(ForgeSnapshot.self, from:old),
           Calendar.current.isDateInToday(x.date), x.workouts == snapshot.workouts, x.steps == snapshot.steps,
           x.tasks == snapshot.tasks, x.studied == snapshot.studied { return true }
        guard let data = try? JSONEncoder().encode(snapshot) else { return false }
        defaults.set(data, forKey:"snapshot")
        WidgetCenter.shared.reloadTimelines(ofKind:"ForgeToday")
        return true
    }

    func timer(_ m: [String: Any], reply: @escaping (Any?, String?) -> Void) {
        guard #available(iOS 16.2, *) else { reply(false,nil); return }
        let epoch = m["end"] as? Double ?? 0
        guard epoch.isFinite else { reply(nil,"Timer non valido"); return }
        let end = Date(timeIntervalSince1970:epoch/1000)
        let title = String((m["title"] as? String ?? "Timer").prefix(50))
        if let replaced = timerBatches.enqueue(TimerBatch(end:end,title:title,reply:reply),for:true) {
            replaced.reply(false,nil)
        }
        drainTimerBatch()
    }

    private func drainTimerBatch() {
        guard #available(iOS 16.2, *), let batch = timerBatches.begin(true) else { return }
        Task { @MainActor in
            var errorText:String?
            var result = false
            let active = batch.end > Date() && batch.end.timeIntervalSinceNow <= 14400
            var kept = false
            // Serialize ActivityKit's asynchronous end operation. Otherwise a
            // later start can adopt an activity still being ended by an earlier stop.
            for item in Activity<ForgeTimerAttributes>.activities {
                if timerBatches.isSuperseded(true) { break }
                if active && !kept && item.attributes.title == batch.title && item.content.state.end == batch.end {
                    kept = true; continue
                }
                await item.end(nil, dismissalPolicy:.immediate)
            }
            if !timerBatches.isSuperseded(true) {
                if !active || batch.end <= Date() { result = true }
                else if ActivityAuthorizationInfo().areActivitiesEnabled {
                    do {
                        if !Activity<ForgeTimerAttributes>.activities.contains(where: {
                            $0.attributes.title == batch.title && $0.content.state.end == batch.end
                        }) {
                            _ = try Activity<ForgeTimerAttributes>.request(attributes:ForgeTimerAttributes(title:batch.title),
                                content:ActivityContent(state:.init(end:batch.end),staleDate:batch.end),pushType:nil)
                        }
                        result = true
                    } catch { errorText = "Live Activity: "+error.localizedDescription }
                }
            }
            let superseded = timerBatches.complete(true)
            batch.reply(errorText == nil ? result && !superseded : nil,errorText)
            drainTimerBatch()
        }
    }

    nonisolated private static func cloudURL() throws -> URL {
        guard let root = FileManager.default.url(forUbiquityContainerIdentifier:"iCloud.it.auraforge.personal") else {
            throw NSError(domain:"AuraForge",code:21,userInfo:[NSLocalizedDescriptionKey:"iCloud non disponibile: verifica account, iCloud Drive e firma."])
        }
        let dir = root.appendingPathComponent("Documents",isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        return dir.appendingPathComponent("AuraForge-backup.json")
    }
    nonisolated private static func sanitized(_ string:String) throws -> Data {
        guard let raw=string.data(using:.utf8),raw.count<=50_000_000,
              var root=try JSONSerialization.jsonObject(with:raw) as? [String:Any],
              root["schema"] as? Int == 1,root["meals"] is [Any],root["targets"] is [String:Any] else {
            throw NSError(domain:"AuraForge",code:22,userInfo:[NSLocalizedDescriptionKey:"Backup non valido."])
        }
        if var settings=root["settings"] as? [String:Any] {
            for key in ["apiKey","coachZones","homeZone","backgroundCoach","foodCheckins","locationConsent","coachLocationConsent"] {
                settings.removeValue(forKey:key)
            }
            root["settings"]=settings
        }
        root.removeValue(forKey:"locationPlaces")
        root.removeValue(forKey:"personalPlaces")
        if var life=root["life"] as? [String:Any] { life.removeValue(forKey:"axios"); life.removeValue(forKey:"focus"); root["life"]=life }
        return try JSONSerialization.data(withJSONObject:root,options:[.sortedKeys])
    }
    nonisolated private static func writeBackup(_ string:String) throws {
        let data=try sanitized(string), url=try cloudURL()
        var coordinationError:NSError?, writeError:Error?
        NSFileCoordinator(filePresenter:nil).coordinate(writingItemAt:url,options:.forReplacing,error:&coordinationError) { destination in
            do {
                guard NSFileVersion.unresolvedConflictVersionsOfItem(at:destination)?.isEmpty != false else {
                    throw NSError(domain:"AuraForge",code:27,userInfo:[NSLocalizedDescriptionKey:"Conflitto tra copie iCloud. Verifica le versioni prima di sovrascrivere."])
                }
                try data.write(to:destination,options:.atomic)
            } catch { writeError=error }
        }
        if let error=coordinationError { throw error }; if let error=writeError { throw error }
    }
    func cloudStatus(_ reply:@escaping (Any?,String?)->Void) {
        let auto=UserDefaults.standard.bool(forKey:autoKey)
        cloudQueue.async {
            let url=try? Self.cloudURL()
            let exists=url.map{FileManager.default.fileExists(atPath:$0.path)} ?? false
            DispatchQueue.main.async { reply(["available":url != nil,"exists":exists,"auto":auto],nil) }
        }
    }
    func cloudBackup(_ m:[String:Any], reply:@escaping (Any?,String?)->Void) {
        guard let json=m["json"] as? String else { reply(nil,"Dati mancanti");return }
        let enable=m["auto"] as? Bool ?? false
        cloudRevision += 1
        let revision = cloudRevision
        cloudQueue.async {
            do {
                try Self.writeBackup(json)
                DispatchQueue.main.async {
                    guard revision == self.cloudRevision else { reply(false,nil); return }
                    UserDefaults.standard.set(enable,forKey:self.autoKey)
                    self.lastCloudAttempt=Date()
                    reply(true,nil)
                }
            } catch { DispatchQueue.main.async { reply(nil,error.localizedDescription) } }
        }
    }
    func stopCloud(_ reply:@escaping(Any?,String?)->Void) {
        cloudRevision += 1
        UserDefaults.standard.set(false,forKey:autoKey)
        // Do not acknowledge disable before previously submitted writes settle.
        cloudQueue.async { DispatchQueue.main.async { reply(true,nil) } }
    }
    func autoBackup(_ string:String) {
        guard UserDefaults.standard.bool(forKey:autoKey),Date().timeIntervalSince(lastCloudAttempt)>300 else { return }
        lastCloudAttempt=Date()
        let key = autoKey
        cloudQueue.async {
            guard UserDefaults.standard.bool(forKey:key) else { return }
            do { try Self.writeBackup(string) }
            catch { DispatchQueue.main.async { self.lastCloudAttempt = Date().addingTimeInterval(-240) } }
        }
    }
    func restoreCloud(_ reply:@escaping(Any?,String?)->Void) {
        cloudQueue.async {
            do {
                let url=try Self.cloudURL()
                if FileManager.default.isUbiquitousItem(at:url) {
                    let values=try url.resourceValues(forKeys:[.ubiquitousItemDownloadingStatusKey])
                    if values.ubiquitousItemDownloadingStatus != .current {
                        try FileManager.default.startDownloadingUbiquitousItem(at:url)
                        throw NSError(domain:"AuraForge",code:23,userInfo:[NSLocalizedDescriptionKey:"Backup in download: riprova dopo la sincronizzazione iCloud."])
                    }
                }
                var coordError:NSError?,readError:Error?,json:String?
                NSFileCoordinator(filePresenter:nil).coordinate(readingItemAt:url,options:[],error:&coordError){ source in
                    do { let bytes=try Data(contentsOf:source);guard bytes.count<=50_000_000,let str=String(data:bytes,encoding:.utf8) else {throw CocoaError(.fileReadCorruptFile)};json=String(data:try Self.sanitized(str),encoding:.utf8) } catch {readError=error}
                }
                if let error=coordError {throw error};if let error=readError {throw error};guard let json=json else {throw CocoaError(.fileReadCorruptFile)}
                DispatchQueue.main.async {reply(json,nil)}
            } catch {DispatchQueue.main.async {reply(nil,error.localizedDescription)}}
        }
    }
}

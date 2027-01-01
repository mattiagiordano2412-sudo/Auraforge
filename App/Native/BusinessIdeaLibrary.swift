import Foundation
import SwiftUI

/// The saved item contains the evaluation, not the original video, caption,
/// transcript, OCR or personal notes. Export remains an explicit user action.
struct BusinessSavedRecord:Codable,Equatable,Identifiable {
    var id=UUID()
    let createdAt:Date
    let evidenceLabel:String
    let sourceURL:String?
    let report:BusinessReport
    var valid:Bool {
        !evidenceLabel.isEmpty && evidenceLabel.count<=300 &&
        createdAt.timeIntervalSince1970.isFinite && report.valid &&
        (sourceURL.map{BusinessLocalArchive.safeSource($0)==$0} ?? true)
    }
}
enum BusinessArchiveIssue:LocalizedError {
    case unreadable,full,invalid
    var errorDescription:String? {
        switch self{
        case .unreadable:return "L’archivio non è leggibile. Nessun dato è stato sovrascritto."
        case .full:return "Archivio pieno. Esporta o elimina una valutazione prima di salvarne altre."
        case .invalid:return "La valutazione non può essere salvata."
        }
    }
}
private struct BusinessArchiveDocument:Codable {
    let schema:Int
    let records:[BusinessSavedRecord]
}
/// Independent from the financial diary schema: installing an update never
/// changes saved transactions or existing AuraForge backups.
struct BusinessLocalArchive {
    let url:URL
    static let maxRecords=100
    static let maxBytes=16*1024*1024
    static func safeSource(_ raw:String)->String? {
        BusinessInput.canonicalTikTokURL(raw)?.absoluteString
    }
    func load()throws->[BusinessSavedRecord] {
        let fm=FileManager.default
        guard fm.fileExists(atPath:url.path) else{return []}
        guard let size=try fm.attributesOfItem(atPath:url.path)[.size] as? NSNumber,size.intValue<=Self.maxBytes else{throw BusinessArchiveIssue.unreadable}
        let data=try Data(contentsOf:url)
        guard data.count<=Self.maxBytes else{throw BusinessArchiveIssue.unreadable}
        let document=try JSONDecoder().decode(BusinessArchiveDocument.self,from:data)
        guard document.schema==1,document.records.count<=Self.maxRecords,
            Set(document.records.map(\.id)).count==document.records.count,
            document.records.allSatisfy(\.valid) else{throw BusinessArchiveIssue.unreadable}
        return document.records
    }
    func write(_ records:[BusinessSavedRecord])throws {
        guard records.count<=Self.maxRecords else{throw BusinessArchiveIssue.full}
        guard records.allSatisfy(\.valid),Set(records.map(\.id)).count==records.count else{throw BusinessArchiveIssue.invalid}
        let data=try JSONEncoder().encode(BusinessArchiveDocument(schema:1,records:records))
        guard data.count<=Self.maxBytes else{throw BusinessArchiveIssue.full}
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        #if os(iOS)
        try data.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to:url,options:.atomic)
        #endif
    }
}
@MainActor final class BusinessIdeaLibrary:ObservableObject {
    @Published private(set) var records:[BusinessSavedRecord]=[]
    @Published private(set) var readOnly=false
    @Published private(set) var issue:String?
    private let archive:BusinessLocalArchive
    init(file:URL?=nil){
        let base=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        #if DEBUG
        let folder=ProcessInfo.processInfo.environment["FORGE_UI_TEST"]=="1" ? "AuraForge-Business-UITest-"+UUID().uuidString:"AuraForge"
        #else
        let folder="AuraForge"
        #endif
        archive=BusinessLocalArchive(url:file ?? base.appendingPathComponent(folder,isDirectory:true).appendingPathComponent("business-ideas-v1.json"))
        do{records=try archive.load()}catch{readOnly=true;issue=BusinessArchiveIssue.unreadable.localizedDescription}
    }
    func save(_ report:BusinessReport,evidence:String,link:String)->UUID? {
        guard !readOnly else{return nil}
        let safe=BusinessLocalArchive.safeSource(link)
        if let match=records.first(where:{$0.report==report && $0.evidenceLabel==evidence && $0.sourceURL==safe}){return match.id}
        guard records.count<BusinessLocalArchive.maxRecords else{issue=BusinessArchiveIssue.full.localizedDescription;return nil}
        let record=BusinessSavedRecord(createdAt:Date(),evidenceLabel:String(evidence.prefix(300)),sourceURL:safe,report:report)
        guard record.valid else{issue=BusinessArchiveIssue.invalid.localizedDescription;return nil}
        do{
            let next=[record]+records
            try archive.write(next)
            records=next;issue=nil
            return record.id
        }catch{issue=(error as? BusinessArchiveIssue)?.localizedDescription ?? "Impossibile salvare la valutazione.";return nil}
    }
    func remove(_ id:UUID)->Bool{
        guard !readOnly else{return false}
        do{
            let next=records.filter{$0.id != id}
            try archive.write(next);records=next;issue=nil;return true
        }catch{issue="Impossibile rimuovere la valutazione.";return false}
    }
}

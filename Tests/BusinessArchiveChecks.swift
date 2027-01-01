import Foundation
@main struct BusinessArchiveChecks {
    static func main() throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("AuraBusinessCheck-"+UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:folder)}
        let archive=BusinessLocalArchive(url:folder.appendingPathComponent("ideas.json"))
        let empty=try archive.load();precondition(empty.isEmpty)
        let report=BusinessReport(title:"Idea",summary:"Sintesi",method:"Rivendita",verdict:"da_verificare",why:"Costi da confermare",claims:["Guadagno promesso"],risks:["Resi"],checks:["Controlla commissioni"],firstSteps:["Confronta vendite"],economics:"Margine sconosciuto",assumptions:["Ipotesi"],sources:[],researchStatus:"Non verificato")
        let safe=BusinessLocalArchive.safeSource("https://www.tiktok.com/@a/video/123456?tracking=foo")
        precondition(safe=="https://www.tiktok.com/@a/video/123456")
        precondition(BusinessLocalArchive.safeSource("https://tiktok.com.evil.example/@a/video/123456")==nil)
        let record=BusinessSavedRecord(createdAt:Date(),evidenceLabel:"Descrizione pubblica",sourceURL:safe,report:report)
        try archive.write([record]);let recovered=try archive.load();precondition(recovered==[record])
        try archive.write([]);let deleted=try archive.load();precondition(deleted.isEmpty)
        try Data("invalid archive".utf8).write(to:archive.url)
        do{_ = try archive.load();fatalError("Expected archive failure")}catch {}
        print("Business archive checks passed: atomic save/load/delete, safe links, corrupt archive rejection")
    }
}

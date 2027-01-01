import Foundation
@main struct BusinessChecks {
    static func main() throws {
        precondition(BusinessInput.canonicalTikTokURL("https://vm.tiktok.com/ABCD/?share=foo")?.absoluteString=="https://vm.tiktok.com/ABCD/")
        precondition(BusinessInput.canonicalTikTokURL("https://tiktok.com.evil.example/video/1")==nil)
        precondition(BusinessInput.canonicalTikTokURL("https://someone@www.tiktok.com/@a/video/12345")==nil)
        precondition(BusinessInput(link:"https://www.tiktok.com/@a/video/12345").valid)
        precondition(!BusinessInput(link:"https://www.tiktok.com/@a/video/12345").hasContent)
        precondition(BusinessInput(caption:"Compra prodotti e rivendili online").valid)
        precondition(BusinessInput(caption:"Un metodo",transcript:"Parlato",onScreenText:"Testo").evidenceLabel.contains("parlato"))
        let output="L0: \nL1: URL:\nL2: https://www.ebay.it/help/selling/fees?id=4822\nL3: Tariffe venditore\nL4: Una commissione per categoria."
        let pages=BusinessResearch.pages(from:[
            ["name":"browser.search","output":"L0: \nL1: URL:\nL2: https://exa.ai/search?q=foo"],
            ["name":"browser.open","output":output],
            ["name":"browser.open","output":output],
            ["name":"browser.open","output":"L0: \nL1: URL:\nL2: https://127.0.0.1/private\nL3: Fake"],
            ["name":"browser.open","output":"L0: \nL1: URL:\nL2: https://www.tiktok.com/@x/video/1\nL3: Video"]])
        precondition(pages.count==1 && pages[0].citation.valid && pages[0].citation.url.contains("ebay.it"))
        let report=BusinessReport(title:"Rivendita",summary:"Un metodo di rivendita",method:"Acquista e vendi",verdict:"da_verificare",why:"Mancano costi",claims:["Guadagno promesso"],risks:["Resi"],checks:["Leggi tariffe"],firstSteps:["Confronta prezzi venduti"],economics:"Prezzo meno costi e commissioni.",assumptions:["Prezzo ipotetico"],sources:pages.map(\.citation),researchStatus:"Fonte effettivamente aperta")
        precondition(report.valid)
        let decoded=try JSONDecoder().decode(BusinessReport.self,from:JSONEncoder().encode(report));precondition(decoded==report)
        var invalid=report;invalid.verdict="guadagno_garantito";precondition(!invalid.valid)
        let unknown=BusinessEconomics(sale:25,acquisition:10,variable:-1,fixed:-1,units:-1).summary
        precondition(unknown.contains("15,00") && unknown.contains("non si può calcolare"))
        let scenario=BusinessEconomics(sale:25,acquisition:10,variable:5,fixed:100,units:20).summary
        precondition(scenario.contains("10 vendite") && scenario.contains("100,00") && scenario.contains("Non è utile netto"))
        print("Business checks passed: canonical links, evidence levels, verified source provenance, report validation")
    }
}

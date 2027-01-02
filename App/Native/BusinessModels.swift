import Foundation

struct BusinessInput:Codable,Equatable {
    var link:String=""
    var caption:String=""
    var transcript:String=""
    var onScreenText:String=""
    var userNotes:String=""
    var visualEvidence:String=""
    var visualSampleCount:Int?=nil
    static func canonicalTikTokURL(_ raw:String)->URL? {
        let cleaned=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard (1...2048).contains(cleaned.utf8.count),var c=URLComponents(string:cleaned),c.scheme?.lowercased()=="https",
              let host=c.host?.lowercased(),["tiktok.com","www.tiktok.com","m.tiktok.com","vm.tiktok.com","vt.tiktok.com"].contains(host),
              c.user==nil,c.password==nil,c.port==nil || c.port==443 else{return nil}
        let short=host=="vm.tiktok.com" || host=="vt.tiktok.com"
        let path=c.path
        let full=path.range(of:"^/@[A-Za-z0-9_.-]+/video/[0-9]{5,30}/?$",options:.regularExpression) != nil
        let share=path.range(of:short ? "^/[A-Za-z0-9_-]{4,128}/?$":"^/t/[A-Za-z0-9_-]{4,128}/?$",options:.regularExpression) != nil
        guard short ? share : (full || share) else{return nil}
        c.scheme="https";c.host=host;c.port=nil;c.query=nil;c.fragment=nil
        return c.url
    }
    var evidenceLabel:String {
        let voice = !transcript.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        let screen = !onScreenText.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        if !visualEvidence.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
            let frames=visualSampleCount.map{" · \($0) fotogrammi"} ?? ""
            return (voice ? "Scene video e parlato" : "Scene video · parlato non disponibile")+frames
        }
        if voice && screen{return "Trascrizione parlato e testo a schermo"}
        if voice{return link.isEmpty ? "Trascrizione parlato" : "Analisi parziale · parlato, immagini non analizzate"}
        if screen{return "Testo a schermo (OCR)"}
        if !caption.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{return "Descrizione pubblica, video non analizzato"}
        if !userNotes.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{return "Descrizione dell’utente"}
        return "Solo link, contenuto non disponibile"
    }
    var hasDetailedEvidence:Bool {
        [transcript,onScreenText,userNotes,visualEvidence].contains{!$0.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}
    }
    var hasContent:Bool {
        [caption,transcript,onScreenText,userNotes,visualEvidence].contains{!$0.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}
    }
    var valid:Bool {
        let fields=[link,caption,transcript,onScreenText,userNotes,visualEvidence]
        let sensitivePrefixes=["gsk_","sk-or-v1-","ghp_","gho_","apify_api_"]
        return link.count<=2048 && (link.isEmpty || Self.canonicalTikTokURL(link) != nil) &&
            caption.count<=1600 && transcript.count<=16000 && onScreenText.count<=8000 && userNotes.count<=2400 && visualEvidence.count<=8000 && (visualSampleCount.map{(1...12).contains($0)} ?? true) &&
            (hasContent || Self.canonicalTikTokURL(link) != nil) &&
            !fields.contains{v in sensitivePrefixes.contains{v.lowercased().contains($0)}}
    }
    var payload:[String:String] {
        ["link":Self.canonicalTikTokURL(link)?.absoluteString ?? "","livello_fonte":evidenceLabel,"descrizione_pubblica":caption,"trascrizione":transcript,"testo_schermo":onScreenText,"note_utente":userNotes,"scene_video_campionate":visualEvidence]
    }
}

struct BusinessCitation:Codable,Equatable,Identifiable {
    var title:String
    var url:String
    var detail:String
    var id:String{url}
    var valid:Bool {
        guard !title.isEmpty,title.count<=200,detail.count<=300,url.count<=2000,
              let p=URLComponents(string:url),p.scheme=="https",let h=p.host,!h.isEmpty,h.contains("."),!url.lowercased().contains("gsk_"),!url.lowercased().contains("sk-or-v1-"),
              p.user==nil,p.password==nil,p.port==nil,!h.hasSuffix(".local"),!h.hasSuffix(".internal"),
              h.range(of:"^[0-9.]+$",options:.regularExpression)==nil else{return false}
        return true
    }
}

struct BusinessReport:Codable,Equatable {
    var title:String
    var summary:String
    var method:String
    var verdict:String
    var why:String
    var claims:[String]
    var risks:[String]
    var checks:[String]
    var firstSteps:[String]
    var economics:String
    var assumptions:[String]
    var sources:[BusinessCitation]
    var researchStatus:String
    var valid:Bool {
        let fields=[title,summary,method,verdict,why,economics,researchStatus]+claims+risks+checks+firstSteps+assumptions
        return (1...140).contains(title.count) && (1...1000).contains(summary.count) && (1...1000).contains(method.count) &&
            ["da_verificare","testabile","sconsigliato","insufficiente"].contains(verdict) && (1...1000).contains(why.count) && (1...1100).contains(economics.count) &&
            [claims,risks,checks,firstSteps,assumptions].allSatisfy{$0.count<=8 && $0.allSatisfy{(1...500).contains($0.count)}} &&
            sources.count<=4 && sources.allSatisfy(\.valid) && Set(sources.map(\.url)).count==sources.count &&
            !researchStatus.isEmpty && researchStatus.count<=240 &&
            !fields.contains{let x=$0.lowercased();return x.contains("gsk_") || x.contains("sk-or-v1-") || x.contains("ghp_") || x.contains("apify_api_")}
    }
}

/// URLs are only accepted when the browser tool actually opened the page.
/// No model-generated links are promoted to verified source status.
enum BusinessResearch {
    struct Page:Equatable {
        let citation:BusinessCitation
        let excerpts:String
    }
    static func exactTikTokText(from tools:[[String:Any]],link:URL)->String? {
        // Short links cannot establish the exact ID without an observed
        // redirect. The public page resolver handles those first.
        guard let id=link.path.split(separator:"/").last,link.path.contains("/video/") else{return nil}
        for tool in tools {
            guard tool["name"] as? String=="browser.open",let output=tool["output"] as? String,output.count<=250000 else{continue}
            let lines=output.split(separator:"\n",omittingEmptySubsequences:false).map(String.init)
            guard let marker=lines.prefix(8).firstIndex(where:{$0.trimmingCharacters(in:.whitespaces).hasSuffix(": URL:")}),marker+1<lines.count,
                  let colon=lines[marker+1].firstIndex(of:":") else{continue}
            let address=String(lines[marker+1][lines[marker+1].index(after:colon)...]).trimmingCharacters(in:.whitespacesAndNewlines)
            guard let source=BusinessInput.canonicalTikTokURL(address),source.path.contains("/video/"),source.path.split(separator:"/").last==id else{continue}
            let body=lines.dropFirst(marker+2).map{line->String in
                guard let i=line.firstIndex(of:":") else{return line}
                return String(line[line.index(after:i)...]).trimmingCharacters(in:.whitespacesAndNewlines)
            }.filter{!$0.isEmpty}
            let useful=body.filter{line in
                let l=line.lowercased()
                // Explicit description / caption only, no generic page chrome.
                return l.hasPrefix("description:") || l.hasPrefix("caption:") || l.hasPrefix("video description:") || l.hasPrefix("descrizione:")
            }.joined(separator:"\n")
            if useful.count>=24,!useful.lowercased().contains("gsk_"){return String(useful.prefix(1600))}
        }
        return nil
    }
    static func pages(from tools:[[String:Any]])->[Page] {
        var seen:Set<String>=[],result:[Page]=[]
        for tool in tools {
            guard result.count<3,tool["name"] as? String=="browser.open",let output=tool["output"] as? String,output.count<=250000 else{continue}
            // Browser output has an explicit non-model URL header: "L1: URL:" then "L2: https://...".
            let lines=output.split(separator:"\n",omittingEmptySubsequences:false).map(String.init)
            guard let marker=lines.prefix(8).firstIndex(where:{$0.trimmingCharacters(in:.whitespaces).hasSuffix(": URL:")}),marker+1<lines.count,
                  let colon=lines[marker+1].firstIndex(of:":") else{continue}
            var web=String(lines[marker+1][lines[marker+1].index(after:colon)...]).trimmingCharacters(in:.whitespacesAndNewlines)
            guard var components=URLComponents(string:web),let host=components.host?.lowercased(),
                  !host.hasSuffix("tiktok.com"),!host.hasSuffix("exa.ai"),!host.hasSuffix("youtube.com") else{continue}
            components.fragment=nil;web=components.url?.absoluteString ?? ""
            let rawTitle=marker+2<lines.count ? lines[marker+2]:""
            let title=rawTitle.firstIndex(of:":").map {String(rawTitle[rawTitle.index(after:$0)...]).trimmingCharacters(in:.whitespacesAndNewlines)} ?? host
            let source=BusinessCitation(title:String((title.isEmpty ? host:title).prefix(200)),url:web,detail:"Pagina effettivamente aperta dallo strumento di ricerca. Controlla la fonte originale prima di agire.")
            guard source.valid,!seen.contains(web) else{continue}
            seen.insert(web)
            var excerpt=String(lines.dropFirst(min(marker+3,lines.count)).joined(separator:"\n").prefix(1600))
            let keywords=["fee","cost","commission","tariff","price","pricing","policy","restric","terms","refund","return","profit","€","eur","domanda","vendit","prezz","rimbors","condizion","tass","obblig","regol","market","seller"]
            let relevant=lines.dropFirst(min(marker+3,lines.count)).filter{line in let lower=line.lowercased();return keywords.contains{lower.contains($0)}}.map{String($0.prefix(350))}
            if !relevant.isEmpty{excerpt += "\nEstratti pertinenti:\n"+String(relevant.prefix(22).joined(separator:"\n").prefix(700))}
            result.append(Page(citation:source,excerpts:excerpt))
        }
        return result
    }
}

/// All values are illustrative model-extracted inputs, not verified earnings.
/// -1 means missing. Math is deterministic and never treats unknown costs as zero.
struct BusinessEconomics {
    let sale:Double
    let acquisition:Double
    let variable:Double
    let fixed:Double
    let units:Double
    private func known(_ x:Double)->Bool{x.isFinite && x>=0 && x<=1_000_000}
    private func euros(_ x:Double)->String{String(format:"%.2f",locale:Locale(identifier:"it_IT"),x)+" €"}
    var summary:String {
        var lines:[String]=[]
        guard known(sale),known(acquisition),sale>0 else{return "Dati insufficienti per stimare il margine. Verifica prezzo realmente venduto, costi di acquisto, spedizione, commissioni, resi, pubblicità e imposte. Ricavo = prezzo × vendite; utile = ricavo meno tutti i costi."}
        let spread=sale-acquisition
        lines.append("Scenario indicativo per unità: vendita \(euros(sale)), acquisto \(euros(acquisition)), differenza \(euros(spread)) prima di commissioni, spedizioni, resi, lavoro e imposte.")
        guard known(variable) else{lines.append("Altri costi per vendita ignoti: non si può calcolare utile né pareggio.");return lines.joined(separator:" ")}
        let margin=spread-variable
        lines.append("Con altri costi ipotizzati di \(euros(variable)), contributo per vendita \(euros(margin)) prima dei costi fissi, del lavoro e delle imposte.")
        if known(fixed),margin>0{let breakeven=ceil(fixed/margin);if breakeven.isFinite,breakeven<=1_000_000{lines.append("Pareggio teorico su costi fissi di \(euros(fixed)): \(Int(breakeven)) vendite.")}}
        else if margin<=0{lines.append("Con queste ipotesi il margine non copre gli altri costi.")}
        if known(units),units>0,units.rounded()==units,units<=10000,known(fixed){
            lines.append("Per \(Int(units)) vendite ipotetiche: ricavi \(euros(sale*units)); contributo dopo costi indicati \(euros(margin*units-fixed)). Non è utile netto.")
        }
        lines.append("Valori da verificare; nessun guadagno garantito.")
        return String(lines.joined(separator:" ").prefix(1100))
    }
}

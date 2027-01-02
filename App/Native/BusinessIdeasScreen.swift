import SwiftUI
import PhotosUI
import CoreTransferable
import UniformTypeIdentifiers
import Foundation

private enum BusinessSection:String,CaseIterable {case new="Nuova analisi",history="Archivio"}
private enum BusinessScreenIssue:LocalizedError {
    case videoUnavailable,videoLarge,invalidLink,invalidReport
    var errorDescription:String? {
        switch self{
        case .videoUnavailable:return "Non riesco ad accedere al video. Sceglilo di nuovo o usa File."
        case .videoLarge:return "Il video supera 250 MB. Importa una registrazione più breve."
        case .invalidLink:return "Inserisci un link HTTPS di TikTok."
        case .invalidReport:return "La risposta non contiene una valutazione utilizzabile. Riprova."
        }
    }
}

/// A temporary file lease only for the PhotosPicker handoff; no original video
/// enters the idea archive. Explicit cleanup and deinit cover cancellation.
private final class BusinessVideoLease:@unchecked Sendable {
    let url:URL
    init(_ url:URL){self.url=url}
    func cleanup(){try? FileManager.default.removeItem(at:url)}
    deinit{cleanup()}
}
private struct BusinessPickedVideo:Transferable {
    let lease:BusinessVideoLease
    static var transferRepresentation:some TransferRepresentation {
        FileRepresentation(contentType:.movie){ movie in
            SentTransferredFile(movie.lease.url)
        } importing:{ received in
            let values=try received.file.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
            guard values.isRegularFile==true,let size=values.fileSize,size>0 else{throw BusinessScreenIssue.videoUnavailable}
            guard size<=250*1024*1024 else{throw BusinessScreenIssue.videoLarge}
            let ext=received.file.pathExtension.lowercased()
            let safeExt=["mov","mp4","m4v"].contains(ext) ? ext:"mov"
            let temp=FileManager.default.temporaryDirectory.appendingPathComponent("AuraBusiness-"+UUID().uuidString+"."+safeExt)
            let lease=BusinessVideoLease(temp)
            try FileManager.default.copyItem(at:received.file,to:temp)
            return Self(lease:lease)
        }
    }
}

@MainActor struct BusinessIdeasScreen:View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.dynamicTypeSize) private var dynamicType
    @StateObject private var library=BusinessIdeaLibrary()
    @State private var section:BusinessSection = .new
    @State private var link=""
    @State private var caption=""
    @State private var transcript=""
    @State private var onScreenText=""
    @State private var notes=""
    @State private var author=""
    @State private var videoStatus=""
    @State private var research=true
    @State private var evidenceOpen=false
    @State private var pickerItem:PhotosPickerItem?
    @State private var importFile=false
    @State private var pendingPhoto:PhotosPickerItem?
    @State private var pendingFile:URL?
    @State private var confirmVideo=false
    @State private var task:Task<Void,Never>?
    @State private var requestID:UUID?
    @State private var operation:String?
    @State private var issue:String?
    @State private var report:BusinessReport?
    @State private var reportEvidence=""
    @State private var reportLink=""
    @State private var savedID:UUID?
    @State private var deleteCandidate:BusinessSavedRecord?
    @State private var apifyConnected=BusinessApifyCredential.read() != nil
    @State private var apifySetup=false
    @State private var newApifyKey=""
    @State private var apifySetupIssue:String?
    @State private var apifyValidating=false
    private var input:BusinessInput {
        BusinessInput(link:link.trimmingCharacters(in:.whitespacesAndNewlines),
                      caption:caption,transcript:transcript,onScreenText:onScreenText,userNotes:notes)
    }
    private var available:Bool {ForgePersonalAI.isConfigured}
    private var busy:Bool {operation != nil}
    var body:some View {
        VStack(alignment:.leading,spacing:15){
            if let report=report{
                reportView(report)
            }else{
                Picker("Sezione",selection:$section){
                    ForEach(BusinessSection.allCases,id:\.self){Text($0.rawValue).tag($0)}
                }.pickerStyle(.segmented).disabled(busy).accessibilityIdentifier("business.section")
                if section == .new{form}else{history}
            }
        }
        .onChange(of:pickerItem){item in
            guard let item=item else{return}
            pickerItem=nil
            pendingPhoto=item;pendingFile=nil;confirmVideo=true
        }
        .fileImporter(isPresented:$importFile,allowedContentTypes:[.movie]){result in
            switch result{
            case .success(let url):pendingFile=url;pendingPhoto=nil;confirmVideo=true
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError{issue="Non riesco ad accedere a quel file."}
            }
        }
        .alert("Trascrivere il video?",isPresented:$confirmVideo){
            Button("Estrai e trascrivi"){
                if let url=pendingFile{importLocalVideo(url)}
                else if let item=pendingPhoto{importPhotoVideo(item)}
                pendingPhoto=nil;pendingFile=nil
            }
            Button("Annulla",role:.cancel){pendingPhoto=nil;pendingFile=nil}
        }message:{Text("Il testo nei fotogrammi è riconosciuto sul telefono. Una copia temporanea dell’audio sarà inviata a Groq per la trascrizione. Non verrà salvato il video originale.")}
        .confirmationDialog("Eliminare questa valutazione?",isPresented:Binding(get:{deleteCandidate != nil},set:{if !$0{deleteCandidate=nil}}),titleVisibility:.visible){
            Button("Elimina",role:.destructive){
                if let record=deleteCandidate { _=library.remove(record.id);if savedID==record.id{savedID=nil} }
                deleteCandidate=nil
            }
            Button("Annulla",role:.cancel){deleteCandidate=nil}
        }
        .sheet(isPresented:$apifySetup,onDismiss:{newApifyKey="";apifySetupIssue=nil}){
            VStack(alignment:.leading,spacing:16){
                Text("Collega analisi video").font(.title2.bold())
                Text("Una sola volta. Usa un account Apify Free: nessun abbonamento o carta. La chiave viene salvata nel portachiavi di iPhone, non condivisa con Groq.").font(.subheadline)
                Link("Apri integrazioni Apify",destination:URL(string:"https://console.apify.com/settings/integrations")!)
                SecureField("Token API Apify",text:$newApifyKey).textInputAutocapitalization(.never).autocorrectionDisabled().padding(12).background(obsidian,in:RoundedRectangle(cornerRadius:11))
                if let failure=apifySetupIssue{Text(failure).font(.footnote).foregroundColor(.orange)}
                Button(apifyValidating ? "Verifico…" : "Collega e verifica"){connectApify()}.buttonStyle(ForgeButtonStyle(primary:true)).disabled(apifyValidating || !BusinessApifyCredential.valid(newApifyKey.trimmingCharacters(in:.whitespacesAndNewlines)))
                if apifyConnected {
                    Button("Disconnetti",role:.destructive){BusinessApifyCredential.remove();apifyConnected=false;apifySetup=false}
                }
                Button("Chiudi"){apifySetup=false}.disabled(apifyValidating)
                Spacer(minLength:0)
            }.padding(24).foregroundColor(.white).background(obsidian)
            .interactiveDismissDisabled(apifyValidating)
        }
        .onDisappear{cancelOperation();pendingFile=nil;pendingPhoto=nil}
    }
    private var form:some View{
        VStack(alignment:.leading,spacing:14){
            ForgeCard(accent:true){
                VStack(alignment:.leading,spacing:8){
                    Image(systemName:"lightbulb.max.fill").font(.system(size:33)).foregroundColor(acid)
                    Text("Dall’idea al piano.").font(.title2.bold())
                    Text("Una valutazione dei metodi di guadagno che trovi online, con costi, rischi e controlli da fare.").font(.subheadline).foregroundColor(subtle).fixedSize(horizontal:false,vertical:true)
                }
            }
            if let operation=operation{
                HStack(spacing:8){
                    ProgressView().tint(acid)
                    Text(operation).font(.footnote.weight(.semibold))
                    Spacer(minLength:0)
                    Button("Annulla"){cancelOperation()}.foregroundColor(acid).font(.footnote)
                }.padding(9).background(panel,in:RoundedRectangle(cornerRadius:10))
            }
            ForgeCard{
                VStack(alignment:.leading,spacing:10){
                    Label("Link TikTok",systemImage:"link").font(.headline)
                    TextField("https://www.tiktok.com/…",text:bounded($link,limit:2048))
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(12).background(obsidian,in:RoundedRectangle(cornerRadius:11))
                        .accessibilityLabel("Link TikTok").accessibilityIdentifier("business.link")
                        .disabled(busy)
                    if !link.isEmpty && BusinessInput.canonicalTikTokURL(link)==nil{
                        Text("Usa un link HTTPS di TikTok.").font(.caption).foregroundColor(.orange)
                    }
                    Button{analyze()}label:{
                        HStack(spacing:8){
                            if busy{ProgressView().tint(.black)}else{Image(systemName:"sparkles")}
                            Text(link.isEmpty && input.hasContent ? "Analizza l’idea" : "Analizza il link")
                        }
                    }.buttonStyle(ForgeButtonStyle(primary:true))
                     .disabled(busy || !input.valid || !available)
                     .accessibilityIdentifier("business.analyze")
                    Text("Il servizio legge scene e parlato dei video pubblicamente accessibili. L’analisi può richiedere alcuni minuti. Nessun salvataggio manuale.").font(.caption).foregroundColor(subtle)
                    if !apifyConnected {
                        Button("Collega analisi video"){apifySetup=true}.font(.caption.weight(.semibold)).foregroundColor(acid).disabled(busy)
                    }else{
                        Button("Analisi video collegata"){apifySetup=true}.font(.caption).foregroundColor(subtle).disabled(busy)
                    }
                }
            }
            DisclosureGroup("Altre fonti (facoltative)",isExpanded:$evidenceOpen){
            ForgeCard{
                VStack(alignment:.leading,spacing:10){
                    Label("Video o registrazione",systemImage:"video").font(.headline)
                    let layout=dynamicType.isAccessibilitySize ? AnyLayout(VStackLayout(spacing:8)):AnyLayout(HStackLayout(spacing:8))
                    layout{
                        PhotosPicker(selection:$pickerItem,matching:.videos,photoLibrary:.shared()){
                            Label("Foto",systemImage:"photo.on.rectangle").font(.subheadline.weight(.semibold))
                        }.buttonStyle(ForgeButtonStyle()).disabled(busy).accessibilityIdentifier("business.importPhotos")
                        Button{importFile=true}label:{Label("File",systemImage:"folder").font(.subheadline.weight(.semibold))}
                            .buttonStyle(ForgeButtonStyle()).disabled(busy).accessibilityIdentifier("business.importFile")
                    }
                    if !videoStatus.isEmpty{
                        HStack(alignment:.top,spacing:8){
                            Image(systemName:"checkmark.circle.fill").foregroundColor(acid)
                            Text(videoStatus).font(.footnote).foregroundColor(subtle)
                        }
                    }else{
                        Text("Puoi scegliere una registrazione dello schermo o un video salvato. Il file originale non viene aggiunto all’archivio.").font(.caption).foregroundColor(subtle)
                    }
                    DisclosureGroup("Didascalia, parlato e testo"){
                        VStack(alignment:.leading,spacing:8){
                            evidenceField("Didascalia",hint:"Incolla o correggi la descrizione",value:bounded($caption,limit:1600),id:"business.caption",lines:2...4)
                            evidenceField("Trascrizione",hint:"Parlato del video",value:bounded($transcript,limit:16000),id:"business.transcript",lines:3...7)
                            evidenceField("Testo a schermo",hint:"Scritture e sottotitoli (campionati)",value:bounded($onScreenText,limit:8000),id:"business.ocr",lines:2...6)
                            Text("Puoi correggere eventuali errori di riconoscimento prima dell’analisi.").font(.caption).foregroundColor(subtle)
                        }.padding(.top,8)
                    }.tint(acid).font(.subheadline.weight(.medium))
                }
            }
            ForgeCard{
                VStack(alignment:.leading,spacing:11){
                    Text("Cosa vuoi capire?").font(.headline)
                    TextField("Es. quanto costa iniziare, come si trovano clienti…",text:bounded($notes,limit:2400),axis:.vertical)
                        .lineLimit(3...5).padding(12).background(obsidian,in:RoundedRectangle(cornerRadius:11))
                        .accessibilityLabel("Note sull’idea").accessibilityIdentifier("business.notes").disabled(busy)
                    Toggle(isOn:$research){
                        VStack(alignment:.leading,spacing:3){
                            Text("Ricerca online").font(.subheadline.weight(.semibold))
                            Text("Richiede una chiamata AI in più per cercare fonti, se disponibile.").font(.caption).foregroundColor(subtle)
                        }
                    }.tint(acid).disabled(busy)
                }
            }
            }.tint(acid)
            if let issue=issue{Label(issue,systemImage:"exclamationmark.triangle").font(.footnote).foregroundColor(.orange)}
            if !available{Text("Assistente non disponibile al momento. Puoi preparare l’idea e leggerne le fonti.").font(.caption).foregroundColor(subtle)}
            if !input.valid && !link.isEmpty{
                Text("Controlla il link TikTok.").font(.caption).foregroundColor(subtle)
            }
            Text("Toccando Analizza invii il link e le informazioni pubbliche al servizio AI. Non inserire dati personali, password o informazioni di pagamento. Nessuna spesa o operazione finanziaria viene effettuata.").font(.caption).foregroundColor(subtle)
        }
    }
    private func evidenceField(_ title:String,hint:String,value:Binding<String>,id:String,lines:ClosedRange<Int>)->some View {
        VStack(alignment:.leading,spacing:4){
            Text(title).font(.caption).foregroundColor(subtle)
            TextField(hint,text:value,axis:.vertical).font(.subheadline).lineLimit(lines)
                .padding(10).background(obsidian,in:RoundedRectangle(cornerRadius:10))
                .accessibilityLabel(title).accessibilityIdentifier(id).disabled(busy)
        }
    }
    private func bounded(_ value:Binding<String>,limit:Int)->Binding<String>{
        Binding(get:{value.wrappedValue},set:{value.wrappedValue=String($0.prefix(limit))})
    }
    private var history:some View {
        VStack(alignment:.leading,spacing:12){
            Text("Valutazioni salvate").font(.title2.bold())
            Text("Solo i resoconti, sul dispositivo. Esporta quelli importanti per conservarli altrove.").font(.footnote).foregroundColor(subtle)
            if let issue=library.issue{Label(issue,systemImage:"exclamationmark.triangle").font(.caption).foregroundColor(.orange)}
            if library.records.isEmpty {
                ForgeCard{
                    VStack(alignment:.leading,spacing:8){
                        Label("Nessuna valutazione salvata",systemImage:"tray").font(.headline)
                        Text("Analizza un’idea e salvala per riprenderla più avanti.").font(.subheadline).foregroundColor(subtle)
                    }
                }
            }
            ForEach(library.records){record in
                Button{open(record)}label:{ForgeCard{
                    VStack(alignment:.leading,spacing:8){
                        HStack{
                            Text(verdictTitle(record.report.verdict)).font(.caption.weight(.bold)).foregroundColor(verdictColor(record.report.verdict))
                            Spacer()
                            Text(record.createdAt.formatted(date:.abbreviated,time:.omitted)).font(.caption2).foregroundColor(subtle)
                        }
                        Text(record.report.title).font(.headline).fixedSize(horizontal:false,vertical:true)
                        Text(record.evidenceLabel).font(.caption).foregroundColor(subtle)
                        Text(record.report.summary).font(.subheadline).foregroundColor(subtle).lineLimit(2)
                    }
                }}.buttonStyle(.plain)
                 .contextMenu{Button("Elimina",role:.destructive){deleteCandidate=record}.disabled(library.readOnly)}
            }
        }
    }
    private func reportView(_ r:BusinessReport)->some View{
        VStack(alignment:.leading,spacing:15){
            Button{
                withAnimation(reduce ? nil:.easeOut(duration:0.2)){report=nil;issue=nil}
            }label:{Label("Indietro alle idee",systemImage:"chevron.left").font(.subheadline.weight(.semibold)).foregroundColor(acid)}.buttonStyle(.plain)
            ForgeCard(accent:true){
                VStack(alignment:.leading,spacing:11){
                    Text(verdictTitle(r.verdict).uppercased()).font(.caption.weight(.bold)).tracking(0.7)
                        .foregroundColor(verdictColor(r.verdict))
                    Text(r.title).font(.system(size:28,weight:.bold,design:.default)).fixedSize(horizontal:false,vertical:true)
                    Text(r.why).font(.subheadline).foregroundColor(subtle)
                    Divider().overlay(rule)
                    Label(reportEvidence,systemImage:"doc.text.magnifyingglass").font(.caption).foregroundColor(subtle)
                }
            }
            textCard("In breve",r.summary,icon:"text.alignleft")
            textCard("Come funziona",r.method,icon:"gearshape.2")
            ForgeCard{
                VStack(alignment:.leading,spacing:11){
                    Label("Costi e fattibilità",systemImage:"eurosign.circle").font(.headline)
                    Text(r.economics).font(.subheadline)
                    bulletRows(r.assumptions)
                }
            }
            listCard("Affermazioni da controllare",r.claims,icon:"text.bubble")
            listCard("Rischi",r.risks,icon:"exclamationmark.triangle",tint:.orange)
            listCard("Verifiche da fare",r.checks,icon:"checkmark.shield")
            listCard("Primi passi",r.firstSteps,icon:"list.number",numbered:true)
            ForgeCard{
                VStack(alignment:.leading,spacing:11){
                    Label("Ricerca e fonti",systemImage:"magnifyingglass").font(.headline)
                    Text("Stato: "+r.researchStatus.replacingOccurrences(of:"_",with:" ")).font(.footnote).foregroundColor(subtle)
                    if r.sources.isEmpty{Text("Nessuna fonte verificata allegata. L’idea resta da controllare.").font(.footnote).foregroundColor(.orange)}
                    ForEach(Array(r.sources.enumerated()),id:\.offset){_,source in
                        VStack(alignment:.leading,spacing:5){
                            if let url=URL(string:source.url),url.scheme?.lowercased()=="https"{
                                Link(destination:url){Label(source.title,systemImage:"arrow.up.right.square").font(.subheadline.weight(.semibold)).foregroundColor(acid)}
                            }else{Text(source.title).font(.subheadline.weight(.semibold))}
                            Text(source.detail).font(.caption).foregroundColor(subtle)
                        }.padding(.vertical,4)
                    }
                }
            }
            Text("È una valutazione informativa, non una promessa di guadagno. Verifica costi, leggi, domanda reale e condizioni prima di spendere.").font(.caption).foregroundColor(subtle)
            if let notice=library.issue{Text(notice).font(.caption).foregroundColor(.orange)}
            Button{
                savedID=library.save(r,evidence:reportEvidence,link:reportLink)
            }label:{Label(savedID==nil ? "Salva valutazione":"Valutazione salvata",systemImage:savedID==nil ? "bookmark":"checkmark.circle.fill")}
                .buttonStyle(ForgeButtonStyle(primary:true)).disabled(savedID != nil || library.readOnly)
                .accessibilityIdentifier("business.save")
            ShareLink(item:brief(r)){
                Label("Esporta brief",systemImage:"square.and.arrow.up")
            }.buttonStyle(ForgeButtonStyle())
            ForgeCard{
                VStack(alignment:.leading,spacing:9){
                    Label("Brain",systemImage:"brain.head.profile").font(.headline)
                    Text("Il collegamento agli agenti non è ancora attivo. Esporta il brief quando vuoi assegnare questa idea in futuro.").font(.footnote).foregroundColor(subtle)
                    Button("Assegna a Brain"){}.buttonStyle(ForgeButtonStyle()).disabled(true).opacity(0.55)
                }
            }
            if let savedID=savedID,let record=library.records.first(where:{$0.id==savedID}){
                Button("Elimina valutazione",role:.destructive){deleteCandidate=record}.font(.footnote).foregroundColor(subtle)
            }
        }.accessibilityIdentifier("business.report")
    }
    private func textCard(_ title:String,_ body:String,icon:String)->some View {
        ForgeCard{VStack(alignment:.leading,spacing:9){Label(title,systemImage:icon).font(.headline);Text(body).font(.subheadline).fixedSize(horizontal:false,vertical:true)}}
    }
    @ViewBuilder private func bulletRows(_ values:[String],numbered:Bool=false,tint:Color=acid)->some View {
        ForEach(Array(values.enumerated()),id:\.offset){index,value in
            HStack(alignment:.top,spacing:9){
                if numbered{Text("\(index+1).").font(.subheadline.bold()).foregroundColor(tint).frame(width:24,alignment:.leading)}
                else{Circle().fill(tint).frame(width:5,height:5).padding(.top,7)}
                Text(value).font(.subheadline).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
    @ViewBuilder private func listCard(_ title:String,_ values:[String],icon:String,tint:Color=acid,numbered:Bool=false)->some View {
        if !values.isEmpty{ForgeCard{
            VStack(alignment:.leading,spacing:10){Label(title,systemImage:icon).font(.headline).foregroundColor(tint);bulletRows(values,numbered:numbered,tint:tint)}
        }}
    }
    private func verdictTitle(_ value:String)->String{
        switch value{
        case "testabile":return "Testabile"
        case "sconsigliato":return "Sconsigliato"
        case "insufficiente":return "Informazioni insufficienti"
        default:return "Da verificare"
        }
    }
    private func verdictColor(_ value:String)->Color{
        switch value{case "testabile":return acid;case "sconsigliato":return subtle;case "insufficiente":return subtle;default:return .orange}
    }
    private func brief(_ r:BusinessReport)->String{
        var lines=["AURAFORGE · BRIEF BUSINESS",r.title,"Esito: "+verdictTitle(r.verdict),"Evidenza: "+reportEvidence]
        if let source=BusinessLocalArchive.safeSource(reportLink){lines.append("Link: "+source)}
        lines += ["","Motivo: "+r.why,"","Sintesi: "+r.summary,"","Metodo: "+r.method,"","Costi e fattibilità: "+r.economics]
        for (title,items) in [("Ipotesi",r.assumptions),("Affermazioni",r.claims),("Rischi",r.risks),("Verifiche",r.checks),("Primi passi",r.firstSteps)]{
            if !items.isEmpty{lines += ["",title];lines += items.enumerated().map{"\($0.offset+1). "+$0.element}}
        }
        lines += ["","Ricerca: "+r.researchStatus]
        for source in r.sources{lines.append(source.title+" — "+source.url+" — "+source.detail)}
        lines += ["","Valutazione informativa; nessuna garanzia di ricavi, operazione o assegnazione eseguita."]
        return lines.joined(separator:"\n")
    }
    private func open(_ item:BusinessSavedRecord){
        reportEvidence=item.evidenceLabel;reportLink=item.sourceURL ?? "";savedID=item.id
        withAnimation(reduce ? nil:.easeOut(duration:0.2)){report=item.report}
    }
    private func fetchMetadata(){
        guard BusinessInput.canonicalTikTokURL(link) != nil else{issue=BusinessScreenIssue.invalidLink.localizedDescription;return}
        let request=link.trimmingCharacters(in:.whitespacesAndNewlines)
        perform("Leggo il link…",fallback:"Descrizione non accessibile. Incolla il testo o importa il video."){id in
            let metadata=try await BusinessMedia.tiktokMetadata(url:request)
            try check(id)
            if BusinessInput.canonicalTikTokURL(metadata.canonicalURL) != nil{link=String(metadata.canonicalURL.prefix(2048))}
            // Don't discard a manually entered description if a provider has none.
            if !metadata.caption.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{
                caption=String(metadata.caption.prefix(1600));evidenceOpen=true
            }else{issue="La descrizione non è disponibile. Puoi aggiungere la trascrizione o importare il video."}
            author=String(metadata.author.prefix(120))
        }
    }
    private func importLocalVideo(_ url:URL){
        perform("Estraggo il testo…",fallback:"Video non leggibile. Prova con un filmato più corto o incolla la trascrizione."){id in
            let access=url.startAccessingSecurityScopedResource()
            defer{if access{url.stopAccessingSecurityScopedResource()}}
            let evidence=try await BusinessMedia.readVideo(url:url)
            try check(id);apply(evidence)
        }
    }
    private func importPhotoVideo(_ item:PhotosPickerItem){
        perform("Estraggo il testo…",fallback:"Non riesco a leggere quel video. Prova da File o usa una clip più corta."){id in
            guard let picked=try await item.loadTransferable(type:BusinessPickedVideo.self) else{throw BusinessScreenIssue.videoUnavailable}
            defer{picked.lease.cleanup()}
            try check(id)
            let evidence=try await BusinessMedia.readVideo(url:picked.lease.url)
            try check(id);apply(evidence)
        }
    }
    private func apply(_ value:BusinessVideoEvidence){
        // Extracted evidence can always be reviewed and corrected. No raw clip saved.
        transcript=String(value.transcript.prefix(16000))
        onScreenText=String(value.onScreenText.prefix(8000))
        let seconds=value.duration.isFinite ? Int(max(0,min(86400,value.duration))):0
        if transcript.isEmpty && onScreenText.isEmpty {
            videoStatus="Video letto (\(seconds) s), ma nessun testo riconosciuto."
            issue="Aggiungi nelle note quello che viene spiegato nel video."
        }else{
            videoStatus="Video letto · \(seconds) s · "+(value.audioAvailable ? "audio presente":"audio non disponibile")
            evidenceOpen=true
        }
    }
    private func analyze(){
        let initial=input,online=research
        guard initial.valid,available else{return}
        perform(initial.link.isEmpty ? "Valuto l’idea…" : "Leggo il link…",fallback:"L’analisi non è disponibile. Riprova tra poco."){id in
            var request=initial
            if !request.link.isEmpty {
                // A video link is not evidence. Request timed visual descriptions
                // and speech instead of substituting a caption or user notes.
                guard let key=BusinessApifyCredential.read() else {
                    apifySetup=true
                    return
                }
                operation="Analizzo scene e parlato… può richiedere alcuni minuti"
                let video=try await BusinessApify.analyze(link:request.link,key:key)
                try check(id)
                request=video.applying(to:request)
            }
            operation="Valuto l’idea…"
            let value=try await ForgePersonalAI.analyzeBusiness(request,research:online)
            try check(id)
            guard value.valid else{throw BusinessScreenIssue.invalidReport}
            reportEvidence=request.evidenceLabel;reportLink=request.link;savedID=nil
            withAnimation(reduce ? nil:.easeOut(duration:0.24)){report=value}
        }
    }
    private func connectApify(){
        guard !apifyValidating else{return}
        let key=newApifyKey.trimmingCharacters(in:.whitespacesAndNewlines)
        apifyValidating=true;apifySetupIssue=nil
        Task{@MainActor in
            defer{apifyValidating=false}
            do{
                try await BusinessApify.validate(key:key)
                try BusinessApifyCredential.save(key)
                apifyConnected=true;newApifyKey="";apifySetup=false
                if input.valid && !input.link.isEmpty && available{analyze()}
            }catch{
                apifySetupIssue=(error as? BusinessApifyIssue)?.localizedDescription ?? "Impossibile verificare il collegamento."
            }
        }
    }
    private func check(_ id:UUID)throws{
        try Task.checkCancellation()
        guard requestID==id else{throw CancellationError()}
    }
    private func perform(_ label:String,fallback:String,work:@escaping @MainActor (UUID) async throws->Void){
        guard !busy else{return}
        let id=UUID();requestID=id;operation=label;issue=nil
        task=Task{@MainActor in
            defer{if requestID==id{requestID=nil;task=nil;operation=nil}}
            do{try await work(id)}
            catch is CancellationError{}
            catch{
                guard requestID==id else{return}
                issue=(error as? BusinessScreenIssue)?.localizedDescription ?? (error as? ForgeError)?.localizedDescription ?? (error as? BusinessApifyIssue)?.localizedDescription ?? fallback
            }
        }
    }
    private func cancelOperation(){
        task?.cancel();requestID=nil;task=nil;operation=nil
    }
}

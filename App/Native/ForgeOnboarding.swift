import SwiftUI
import UniformTypeIdentifiers

/// First launch is local, optional and preserves pre-existing history.
@MainActor struct ForgeOnboarding: View {
    @EnvironmentObject private var store:ForgeStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduce
    var editing=false
    @State private var step=0
    @State private var prefs=ForgePreferences()
    @State private var kcal=""
    @State private var protein=""
    @State private var carbs=""
    @State private var fat=""
    @State private var weight=""
    @State private var initialized=false
    @State private var error:String?
    @State private var importFile=false
    @State private var pending:ForgeState?
    @State private var confirmRestore=false
    @State private var connection=false
    var title:String { ["Il tuo spazio.","I tuoi obiettivi.","Il tuo allenamento.","Pronto a partire."][step] }
    private var validTargets: Nutrition? {
        guard let n=readNutrition(kcal,protein,carbs,fat),n.kcal>0 else{return nil}
        return n
    }
    private var validWeight:Bool {
        if weight.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{return true}
        guard let v=asDouble(weight) else{return false}
        return v.isFinite && (1...1000).contains(v)
    }
    var body:some View {
        VStack(spacing:0){
            HStack{
                Text("AuraForge").font(.title2.bold())
                Spacer()
                if editing {Button("Chiudi"){dismiss()}.foregroundColor(subtle)}
                else{Button("Più tardi"){finish(useCurrent:true)}.foregroundColor(subtle).accessibilityIdentifier("onboard.skip")}
            }.padding(.horizontal,22).padding(.top,18)
            HStack(spacing:5){ForEach(0..<4,id:\.self){i in Capsule().fill(i<=step ? acid:rule).frame(height:4)}}.padding(.horizontal,22).padding(.vertical,17).accessibilityLabel("Passaggio \(step+1) di 4")
            ScrollView {
                VStack(alignment:.leading,spacing:20){
                    Text("0\(step+1) / 04").font(.caption.monospaced().weight(.semibold)).foregroundColor(acid)
                    Text(title).font(.system(.largeTitle,design:.default).bold()).accessibilityAddTraits(.isHeader)
                    Group {
                        switch step {
                        case 0:intro
                        case 1:nutrition
                        case 2:training
                        default:review
                        }
                    }.id(step).transition(reduce ? .identity:.opacity.combined(with:.offset(y:6)))
                }.padding(.horizontal,22).padding(.bottom,22).frame(maxWidth:510)
            }.scrollDismissesKeyboard(.interactively).scrollIndicators(.hidden)
            VStack(spacing:10){
                Button(step == 3 ? (editing ? "Salva configurazione":"Entra in AuraForge"):"Continua"){advance()}.buttonStyle(ForgeButtonStyle(primary:true)).accessibilityIdentifier("onboard.next")
                if step>0{Button("Indietro"){move(step-1)}.font(.footnote.weight(.semibold)).foregroundColor(subtle).frame(minHeight:40)}
            }.padding(.horizontal,22).padding(.bottom,10).background(obsidian)
        }.background(obsidian.ignoresSafeArea())
        .onAppear{
            guard !initialized else{return}; initialized=true
            prefs=store.data.preferences ?? ForgePreferences(); loadTargets()
        }
        .sheet(isPresented:$connection){NavigationStack{ForgeConnectionScreen()}.preferredColorScheme(.dark).tint(acid)}
        .fileImporter(isPresented:$importFile,allowedContentTypes:[.json]){result in
            do{let url=try result.get();let access=url.startAccessingSecurityScopedResource();defer{if access{url.stopAccessingSecurityScopedResource()}};pending=try decodeArchive(ForgeArchiveImport.read(url));confirmRestore=true}catch{self.error=ForgeError.archive.localizedDescription}
        }
        .confirmationDialog("Ripristinare il backup?",isPresented:$confirmRestore,titleVisibility:.visible){
            Button("Ripristina",role:.destructive){if let value=pending,store.restore(value){prefs=store.data.preferences ?? ForgePreferences();loadTargets();if editing{dismiss()}}else{error=store.error ?? ForgeError.archive.localizedDescription};pending=nil}
            Button("Annulla",role:.cancel){pending=nil}
        }message:{Text("I dati locali saranno sostituiti. Viene conservata una copia di sicurezza.")}
        .alert("AuraForge",isPresented:Binding(get:{error != nil},set:{if !$0{error=nil}})){Button("OK",role:.cancel){error=nil}}message:{Text(error ?? "")}
    }
    private var intro:some View {
        VStack(alignment:.leading,spacing:14){
            ForgeCard(accent:true){HStack(spacing:15){Image(systemName:"bolt.circle.fill").font(.system(size:44)).foregroundColor(acid);VStack(alignment:.leading,spacing:5){Text("Obsidian").font(.title2.bold());Text("Pasti, palestra e soldi. Un solo posto.").font(.subheadline).foregroundColor(subtle)};Spacer(minLength:0)}}
            Text("Da dove vuoi iniziare?").font(.headline)
            ForEach(ForgeFocus.allCases){choice in choiceRow(choice.rawValue,icon:choice.symbol,selected:prefs.focus == choice){prefs.focus=choice}}
            if !editing {Button{importFile=true}label:{Label("Ho già un backup",systemImage:"square.and.arrow.down").frame(maxWidth:.infinity,minHeight:48)}.buttonStyle(ForgeButtonStyle())}
        }
    }
    private var nutrition:some View {
        VStack(alignment:.leading,spacing:16){
            Text("Personalizza i target che vuoi seguire. Puoi cambiarli in qualsiasi momento.").foregroundColor(subtle)
            ForgeCard(accent:true){HStack{Image(systemName:"fork.knife").font(.title2).foregroundColor(acid);Spacer();Text((validTargets.map{pretty($0.kcal,digits:0)} ?? "—")+" kcal").font(.title.bold().monospacedDigit())}}
            NutritionFields(kcal:$kcal,protein:$protein,carbs:$carbs,fat:$fat)
            if let n=validTargets{let implied=n.protein*4+n.carbs*4+n.fat*9;Label("I macro indicati equivalgono a circa \(pretty(implied,digits:0)) kcal. Il target energetico è separato.",systemImage:"info.circle").font(.footnote).foregroundColor(abs(implied-n.kcal)>200 ? .orange:subtle)}
            Text("Non sono prescrizioni nutrizionali automatiche. Puoi usare gli obiettivi già inseriti o quelli concordati con un professionista.").font(.caption).foregroundColor(subtle)
        }
    }
    private var training:some View {
        VStack(alignment:.leading,spacing:15){
            Text("Il tuo focus").font(.headline)
            ForEach(ForgeTrainingGoal.allCases){goal in choiceRow(goal.rawValue,icon:"scope",selected:prefs.trainingGoal == goal){prefs.trainingGoal=goal}}
            Text("Scheda preferita").font(.headline)
            Picker("Scheda",selection:$prefs.preferredPlan){ForEach(planNames,id:\.self){Text($0).tag($0)}}.pickerStyle(.segmented)
            if !editing {ForgeField(title:"Peso attuale · kg (facoltativo)",value:$weight,numeric:true)}
            Text("Le schede restano personalizzabili. Nessun dato va online durante la configurazione.").font(.caption).foregroundColor(subtle)
        }
    }
    private var review:some View {
        VStack(alignment:.leading,spacing:15){
            ForgeCard(accent:true){VStack(alignment:.leading,spacing:13){
                HStack{Image(systemName:"checkmark.seal.fill").foregroundColor(acid);Text("La tua dashboard").font(.headline);Spacer()}
                Text(prefs.focus.rawValue).font(.title2.bold())
                Text("\(pretty(validTargets?.kcal ?? store.data.targets.kcal,digits:0)) kcal · \(prefs.preferredPlan)").foregroundColor(subtle)
                Text(prefs.trainingGoal.rawValue).font(.footnote).foregroundColor(subtle)
            }}
            ForgeRow(symbol:"network",title:"Connessione AI",subtitle:ForgeConnection.active() == nil ? "Facoltativa · accesso al server privato":"Accesso privato configurato"){connection=true}
            Label("Backup locale automatico",systemImage:"lock.shield").foregroundColor(subtle).font(.subheadline)
            Text("Puoi attivare iCloud e gli avvisi di recupero in Profilo. L'AI si usa solo quando lo chiedi; l'app funziona anche offline.").foregroundColor(subtle).font(.footnote)
        }
    }
    private func choiceRow(_ label:String,icon:String,selected:Bool,action:@escaping()->Void)->some View {
        Button(action:action){HStack(spacing:12){Image(systemName:icon).font(.title3).foregroundColor(selected ? acid:subtle).frame(width:30);Text(label).font(.body.weight(.medium));Spacer();Image(systemName:selected ? "checkmark.circle.fill":"circle").foregroundColor(selected ? acid:subtle)}.padding(14).frame(minHeight:55).background(panel,in:RoundedRectangle(cornerRadius:15)).overlay(RoundedRectangle(cornerRadius:15).stroke(selected ? acid:rule,lineWidth:1))}.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
    }
    private func loadTargets(){let n=store.data.targets;kcal=inputNumber(n.kcal);protein=inputNumber(n.protein);carbs=inputNumber(n.carbs);fat=inputNumber(n.fat)}
    private func move(_ n:Int){withAnimation(reduce ? nil:.easeInOut(duration:0.22)){step=n}}
    private func advance(){if step==1 && validTargets==nil{error="Controlla calorie e macronutrienti.";return};if step==2 && !validWeight{error="Controlla il peso.";return};if step==3{finish()}else{move(step+1)}}
    private func finish(useCurrent:Bool=false){
        let targets=useCurrent ? store.data.targets:validTargets
        guard let targets=targets,useCurrent || validWeight else{error="Controlla gli obiettivi.";return}
        let chosen=useCurrent ? (store.data.preferences ?? ForgePreferences()):prefs
        if store.change({value in
            value.preferences=chosen;value.targets=targets
            if !editing && !useCurrent,let w=asDouble(weight),w>0,value.weights.isEmpty{value.weights.append(Weight(date:dateKey(),weight:w))}
        }){if editing{dismiss()}}else{error=store.error ?? ForgeError.archive.localizedDescription}
    }
}
/// Bound imports before allocating the entire file.
enum ForgeArchiveImport {
    static func read(_ url:URL)throws->Data {
        let handle=try FileHandle(forReadingFrom:url);defer{try? handle.close()}
        var result=Data()
        while let chunk=try handle.read(upToCount:65_536),!chunk.isEmpty{guard chunk.count < 50_000_000-result.count else{throw ForgeError.archive};result.append(chunk)}
        return result
    }
}

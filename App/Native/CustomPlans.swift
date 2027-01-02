import SwiftUI
import UIKit

@MainActor struct CustomPlansScreen:View {
    @EnvironmentObject var store:ForgeStore
    @State private var draft:CustomPlan?=nil
    var body:some View {
        if let plan=draft { PlanEditor(plan:plan,onCancel:{draft=nil},onSave:{p in if store.save(p){draft=nil}}) }
        else {
            Text("Le tue schede").font(.system(size:25,weight:.bold))
            Text("Crea una scheda da zero o duplica un programma. Ordine, serie, ripetizioni e recupero sono personalizzabili.").foregroundColor(subtle).font(.system(size:13))
            ForEach(store.data.customPlans ?? []){p in ForgeRow(symbol:"dumbbell",title:p.name,subtitle:"\(p.exercises.count) esercizi"){draft=p}}
            SaveButton(text:"Nuova scheda"){draft=CustomPlan(name:"",exercises:[])}
            Text("Duplica una scheda base").font(.system(size:20,weight:.semibold))
            ForEach(planNames,id:\.self){name in ForgeRow(symbol:"doc.on.doc",title:routineTitle(name),subtitle:"\(defaultExercises(name).count) esercizi"){draft=CustomPlan(name:routineTitle(name)+" personale",exercises:defaultExercises(name).map{e in var copy=e;copy.id=forgeID();return copy})}}
        }
    }
}
@MainActor struct PlanEditor:View {
    @EnvironmentObject var store:ForgeStore
    @State var plan:CustomPlan;let onCancel:()->Void;let onSave:(CustomPlan)->Void
    @State private var selectedAsset="";@State private var customName="";@State private var customMuscle=muscles[0];@State private var addCustom=false
    var body:some View {
        HStack{Button("Indietro",action:onCancel).foregroundColor(acid);Spacer();Text("Modifica scheda").fontWeight(.semibold)}
        ForgeField(title:"Nome scheda",value:$plan.name)
        ForEach($plan.exercises){$e in VStack(alignment:.leading,spacing:9){HStack{Text(e.name).fontWeight(.semibold);Spacer();Button{move(e.id,-1)}label:{Image(systemName:"arrow.up").frame(width:40,height:44)}.buttonStyle(.plain);Button{move(e.id,1)}label:{Image(systemName:"arrow.down").frame(width:40,height:44)}.buttonStyle(.plain);Button(role:.destructive){let id=e.id;plan.exercises.removeAll{$0.id==id}}label:{Image(systemName:"trash").foregroundColor(subtle).frame(width:40,height:44)}.buttonStyle(.plain)};Text(e.muscles.joined(separator:", ")).font(.system(size:12)).foregroundColor(subtle);Stepper("Serie: \(e.sets)",value:$e.sets,in:1...12);Stepper("Ripetizioni: \(e.reps)",value:$e.reps,in:1...100);Stepper("Recupero: \(e.rest)s",value:$e.rest,in:15...600,step:15);Divider().overlay(rule)}}
        Picker("Aggiungi esercizio",selection:$selectedAsset){Text("Scegli esercizio").tag("");ForEach(catalogue){e in Text(e.name).tag(e.asset)}}.pickerStyle(.menu)
        Button("Aggiungi dal catalogo"){if let e=catalogue.first(where:{$0.asset==selectedAsset}),plan.exercises.count<40{plan.exercises.append(PlannedExercise(name:e.name,asset:e.asset,muscles:e.active));selectedAsset=""}}.buttonStyle(ForgeButtonStyle()).disabled(selectedAsset.isEmpty || plan.exercises.count>=40)
        Button(addCustom ? "Annulla esercizio personalizzato":"+ Esercizio personalizzato"){addCustom.toggle()}.foregroundColor(acid)
        if addCustom{ForgeField(title:"Nome esercizio",value:$customName);Picker("Muscolo",selection:$customMuscle){ForEach(muscles,id:\.self){Text($0).tag($0)}};Button("Aggiungi esercizio"){let name=customName.trimmingCharacters(in:.whitespacesAndNewlines);guard !name.isEmpty,plan.exercises.count<40 else{return};plan.exercises.append(PlannedExercise(name:name,muscles:[customMuscle]));customName="";addCustom=false}.buttonStyle(ForgeButtonStyle())}
        SaveButton(text:"Salva scheda"){plan.name=plan.name.trimmingCharacters(in:.whitespacesAndNewlines);guard plan.valid else{store.error="Inserisci un nome diverso dalle schede base e almeno un esercizio valido.";return};onSave(plan)}
        if (store.data.customPlans ?? []).contains(where:{$0.id==plan.id}){DeleteButton(title:"Elimina scheda"){if store.change({$0.customPlans?.removeAll{$0.id==plan.id}}){onCancel()}}}
    }
    private func move(_ id:String,_ direction:Int){guard let i=plan.exercises.firstIndex(where:{$0.id==id}),plan.exercises.indices.contains(i+direction) else{return};plan.exercises.swapAt(i,i+direction)}
}
struct RestTimerView:View {
    @Environment(\.forgeRuntime) private var runtime
    let ends:Double;let extend:()->Void;let clear:()->Void
    @State private var last:Int?=nil
    var body:some View {
        TimelineView(.periodic(from:Date(),by:1)){context in
            let left=max(0,Int(ceil(ends-context.date.timeIntervalSince1970)))
            HStack(spacing:12){Image(systemName:left>0 ? "timer":"checkmark.circle.fill").foregroundColor(acid).font(.system(size:26));VStack(alignment:.leading){Text(left>0 ? "Recupero":"Recupero completato").font(.system(size:13)).foregroundColor(subtle);Text(String(format:"%d:%02d",left/60,left%60)).font(.system(size:30,weight:.bold)).monospacedDigit().foregroundColor(acid)};Spacer();Button("+\(runtime.restExtension)s",action:extend).buttonStyle(.plain).foregroundColor(acid).frame(minWidth:48,minHeight:44);Button(action:clear){Image(systemName:"xmark").frame(width:44,height:44)}.buttonStyle(.plain).accessibilityLabel("Termina recupero")}.padding(13).background(panel,in:RoundedRectangle(cornerRadius:16)).onAppear{last=left}.onChange(of:left){new in if (last ?? 0)>0,new==0{UINotificationFeedbackGenerator().notificationOccurred(.success)};last=new}
        }
    }
}

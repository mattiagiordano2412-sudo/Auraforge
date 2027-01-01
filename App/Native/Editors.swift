import SwiftUI
import UIKit

@MainActor struct SheetHost:View {
    let item:ForgeSheet
    @EnvironmentObject var store:ForgeStore
    let onStart:(String,WorkoutProposal?)->Void
    @State private var overrideRoute:ForgeSheet?=nil
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        let route=overrideRoute ?? item
        ScrollView{VStack(alignment:.leading,spacing:16){HStack{Text(title(route)).font(.system(size:26,weight:.bold)).tracking(-0.9).accessibilityAddTraits(.isHeader);Spacer();Button{dismiss()}label:{Image(systemName:"xmark").frame(width:44,height:44).background(panel,in:RoundedRectangle(cornerRadius:13))}.buttonStyle(.plain).accessibilityLabel("Chiudi")};Group{switch route {
        case .addMeal(let day):FoodPicker(day:day,openAI:{overrideRoute = .aiMeal(day)},openPhoto:{overrideRoute = .photoMeal(day)})
        case .recipe(let day):RecipeScreen(day:day)
        case .editMeal(let m):MealEditor(original:m,allowDelete:true)
        case .money(let m):MoneyEditor(original:m)
        case .businessIdeas:BusinessIdeasScreen()
        case .goal(let g):GoalEditor(original:g)
        case .weight(let w):WeightEditor(original:w)
        case .targets:TargetsEditor()
        case .progress:ProgressScreen()
        case .aiMeal(let day):AIScreen(kind:"meal",day:day,onStart:onStart)
        case .aiWorkout:AIScreen(kind:"workout",day:dateKey(),onStart:onStart)
        case .set(let i):SetEditor(index:i)
        case .photoMeal(let day):MealPhotoScreen(day:day)
        case .plans:CustomPlansScreen()
        case .backupSync:SyncBackupScreen(sync:store.sync,current:{store.data},restore:{store.restore($0)},canWrite:{store.canWrite})
        case .updates:ForgeUpdateScreen()
        case .quick:ForgeRow(symbol:"fork.knife",title:"Pasto"){overrideRoute = .addMeal(dateKey())};ForgeRow(symbol:"dumbbell",title:"Allenamento"){dismiss();onStart(store.data.preferences?.preferredPlan ?? "Push",nil)};ForgeRow(symbol:"eurosign.circle",title:"Movimento"){overrideRoute = .money(Money())};ForgeRow(symbol:"lightbulb",title:"Idea"){overrideRoute = .goal(Goal())}
        }}.id(route.id)}.padding(21).padding(.bottom,20)}.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively).background(Color(red:0.065,green:0.065,blue:0.075).ignoresSafeArea()).animation(.easeOut(duration:0.22),value:route.id).alert("AuraForge",isPresented:Binding(get:{store.error != nil},set:{if !$0{store.error=nil}})){Button("OK",role:.cancel){store.error=nil}}message:{Text(store.error ?? "")}
    }
    private func title(_ item:ForgeSheet)->String{switch item{case .addMeal:return "Aggiungi pasto";case .recipe:return "Ricette AI";case .editMeal:return "Pasto";case .money:return "Movimento";case .businessIdeas:return "Idee business";case .goal:return "Obiettivo";case .weight:return "Pesata";case .targets:return "Obiettivi";case .progress:return "Progressi";case .aiMeal:return "Stima pasto";case .aiWorkout:return "Proposta scheda";case .set:return "Serie";case .quick:return "Aggiungi";case .photoMeal:return "Foto del pasto";case .plans:return "Le tue schede";case .backupSync:return "Backup e sync";case .updates:return "Aggiornamenti"}}
}
struct SaveButton:View{var text="Salva";let action:()->Void;var body:some View{Button(action:action){Text(text)}.buttonStyle(ForgeButtonStyle(primary:true))}}
struct DeleteButton:View{let title:String;let action:()->Void;@State private var confirm=false;var body:some View{Button(title){confirm=true}.buttonStyle(ForgeButtonStyle(danger:true)).confirmationDialog("Confermi la rimozione?",isPresented:$confirm,titleVisibility:.visible){Button("Elimina definitivamente",role:.destructive,action:action);Button("Annulla",role:.cancel){}}}}
struct NutritionFields:View {
    @Binding var kcal:String;@Binding var protein:String;@Binding var carbs:String;@Binding var fat:String
    @Environment(\.dynamicTypeSize) private var dynamicType
    var body:some View{LazyVGrid(columns:dynamicType.isAccessibilitySize ? [GridItem(.flexible())]:[GridItem(.flexible()),GridItem(.flexible())],spacing:12){ForgeField(title:"Energia · kcal",value:$kcal,numeric:true);ForgeField(title:"Proteine · g",value:$protein,numeric:true);ForgeField(title:"Carboidrati · g",value:$carbs,numeric:true);ForgeField(title:"Grassi · g",value:$fat,numeric:true)}}
}
func readNutrition(_ kcal:String,_ p:String,_ c:String,_ f:String)->Nutrition?{guard let a=asDouble(kcal),let b=asDouble(p),let d=asDouble(c),let e=asDouble(f) else{return nil};let n=Nutrition(kcal:a,protein:b,carbs:d,fat:e);return n.valid ? n:nil}
@MainActor struct FoodPicker:View {
    @EnvironmentObject var store:ForgeStore
    let day:String;let openAI:()->Void;let openPhoto:()->Void
    @State private var query=""
    @State private var manual=false
    @State private var selected:Food?=nil
    @State private var repeated:Meal?=nil
    var body:some View {if let repeated=repeated{MealEditor(original:repeated,allowDelete:false)}else if manual{MealEditor(original:Meal(date:day),allowDelete:false)}else if let f=selected{FoodPortion(food:f,day:day)}else{TextField("Cerca alimento",text:$query).padding(13).background(panel,in:RoundedRectangle(cornerRadius:12));Button("Inserimento manuale"){manual=true}.buttonStyle(ForgeButtonStyle());Button(action:openAI){Label("Stima AI",systemImage:"sparkles").foregroundColor(acid).frame(minHeight:44)}.buttonStyle(.plain);Button(action:openPhoto){Label("Foto del pasto",systemImage:"camera").foregroundColor(acid).frame(minHeight:44)}.buttonStyle(.plain);if query.isEmpty,!recentMeals(store.data).isEmpty{Text("Ripeti un pasto recente").font(.headline);ForEach(recentMeals(store.data)){m in ForgeRow(symbol:"clock.arrow.circlepath",title:m.name,subtitle:"\(pretty(m.kcal,digits:0)) kcal · controlla la porzione"){repeated=repeatMeal(m,day:day)}}};let entries=forgeFoods().filter{query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)};Text("\(entries.count) alimenti · valori indicativi per 100 g").font(.system(size:13)).foregroundColor(subtle);LazyVStack(spacing:0){ForEach(entries){f in ForgeRow(symbol:"fork.knife",title:f.name,subtitle:"\(pretty(f.value.kcal,digits:0)) kcal / 100 g"){selected=f}}}}}
}
@MainActor struct FoodPortion:View {
    let food:Food;let day:String
    @State private var grams="100"
    @State private var editing:Meal?=nil
    var body:some View{if let m=editing{MealEditor(original:m,allowDelete:false)}else{Text(food.name).font(.system(size:24,weight:.bold));ForgeField(title:"Porzione · g",value:$grams,numeric:true);let n=food.value.scaled(max(0,asDouble(grams) ?? 0)/100);Text("\(pretty(n.kcal,digits:0)) kcal").font(.system(size:34,weight:.bold));Text("P \(pretty(n.protein)) · C \(pretty(n.carbs)) · G \(pretty(n.fat))").foregroundColor(subtle);SaveButton(text:"Verifica porzione"){guard let g=asDouble(grams),g>0,g<=5000 else{return};var m=Meal(date:day,name:food.name,grams:g,estimated:true);m.nutrition=n;editing=m}}}
}
@MainActor struct MealEditor:View {
    let original:Meal;let allowDelete:Bool
    @EnvironmentObject var store:ForgeStore;@Environment(\.dismiss) private var dismiss
    @State private var name:String;@State private var kcal:String;@State private var protein:String;@State private var carbs:String;@State private var fat:String;@State private var date:Date;@State private var time:Date
    init(original:Meal,allowDelete:Bool){self.original=original;self.allowDelete=allowDelete;_name=State(initialValue:original.name);_kcal=State(initialValue:inputNumber(original.kcal,digits:2));_protein=State(initialValue:inputNumber(original.protein,digits:2));_carbs=State(initialValue:inputNumber(original.carbs,digits:2));_fat=State(initialValue:inputNumber(original.fat,digits:2));_date=State(initialValue:parseDate(original.date) ?? Date());let f=DateFormatter();f.dateFormat="HH:mm";_time=State(initialValue:f.date(from:original.time ?? "") ?? Date())}
    var body:some View{ForgeField(title:"Nome",value:$name);NutritionFields(kcal:$kcal,protein:$protein,carbs:$carbs,fat:$fat);DatePicker("Data",selection:$date,in:...Date(),displayedComponents:.date);DatePicker("Ora",selection:$time,displayedComponents:.hourAndMinute);if let parts=original.components,!parts.isEmpty{DisclosureGroup("Ingredienti riconosciuti · \(parts.count)"){ForEach(Array(parts.enumerated()),id:\.offset){_,part in Text("\(part.name) · \(pretty(part.grams)) g · \(pretty(part.nutrition.kcal,digits:0)) kcal").font(.system(size:13)).padding(.vertical,4)};Text("Le quantità iniziali restano una stima; i valori finali sopra sono modificabili.").font(.caption).foregroundColor(subtle)}};if original.estimated==true{Text("Stima · verifica i valori prima di confermare.").font(.system(size:13)).foregroundColor(subtle)};SaveButton(text:original.estimated==true ? "Conferma e salva":"Salva"){guard let n=readNutrition(kcal,protein,carbs,fat) else{store.error=ForgeError.invalid.localizedDescription;return};var m=original;m.name=name.trimmingCharacters(in:.whitespacesAndNewlines);m.nutrition=n;m.date=dateKey(date);let f=DateFormatter();f.dateFormat="HH:mm";m.time=f.string(from:time);if store.save(m){dismiss()}};if allowDelete{DeleteButton(title:"Elimina pasto"){if store.change({$0.meals.removeAll{$0.id==original.id}}){dismiss()}}}}
}
@MainActor struct MoneyEditor:View {
    let original:Money;@EnvironmentObject var store:ForgeStore;@Environment(\.dismiss) private var dismiss
    @State private var name:String;@State private var amount:String;@State private var income:Bool;@State private var date:Date;@State private var category:String
    init(original:Money){self.original=original;_name=State(initialValue:original.name);_amount=State(initialValue:original.amount==0 ? "":inputNumber(abs(original.amount),digits:2));_income=State(initialValue:original.amount>0);_date=State(initialValue:parseDate(original.date) ?? Date());_category=State(initialValue:original.category ?? "Altro")}
    var body:some View{ForgeField(title:"Nome",value:$name);Picker("Tipo",selection:$income){Text("Uscita").tag(false);Text("Entrata").tag(true)}.pickerStyle(.segmented);ForgeField(title:"Importo · €",value:$amount,numeric:true);Picker("Categoria",selection:$category){ForEach(moneyCategories,id:\.self){Text($0).tag($0)}};DatePicker("Data",selection:$date,in:...Date(),displayedComponents:.date);SaveButton{guard let n=asDouble(amount),n>0 else{store.error=ForgeError.invalid.localizedDescription;return};var m=original;m.name=name.trimmingCharacters(in:.whitespacesAndNewlines);m.amount=income ? n:-n;m.category=category;m.date=dateKey(date);if store.save(m){dismiss()}};if store.data.money.contains(where:{$0.id==original.id}){DeleteButton(title:"Elimina movimento"){if store.change({$0.money.removeAll{$0.id==original.id}}){dismiss()}}}}
}
@MainActor struct GoalEditor:View {
    let original:Goal;@EnvironmentObject var store:ForgeStore;@Environment(\.dismiss) private var dismiss
    @State private var name:String;@State private var target:String;@State private var saved:String
    init(original:Goal){self.original=original;_name=State(initialValue:original.name);_target=State(initialValue:original.name.isEmpty ? "":inputNumber(original.target,digits:2));_saved=State(initialValue:inputNumber(original.saved,digits:2))}
    var body:some View{ForgeField(title:"Nome",value:$name);ForgeField(title:"Traguardo · €",value:$target,numeric:true);ForgeField(title:"Accantonato · €",value:$saved,numeric:true);ProgressBar(value:asDouble(saved) ?? 0,total:asDouble(target) ?? 1);SaveButton{guard let t=asDouble(target),let s=asDouble(saved) else{store.error=ForgeError.invalid.localizedDescription;return};var g=original;g.name=name.trimmingCharacters(in:.whitespacesAndNewlines);g.target=t;g.saved=s;if store.save(g){dismiss()}};if store.data.ideas.contains(where:{$0.id==original.id}){DeleteButton(title:"Elimina obiettivo"){if store.change({$0.ideas.removeAll{$0.id==original.id}}){dismiss()}}}}
}
@MainActor struct WeightEditor:View {
    let original:Weight;@EnvironmentObject var store:ForgeStore;@Environment(\.dismiss) private var dismiss
    @State private var weight:String;@State private var date:Date
    init(original:Weight){self.original=original;_weight=State(initialValue:original.weight>0 ? inputNumber(original.weight):"");_date=State(initialValue:parseDate(original.date) ?? Date())}
    var body:some View{ForgeField(title:"Peso · kg",value:$weight,numeric:true);DatePicker("Data",selection:$date,in:...Date(),displayedComponents:.date);SaveButton{guard let n=asDouble(weight) else{store.error=ForgeError.invalid.localizedDescription;return};var w=original;w.weight=n;w.date=dateKey(date);if store.save(w){dismiss()}};if store.data.weights.contains(where:{$0.id==original.id}){DeleteButton(title:"Elimina pesata"){if store.change({$0.weights.removeAll{$0.id==original.id}}){dismiss()}}}}
}
@MainActor struct TargetsEditor:View {
    @EnvironmentObject var store:ForgeStore;@Environment(\.dismiss) private var dismiss
    @State private var kcal="";@State private var protein="";@State private var carbs="";@State private var fat=""
    var body:some View{CalorieTargetFields(kcal:$kcal,protein:$protein,carbs:$carbs,fat:$fat);SaveButton{guard let n=readNutrition(kcal,protein,carbs,fat),ForgeDailyTargets.calories.contains(n.kcal) else{store.error=ForgeError.invalid.localizedDescription;return};if store.change({$0.targets=n}){dismiss()}}.onAppear{let n=store.data.targets;kcal=inputNumber(n.kcal);protein=inputNumber(n.protein);carbs=inputNumber(n.carbs);fat=inputNumber(n.fat)}}
}
@MainActor struct SetEditor:View {
    let index:Int?;@EnvironmentObject var store:ForgeStore;@Environment(\.dismiss) private var dismiss
    @State private var exercise="";@State private var group=muscles[0];@State private var kg="0";@State private var reps="10"
    var body:some View{VStack(alignment:.leading,spacing:14){ForgeField(title:"Esercizio",value:$exercise);Picker("Muscolo principale",selection:$group){ForEach(muscles,id:\.self){Text($0).tag($0)}};ForgeField(title:"Carico · kg",value:$kg,numeric:true);ForgeField(title:"Ripetizioni",value:$reps,numeric:true);SaveButton{guard let w=asDouble(kg),let r=asDouble(reps),w>=0,w<=5000,r>=1,r<=1000 else{store.error=ForgeError.invalid.localizedDescription;return};let old=index.flatMap{ i in store.data.draft?.sets.indices.contains(i)==true ? store.data.draft?.sets[i]:nil };let s=TrainingSet(exercise:exercise.trimmingCharacters(in:.whitespacesAndNewlines),weight:w,reps:r,muscles:old?.muscles.first==group ? (old?.muscles ?? [group]):[group],plannedID:old?.exercise==exercise.trimmingCharacters(in:.whitespacesAndNewlines) ? old?.plannedID:nil);if let i=index {if store.change({d in if d.draft?.sets.indices.contains(i)==true{d.draft?.sets[i]=s}}){dismiss()}}else if store.logSet(s,rest:90){dismiss()}};if let i=index{DeleteButton(title:"Elimina serie"){if store.change({d in if d.draft?.sets.indices.contains(i)==true{d.draft?.sets.remove(at:i)}}){dismiss()}}}}.onAppear{if let i=index,let list=store.data.draft?.sets,list.indices.contains(i){let s=list[i];exercise=s.exercise;group=s.muscles.first ?? muscles[0];kg=inputNumber(s.weight);reps=inputNumber(s.reps,digits:0)}}}
}
@MainActor struct AIScreen:View {
    let kind:String;let day:String;let onStart:(String,WorkoutProposal?)->Void
    @Environment(\.dismiss) private var dismiss;@State private var description="";@State private var busy=false;@State private var error:String?=nil;@State private var meal:Meal?=nil;@State private var workout:WorkoutProposal?=nil;@State private var task:Task<Void,Never>?=nil
    var body:some View{Group{if let m=meal{MealEditor(original:m,allowDelete:false)}else if let w=workout{Text(routineTitle(w.routine)).font(.system(size:34,weight:.bold));Text("\(w.sets) serie × \(w.reps) ripetizioni").foregroundColor(subtle);ForEach(plans[w.routine] ?? [],id:\.self){i in Label(catalogue[i].name,systemImage:"dumbbell").padding(.vertical,7)};SaveButton(text:"Conferma e inizia"){onStart(w.routine,w);dismiss()}}else{Text("Invierai a Groq solo la descrizione. Evita dati personali. Il risultato è una stima.").font(.system(size:13)).foregroundColor(subtle);TextField(kind=="meal" ? "Riso cotto, 100 g":"Sessione gambe breve",text:$description,axis:.vertical).lineLimit(3...5).padding(14).background(panel,in:RoundedRectangle(cornerRadius:12)).onChange(of:description){if $0.count>240{description=String($0.prefix(240))}};if let error=error{Text(error).foregroundColor(.red.opacity(0.9)).font(.system(size:14))};Button{request()}label:{HStack{if busy{ProgressView().tint(.black)};Text(busy ? "Analisi in corso…":"Invia e stima")}}.buttonStyle(ForgeButtonStyle(primary:true)).disabled(busy || description.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)}}.onDisappear{task?.cancel()}}
    private func request(){busy=true;error=nil;task=Task{@MainActor in defer{busy=false};do{if kind=="meal"{let p=try await ForgeAI.suggest(kind,description:description,as:MealProposal.self);try Task.checkCancellation();var m=p.meal;m.date=day;guard m.nutrition.valid,m.kcal<=6000,m.protein<=400,m.carbs<=1000,m.fat<=600,!m.name.isEmpty,m.name.count<=80 else{throw ForgeError.invalid};withAnimation(.easeOut(duration:0.2)){meal=m}}else{let p=try await ForgeAI.suggest(kind,description:description,as:WorkoutProposal.self);try Task.checkCancellation();guard plans[p.routine] != nil,(1...6).contains(p.sets),(1...25).contains(p.reps) else{throw ForgeError.invalid};withAnimation(.easeOut(duration:0.2)){workout=p}}}catch is CancellationError{}catch{self.error=(error as? ForgeError)?.localizedDescription ?? ForgeError.unavailable.localizedDescription}}}
}
@MainActor struct ProgressScreen:View {
    @EnvironmentObject var store:ForgeStore;@State private var metric=""
    var body:some View {let w=store.data.workouts.sorted{$0.date<$1.date};let sets=store.data.allSets;let names=Array(Set(sets.filter{$0.timed != true}.map(\.exercise))).sorted();let chosen=names.contains(metric) ? metric:names.first ?? "";let rows=sets.filter{$0.exercise==chosen && $0.timed != true};let points=w.compactMap{$0.sets.filter{$0.exercise==chosen && $0.timed != true}.map(\.weight).max()};let counts=muscles.map{m in sets.filter{$0.muscles.contains(m)}.count};let active=Set(muscles.enumerated().filter{counts[$0.offset]>0}.map(\.element));return VStack(alignment:.leading,spacing:16){Text("Intero storico · \(w.count) sessioni · \(sets.count) serie").font(.system(size:13)).foregroundColor(subtle);Text("\(pretty(w.reduce(0){$0+$1.volume},digits:0)) kg").font(.system(size:34,weight:.bold));Text("Volume totale · carico × ripetizioni").font(.system(size:13)).foregroundColor(subtle);if !names.isEmpty{Picker("Esercizio",selection:Binding(get:{chosen},set:{metric=$0})){ForEach(names,id:\.self){Text($0).tag($0)}};HStack{Text("PR · \(pretty(points.max() ?? 0)) kg").font(.system(size:19,weight:.bold)).foregroundColor(acid);Spacer();Text("\(pretty(rows.map(\.reps).max() ?? 0,digits:0)) rip. max")};TrendGraph(values:points,zoom:true);Text("Carico massimo per sessione").foregroundColor(subtle).font(.system(size:12))};HStack{AnatomyView(areas:active);AnatomyView(areas:active,back:true)}.frame(height:260);ForEach(Array(muscles.enumerated()),id:\.offset){i,m in if counts[i]>0{HStack{Text(m);Spacer();Text("\(counts[i]) serie").foregroundColor(subtle)};ProgressBar(value:Double(counts[i]),total:Double(counts.max() ?? 1))}};Text("Storico").font(.system(size:24,weight:.bold));if w.isEmpty{Text("Completa una sessione per vedere i progressi.").foregroundColor(subtle)};ForEach(w.reversed()){session in DisclosureGroup{Text("\(pretty(session.volume)) kg · \(pretty(session.minutes ?? 0)) min");ForEach(Array(session.sets.enumerated()),id:\.offset){_,s in Text("\(s.exercise) · \(pretty(s.weight)) kg × \(pretty(s.reps,digits:0))").font(.system(size:13)).padding(.vertical,3)};DeleteButton(title:"Elimina sessione"){store.change{$0.workouts.removeAll{$0.id==session.id}}}}label:{Text(routineTitle(session.routine)+" · "+dateLabel(session.date)).fontWeight(.semibold)};Divider().overlay(rule)}}}
}

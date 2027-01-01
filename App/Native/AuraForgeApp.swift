import SwiftUI
import UniformTypeIdentifiers
import UIKit

@main @MainActor struct AuraForgeApp:App {
    @StateObject private var store=ForgeStore()
    var body:some Scene{WindowGroup{Group { if store.data.preferences == nil && store.canWrite { ForgeOnboarding() } else { ForgeRoot() } }.environmentObject(store).preferredColorScheme(.dark).tint(acid)}}
}
private enum ForgeTab:String,CaseIterable {case today="Oggi",money="Soldi",gym="Palestra",meals="Pasti",profile="Profilo"
    var symbol:String{switch self{case .today:return "calendar";case .money:return "eurosign.circle";case .gym:return "dumbbell";case .meals:return "fork.knife";case .profile:return "person.crop.circle"}}
}
enum ForgeSheet: Identifiable {
    case addMeal(String), recipe(String), editMeal(Meal),money(Money),businessIdeas,goal(Goal),weight(Weight),targets,progress,aiMeal(String),aiWorkout,set(Int?),quick,photoMeal(String),plans,backupSync,updates
    var id:String {switch self{case .addMeal:return "addMeal";case .recipe:return "recipe";case .editMeal(let m):return "meal"+m.id;case .money(let m):return "money"+m.id;case .businessIdeas:return "businessIdeas";case .goal(let g):return "goal"+g.id;case .weight(let w):return "weight"+w.id;case .targets:return "targets";case .progress:return "progress";case .aiMeal:return "aiMeal";case .aiWorkout:return "aiWorkout";case .set:return "set";case .quick:return "quick";case .photoMeal:return "photoMeal";case .plans:return "plans";case .backupSync:return "backupSync";case .updates:return "updates"}}
}
@MainActor struct ForgeRoot:View {
    @EnvironmentObject var store:ForgeStore
    @Environment(\.accessibilityReduceMotion) var reduce
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab:ForgeTab = .today
    @State private var sheet:ForgeSheet?=nil
    @State private var plan="Push"
    @State private var day=Date()
    @State private var history=false
    @State private var query=""
    @State private var exerciseIndex=0
    @State private var kg="0"
    @State private var reps="10"
    @State private var export=false
    @State private var importFile=false
    @State private var backup=ForgeBackup(Data())
    @State private var pending:ForgeState?=nil
    @State private var confirmRestore=false
    @State private var confirmDiscard=false
    @State private var recentPR=false
    @State private var editSetup=false
    @State private var appliedPreferences=false
    var body:some View {
        VStack(spacing:0){ScrollViewReader{proxy in ScrollView {VStack(alignment:.leading,spacing:15){header.id("top");Text(tab.rawValue).font(.system(size:42,weight:.bold)).tracking(-2).accessibilityAddTraits(.isHeader)
          Group{switch tab{case .today:home;case .money:finance;case .gym:gym;case .meals:meals;case .profile:profile}}.id(tab).transition(reduce ? .identity:.opacity.combined(with:.offset(y:8)))
        }.padding(.horizontal,21).padding(.top,18).padding(.bottom,25).frame(maxWidth:510)}.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively).onChange(of:tab){_ in proxy.scrollTo("top",anchor:.top)}};nav}
        .background(obsidian.ignoresSafeArea()).sheet(item:$sheet){item in Group {
            switch item {
            case .updates:ForgeUpdateScreen()
            case .backupSync:NavigationStack{SyncBackupScreen(sync:store.sync,current:{store.data},restore:{store.restore($0)},canWrite:{store.canWrite}).navigationBarItems(leading:Button("Chiudi"){sheet=nil})}
            default:SheetHost(item:item,onStart:{routine,p in if store.start(routine,estimate:p){plan=routine;exerciseIndex=0;kg="0";reps=String(p?.reps ?? 10);switchTab(.gym)}})
            }
        }.environmentObject(store).preferredColorScheme(.dark).tint(acid).presentationDragIndicator(.visible)}
        .sheet(isPresented:$editSetup){ForgeOnboarding(editing:true).environmentObject(store).preferredColorScheme(.dark).tint(acid)}
        .onAppear{if !appliedPreferences,let prefs=store.data.preferences{appliedPreferences=true;plan=prefs.preferredPlan;switch prefs.focus{case .balanced:tab = .today;case .fitness:tab = .gym;case .nutrition:tab = .meals;case .finance:tab = .money}}}
        .onChange(of:store.data.preferences){prefs in if let prefs=prefs{plan=prefs.preferredPlan}}
        .onChange(of:scenePhase){phase in if phase == .active && store.sync.optedIn {store.sync.refreshCloud()}}
        .fileExporter(isPresented:$export,document:backup,contentType:.json,defaultFilename:"AuraForge-\(dateKey()).json"){result in if case .failure(let err)=result{store.error=err.localizedDescription}}
        .fileImporter(isPresented:$importFile,allowedContentTypes:[.json]){result in do{let url=try result.get();let access=url.startAccessingSecurityScopedResource();defer{if access{url.stopAccessingSecurityScopedResource()}};pending=try decodeArchive(ForgeArchiveImport.read(url));confirmRestore=true}catch{store.error=error.localizedDescription}}
        .confirmationDialog("Sostituire l’archivio?",isPresented:$confirmRestore,titleVisibility:.visible){Button("Ripristina",role:.destructive){if let p=pending{_ = store.restore(p);pending=nil}};Button("Annulla",role:.cancel){pending=nil}}message:{Text("Il backup sostituirà i dati locali. Esporta prima una copia.")}
        .confirmationDialog("Annullare la sessione?",isPresented:$confirmDiscard,titleVisibility:.visible){Button("Elimina sessione",role:.destructive){store.change{$0.draft=nil}};Button("Continua",role:.cancel){}}
        .alert("AuraForge",isPresented:Binding(get:{sheet == nil && store.error != nil},set:{if !$0{store.error=nil}})){Button("OK",role:.cancel){store.error=nil}}message:{Text(store.error ?? "")}
    }
    private var header:some View{HStack{Text("AuraForge").font(.system(size:22,weight:.bold)).tracking(-0.9);Spacer();Text("3.0").font(.system(size:14,weight:.bold)).foregroundColor(.black).padding(.vertical,4).padding(.horizontal,9).background(acid,in:RoundedRectangle(cornerRadius:7))}}
    private func switchTab(_ value:ForgeTab){guard tab != value else{return};UISelectionFeedbackGenerator().selectionChanged();withAnimation(reduce ? nil:.easeOut(duration:0.28)){tab=value}}
    private var nav:some View{VStack(spacing:0){Divider().overlay(rule);HStack(spacing:0){ForEach(ForgeTab.allCases,id:\.self){t in Button{switchTab(t)}label:{VStack(spacing:4){Image(systemName:t.symbol).font(.system(size:22));Text(t.rawValue).font(.caption2).lineLimit(1).minimumScaleFactor(0.65);Capsule().fill(tab == t ? acid:.clear).frame(width:18,height:2)}.foregroundColor(tab==t ? acid:.white).frame(maxWidth:.infinity,minHeight:55).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel(t.rawValue).accessibilityIdentifier("tab."+t.rawValue).accessibilityAddTraits(tab==t ? .isSelected:[])}}.padding(.horizontal,7)}.background(obsidian)}
    private func title(_ text:String)->some View{Text(text).font(.system(size:23,weight:.bold)).tracking(-0.7).accessibilityAddTraits(.isHeader)}
    private func sectionLine()->some View{Divider().overlay(rule)}
    private func primary(_ text:String,_ image:String?=nil,action:@escaping()->Void)->some View{Button(action:action){if let image=image{Label(text,systemImage:image)}else{Text(text)}}.buttonStyle(ForgeButtonStyle(primary:true))}
    private var balance:some View{VStack(alignment:.leading,spacing:2){Text(euro(store.data.balance)).font(.system(size:48,weight:.bold)).lineLimit(1).minimumScaleFactor(0.45).tracking(-2);Text("Saldo del mese").foregroundColor(subtle);if !store.data.monthMoney.isEmpty{TrendGraph(values:store.data.monthChart)}}}
    private var home:some View {
        let daily=store.data.totals(dateKey())
        let monthly=monthSummary(store.data)
        let active=store.data.draft
        let energyLayout=dynamicType.isAccessibilitySize ? AnyLayout(VStackLayout(alignment:.leading,spacing:15)):AnyLayout(HStackLayout(spacing:19))
        return VStack(alignment:.leading,spacing:17){
            Text(Date().formatted(date:.complete,time:.omitted)).font(.footnote.weight(.medium)).foregroundColor(subtle)
            Button{switchTab(.meals)}label:{
                ForgeCard(accent:true){
                    VStack(alignment:.leading,spacing:12){
                        HStack{
                            Text("ENERGIA DI OGGI").font(.caption.weight(.semibold)).tracking(1).foregroundColor(subtle)
                            Spacer()
                            Image(systemName:"arrow.up.right").font(.subheadline.weight(.semibold)).foregroundColor(acid)
                        }
                        energyLayout{
                            RingView(actual:daily.kcal,target:store.data.targets.kcal).frame(maxWidth:145)
                            VStack(alignment:.leading,spacing:9){
                                Text(pretty(abs(store.data.targets.kcal-daily.kcal),digits:0)).font(.system(.title,design:.rounded).bold()).monospacedDigit().foregroundColor(acid)
                                Text(daily.kcal>store.data.targets.kcal ? "kcal oltre il target":"kcal rimanenti").font(.footnote).foregroundColor(subtle)
                                energyMacro("Proteine",daily.protein,store.data.targets.protein)
                                energyMacro("Carboidrati",daily.carbs,store.data.targets.carbs)
                                energyMacro("Grassi",daily.fat,store.data.targets.fat)
                            }.frame(maxWidth:.infinity,alignment:.leading)
                        }
                    }
                }
            }.buttonStyle(.plain).accessibilityIdentifier("home.energy")
            HStack(spacing:10){
                quickHome("Scatta pasto","camera.fill",accent:true){sheet = .photoMeal(dateKey())}
                quickHome("Aggiungi","plus"){sheet = .quick}
            }
            Text("In breve").font(.headline).foregroundColor(subtle)
            Button{switchTab(.gym)}label:{ForgeCard{
                HStack(spacing:13){
                    Image(systemName:"dumbbell").font(.title2).foregroundColor(acid).frame(width:36)
                    VStack(alignment:.leading,spacing:5){
                        Text(active != nil ? "Riprendi allenamento":"Prossimo allenamento").font(.caption).foregroundColor(subtle)
                        Text(routineTitle(active?.routine ?? plan)).font(.headline).fixedSize(horizontal:false,vertical:true)
                        if let active=active{
                            ProgressBar(value:Double(active.plannedCompleted),total:Double(active.plannedTotal))
                            Text("\(active.plannedCompleted) / \(active.plannedTotal) serie previste").font(.caption2).foregroundColor(subtle)
                        }
                    }
                    Spacer(minLength:0)
                    Image(systemName:"chevron.right").font(.footnote.weight(.semibold)).foregroundColor(subtle)
                }
            }}.buttonStyle(.plain).accessibilityIdentifier("home.training")
            Button{switchTab(.money)}label:{ForgeCard{
                HStack(spacing:13){
                    Image(systemName:"eurosign.circle").font(.title2).foregroundColor(acid).frame(width:36)
                    VStack(alignment:.leading,spacing:4){
                        Text("Saldo del mese").font(.caption).foregroundColor(subtle)
                        Text(euro(monthly.net)).font(.title2.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.65)
                    }
                    Spacer(minLength:0)
                    Image(systemName:"chevron.right").font(.footnote.weight(.semibold)).foregroundColor(subtle)
                }
            }}.buttonStyle(.plain).accessibilityIdentifier("home.balance")
        }
    }
    private func energyMacro(_ title:String,_ actual:Double,_ target:Double)->some View {
        VStack(alignment:.leading,spacing:4){
            HStack(spacing:4){
                Text(title).font(.caption2).foregroundColor(subtle)
                Spacer(minLength:2)
                Text("\(pretty(actual,digits:0))/\(pretty(target,digits:0)) g").font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.65)
            }
            ProgressBar(value:actual,total:target)
        }
    }
    private func quickHome(_ label:String,_ icon:String,accent:Bool=false,action:@escaping()->Void)->some View {
        Button(action:action){HStack(spacing:7){
            Image(systemName:icon).font(.headline)
            Text(label).font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
        }.foregroundColor(accent ? .black:.white).padding(.horizontal,7).frame(maxWidth:.infinity,minHeight:52).background(accent ? acid:panel,in:RoundedRectangle(cornerRadius:15))}
        .buttonStyle(.plain).accessibilityLabel(label)
    }
    private var finance:some View{FinanceDashboard(sheet:$sheet)}
    private var gym:some View { VStack(alignment:.leading,spacing:14) {
        if let w=store.data.draft {session(w)} else {
            HStack{Text("Scheda").font(.system(size:14,weight:.semibold)).foregroundColor(subtle);Spacer();Button{sheet = .plans}label:{Label("Personalizza",systemImage:"slider.horizontal.3").foregroundColor(acid)}.buttonStyle(.plain)}
            LazyVGrid(columns:dynamicType.isAccessibilitySize ? [GridItem(.flexible())]:[GridItem(.flexible()),GridItem(.flexible())],spacing:9){
                ForEach(store.data.availablePlans,id:\.self){name in
                    Button{withAnimation(reduce ? nil:.easeOut(duration:0.18)){plan=name}}label:{
                        HStack(alignment:.center,spacing:7){
                            Image(systemName:routineSymbol(name)).font(.subheadline)
                            Text(routineTitle(name)).font(.subheadline.weight(.semibold)).fixedSize(horizontal:false,vertical:true)
                            Spacer(minLength:0)
                            if plan==name{Image(systemName:"checkmark.circle.fill").font(.caption)}
                        }.padding(11).foregroundColor(plan==name ? .black:.white).frame(maxWidth:.infinity,minHeight:60,alignment:.leading).background(plan==name ? acid:panel,in:RoundedRectangle(cornerRadius:13))
                    }.buttonStyle(.plain).accessibilityIdentifier("routine."+name).accessibilityAddTraits(plan==name ? .isSelected:[])
                }
            }
            HStack(spacing:4){AnatomyView(areas:store.data.planFocus(plan));AnatomyView(areas:store.data.planFocus(plan),back:true)}.frame(height:275)
            HStack{Text("Focus · "+store.data.planFocus(plan).sorted().joined(separator:", ")).font(.system(size:12)).foregroundColor(subtle);Spacer();Button{sheet = .aiWorkout}label:{Label("AI",systemImage:"sparkles").foregroundColor(acid)}.buttonStyle(.plain)}
            ForEach(store.data.planExercises(plan)){e in HStack{Text(e.name).font(.system(size:14,weight:.semibold));Spacer();Text("\(e.sets) × \(e.reps) · \(e.rest)s").foregroundColor(subtle).font(.system(size:12))}.padding(.vertical,3)}
            sectionLine();title("Serie · ultimi 7 giorni");weekly
            primary("Inizia \(routineTitle(plan))","play.fill"){if store.start(plan){exerciseIndex=0;kg="0";reps=String(store.data.draft?.exercises.first?.reps ?? 10)}}.accessibilityIdentifier("workout.start")
            ForgeRow(symbol:"chart.bar.xaxis",title:"Progressi e storico",subtitle:"\(store.data.workouts.count) sessioni"){sheet = .progress}
        }
    }.onChange(of:store.data.customPlans){_ in if !store.data.availablePlans.contains(plan){plan="Push"}} }
    private var weekly:some View{let cal=Calendar.current;let days=(0..<7).reversed().compactMap{cal.date(byAdding:.day,value: -$0,to:Date())};let counts=days.map{d in store.data.workouts.filter{$0.date==dateKey(d)}.reduce(0){$0+$1.sets.count}};return HStack(alignment:.bottom,spacing:0){ForEach(Array(days.enumerated()),id:\.offset){i,d in VStack(spacing:4){Text("\(counts[i])").font(.system(size:12,weight:.semibold));RoundedRectangle(cornerRadius:5).fill(counts[i]>0 ? acid:rule).frame(width:24,height:max(4,CGFloat(counts[i])/CGFloat(max(1,counts.max() ?? 1))*44));Text(weekLabel(d)).font(.system(size:12)).foregroundColor(subtle)}.frame(maxWidth:.infinity)}}}
    @ViewBuilder private func session(_ workout:Workout)->some View {
        let exercises=workout.exercises
        if let exercise=exercises.isEmpty ? nil:exercises[min(max(0,exerciseIndex),exercises.count-1)] {
            let completed=workout.completed(exercise)
            VStack(alignment:.leading,spacing:13){
                Group {
                    HStack{title(routineTitle(workout.routine));Spacer();Text("\(workout.sets.count) serie · \(pretty(workout.volume)) kg").font(.system(size:13)).foregroundColor(subtle)}
                    HStack{Text("\(workout.plannedCompleted) / \(workout.plannedTotal) serie previste").font(.system(size:13,weight:.semibold));Spacer();Text("\(Int(100*Double(workout.plannedCompleted)/Double(max(1,workout.plannedTotal))))%").foregroundColor(acid).font(.system(size:13,weight:.bold))};ProgressBar(value:Double(workout.plannedCompleted),total:Double(workout.plannedTotal))
                    Picker("Esercizio",selection:$exerciseIndex){ForEach(Array(exercises.enumerated()),id:\.offset){i,e in Text(e.name).tag(i)}}.pickerStyle(.menu).frame(maxWidth:.infinity,alignment:.leading).padding(10).background(panel,in:RoundedRectangle(cornerRadius:12)).onChange(of:exerciseIndex){new in guard exercises.indices.contains(new) else{return};let e=exercises[new];recentPR=false;store.selectExercise(e.id);let prev=workout.sets.last{$0.plannedID==e.id || ($0.plannedID==nil && $0.exercise==e.name)} ?? store.data.allSets.last{$0.exercise==e.name};kg=inputNumber(prev?.weight ?? 0);reps=inputNumber(prev?.reps ?? Double(e.reps),digits:0)}
                    if let asset=exercise.asset{NativeGIF(asset:asset).frame(height:170).clipShape(RoundedRectangle(cornerRadius:15))}else{AnatomyView(areas:Set(exercise.muscles)).frame(height:170)}
                    HStack{Text("\(completed) / \(exercise.sets) serie · Target \(exercise.reps) ripetizioni").font(.system(size:13)).foregroundColor(subtle);Spacer();Text("\(exercise.rest)s").font(.system(size:13)).foregroundColor(acid)}
                    ProgressBar(value:Double(completed),total:Double(exercise.sets))
                    if let prev=store.data.allSets.last(where:{$0.exercise==exercise.name}){Text("Ultima volta · \(pretty(prev.weight)) kg × \(pretty(prev.reps,digits:0))").foregroundColor(subtle).font(.system(size:13))}
                }
                Group {
                    if let end=workout.restEndsAt{RestTimerView(ends:end,extend:{store.extendRest()},clear:{store.clearRest()})}
                    HStack{ForgeField(title:"Carico · kg",value:$kg,numeric:true);ForgeField(title:"Ripetizioni",value:$reps,numeric:true)}
                    primary("Registra serie"){guard let k=asDouble(kg),let r=asDouble(reps),k>=0,k<=5000,r>=1,r<=1000 else{store.error=ForgeError.invalid.localizedDescription;return};let recorded=TrainingSet(exercise:exercise.name,weight:k,reps:r,muscles:exercise.muscles,plannedID:exercise.id);let pr=isNewBest(recorded,previous:store.data.allSets+workout.sets);if store.logSet(recorded,rest:exercise.rest){withAnimation(reduce ? nil:.easeOut(duration:0.22)){recentPR=pr};if pr{UINotificationFeedbackGenerator().notificationOccurred(.success)}else{UIImpactFeedbackGenerator(style:.soft).impactOccurred()}}}
                    if recentPR{Label("Nuovo record personale",systemImage:"trophy.fill").foregroundColor(acid).fontWeight(.semibold).padding(10).frame(maxWidth:.infinity,alignment:.leading).background(acid.opacity(0.10),in:RoundedRectangle(cornerRadius:12))};if completed>=exercise.sets,let next=workout.nextIncomplete,next.id != exercise.id,let index=exercises.firstIndex(where:{$0.id==next.id}){Button{exerciseIndex=index}label:{Label("Prossimo: "+next.name,systemImage:"arrow.right")}.buttonStyle(ForgeButtonStyle())};HStack{Button("+ Altro esercizio"){sheet = .set(nil)}.foregroundColor(acid);Spacer();if let started=workout.started,started>0{Text(Date(timeIntervalSince1970:started/1000),style:.timer).font(.system(size:14,weight:.bold)).monospacedDigit()}}
                    ForEach(Array(workout.sets.enumerated().reversed()),id:\.offset){i,s in ForgeRow(symbol:"dumbbell",title:s.exercise,subtitle:"Serie \(i+1)",trailing:"\(pretty(s.weight)) kg × \(pretty(s.reps,digits:0))"){sheet = .set(i)}}
                    if !workout.sets.isEmpty{Button("Termina sessione"){_ = store.finish()}.buttonStyle(ForgeButtonStyle())}
                    Button("Annulla sessione"){confirmDiscard=true}.buttonStyle(ForgeButtonStyle(danger:true))
                }
            }.onAppear {exerciseIndex=exercises.firstIndex(where:{$0.id==workout.activeExercise?.id}) ?? 0;if let e=exercises.indices.contains(exerciseIndex) ? exercises[exerciseIndex]:nil{let prev=workout.sets.last{$0.exercise==e.name} ?? store.data.allSets.last{$0.exercise==e.name};kg=inputNumber(prev?.weight ?? 0);reps=inputNumber(prev?.reps ?? Double(e.reps),digits:0)}}
        }else{Text("Scheda senza esercizi").foregroundColor(subtle);Button("Annulla sessione"){confirmDiscard=true}.buttonStyle(ForgeButtonStyle(danger:true))}
    }
    private var meals:some View {
        let dt=dateKey(day);let total=store.data.totals(dt);let groups=nutritionDays(store.data,query:query)
        return VStack(alignment:.leading,spacing:15){
            HStack{Button{moveMealDay(-1)}label:{Image(systemName:"chevron.left").frame(width:44,height:44)}.buttonStyle(.plain);DatePicker("Giorno",selection:$day,in:...Date(),displayedComponents:.date).labelsHidden().onChange(of:day){_ in history=false};Button{moveMealDay(1)}label:{Image(systemName:"chevron.right").frame(width:44,height:44)}.buttonStyle(.plain).disabled(dt>=dateKey()).opacity(dt>=dateKey() ? 0.3:1);Spacer();Button{sheet = .targets}label:{Image(systemName:"slider.horizontal.3").frame(width:44,height:44).background(panel,in:RoundedRectangle(cornerRadius:12))}.buttonStyle(.plain)}
            ForgeCard(accent:true){VStack(alignment:.leading,spacing:11){HStack{Text(dateLabel(dt)).font(.headline);Spacer();if dt != dateKey(){Button("Oggi"){day=Date();history=false}.foregroundColor(acid).font(.subheadline)}};HStack(spacing:16){RingView(actual:total.kcal,target:store.data.targets.kcal);VStack(alignment:.leading,spacing:9){macro("Proteine",total.protein,store.data.targets.protein);macro("Carboidrati",total.carbs,store.data.targets.carbs);macro("Grassi",total.fat,store.data.targets.fat)}};Text("\(pretty(abs(store.data.targets.kcal-total.kcal),digits:0)) kcal \(total.kcal>store.data.targets.kcal ? "oltre il target":"rimanenti")").font(.footnote).foregroundColor(subtle)}}
            HStack(spacing:10){Button{sheet = .photoMeal(dt)}label:{Label("Foto",systemImage:"camera.fill")}.buttonStyle(ForgeButtonStyle(primary:true)).accessibilityIdentifier("meal.photo");Button{sheet = .addMeal(dt)}label:{Label("Pasto",systemImage:"plus")}.buttonStyle(ForgeButtonStyle()).accessibilityIdentifier("meal.add")}.accessibilityElement(children:.contain)
            Button{sheet = .aiMeal(dt)}label:{Label("Descrivi il pasto all’AI",systemImage:"sparkles").foregroundColor(acid).frame(minHeight:44)}.buttonStyle(.plain)
            Button{sheet = .recipe(dt)}label:{ForgeCard(accent:true){
                HStack(spacing:14){
                    Image(systemName:"book.closed.fill").font(.title2).foregroundColor(acid)
                    VStack(alignment:.leading,spacing:4){
                        Text("Ricette AI").font(.headline)
                        Text("Da quello che hai in casa").font(.footnote).foregroundColor(subtle)
                    }
                    Spacer(minLength:0)
                    Image(systemName:"chevron.right").font(.footnote.weight(.semibold)).foregroundColor(subtle)
                }
            }}.buttonStyle(.plain).accessibilityIdentifier("meal.recipe")
            Picker("Cronologia",selection:$history){Text("Giornata").tag(false);Text("Cronologia").tag(true)}.pickerStyle(.segmented)
            if history{
                TextField("Cerca pasti o ingredienti",text:$query).padding(12).background(panel,in:RoundedRectangle(cornerRadius:12));WeekNutritionCard(days:nutritionWeek(store.data,ending:day),target:store.data.targets.kcal)
                if groups.isEmpty{Text("Nessun pasto trovato.").foregroundColor(subtle)}
                LazyVStack(alignment:.leading,spacing:8){ForEach(groups){g in ForgeCard{VStack(alignment:.leading,spacing:2){HStack{Text(dateLabel(g.key)).font(.headline);Spacer();Text("\(pretty(g.total.kcal,digits:0)) kcal").foregroundColor(acid).font(.subheadline.weight(.semibold))};Text("P \(pretty(g.total.protein)) · C \(pretty(g.total.carbs)) · G \(pretty(g.total.fat))").font(.caption).foregroundColor(subtle);ForEach(g.meals){mealRow($0)}}}}}
            }else{
                let list=store.data.meals.filter{$0.date==dt}.sorted{($0.time ?? "")>($1.time ?? "")}
                if list.isEmpty{Text("Nessun pasto registrato.").foregroundColor(subtle).font(.subheadline)}
                LazyVStack(spacing:0){ForEach(list){mealRow($0)}}
            }
        }
    }
    private func mealRow(_ m:Meal)->some View {ForgeRow(symbol:"fork.knife",title:m.name,subtitle:([m.time,m.grams.flatMap{$0>0 ? "\(pretty($0)) g":nil},m.components.map{"\($0.count) ingredienti"},m.estimated==true ? "Stima":nil].compactMap{$0}).joined(separator:" · "),trailing:"\(pretty(m.kcal,digits:0)) kcal"){sheet = .editMeal(m)}}
    private func moveMealDay(_ step:Int){guard let next=Calendar.current.date(byAdding:.day,value:step,to:day),dateKey(next)<=dateKey() else{return};day=next;history=false}
    private func macro(_ label:String,_ v:Double,_ t:Double)->some View{VStack(alignment:.leading,spacing:4){Text(label).font(.system(size:12)).foregroundColor(subtle);Text("\(pretty(v)) / \(pretty(t)) g").font(.system(size:14,weight:.semibold));ProgressBar(value:v,total:t)}}
    private var profile:some View{let t=store.data.targets;let weights=store.data.weights.sorted{$0.date<$1.date};return VStack(alignment:.leading,spacing:14){ForgeRow(symbol:"person.crop.circle",title:"Configurazione",subtitle:store.data.preferences?.focus.rawValue ?? "Preferenze iniziali"){editSetup=true};AIAvailabilityRow();ForgeRow(symbol:"slider.horizontal.3",title:"Obiettivi",subtitle:"\(pretty(t.kcal,digits:0)) kcal · P \(pretty(t.protein)) C \(pretty(t.carbs)) G \(pretty(t.fat))"){sheet = .targets};ForgeRow(symbol:"chart.bar.xaxis",title:"Progressi e PR",subtitle:"\(store.data.workouts.count) sessioni"){sheet = .progress};HStack{title("Peso");Spacer();Button{sheet = .weight(Weight())}label:{Image(systemName:"plus").frame(width:44,height:44).background(panel,in:RoundedRectangle(cornerRadius:12))}.buttonStyle(.plain)};if let first=weights.first,let last=weights.last{Text("\(pretty(last.weight)) kg").font(.system(size:32,weight:.bold));Text("Variazione · \(pretty(last.weight-first.weight)) kg").foregroundColor(subtle).font(.system(size:13));TrendGraph(values:weights.map(\.weight),zoom:true);ForEach(weights.reversed()){w in ForgeRow(symbol:"scalemass",title:"\(pretty(w.weight)) kg",subtitle:dateLabel(w.date)){sheet = .weight(w)}}}else{Text("Registra la prima pesata.").foregroundColor(subtle)};sectionLine();RestNotificationSettings();sectionLine();ForgeRow(symbol:"square.and.arrow.up",title:"Esporta backup",subtitle:"File JSON · conserva al sicuro"){do{backup=ForgeBackup(try JSONEncoder().encode(store.data));export=true}catch{store.error=error.localizedDescription}};ForgeRow(symbol:"square.and.arrow.down",title:"Importa backup",subtitle:"AuraForge 2 e 3"){importFile=true};ForgeRow(symbol:"externaldrive.badge.icloud",title:"Backup e sincronizzazione",subtitle:"Copie automatiche · iCloud facoltativo"){sheet = .backupSync};ForgeRow(symbol:"arrow.down.circle",title:"Aggiornamenti",subtitle:"Cataloghi e versioni dell’app"){sheet = .updates};Text("Archivio locale · AuraForge 3.0 · Obsidian").font(.system(size:12)).foregroundColor(subtle)}}
}

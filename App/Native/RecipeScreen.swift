import SwiftUI

/// A recipe is requested only after the user explicitly submits their own
/// ingredient list. No nutrition preferences are collected or persisted here.
@MainActor struct RecipeScreen:View {
    let day:String
    @EnvironmentObject private var store:ForgeStore
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var ingredients=""
    @State private var servings=2
    @State private var useDailyTargets=true
    @State private var desiredKcal=""
    @State private var desiredProtein=""
    @State private var resultBudget:RecipeBudget?
    @State private var busy=false
    @State private var recipe:ForgeRecipe?
    @State private var draft:Meal?
    @State private var issue:String?
    @State private var task:Task<Void,Never>?
    @State private var requestID:UUID?
    private var input:String {ingredients.trimmingCharacters(in:.whitespacesAndNewlines)}
    private var available:Bool {ForgePersonalAI.isConfigured}
    private var remaining:Nutrition { RecipeBudget.remaining(target:store.data.targets,consumed:store.data.totals(day)) }
    private var budget:RecipeBudget? {
        let k=desiredKcal.trimmingCharacters(in:.whitespacesAndNewlines),p=desiredProtein.trimmingCharacters(in:.whitespacesAndNewlines)
        let energy=k.isEmpty ? nil:asDouble(k),protein=p.isEmpty ? nil:asDouble(p)
        guard k.isEmpty || energy != nil,p.isEmpty || protein != nil else{return nil}
        let value=RecipeBudget(remaining:useDailyTargets ? remaining:nil,requestedKcal:energy,requestedProtein:protein)
        return value.valid ? value:nil
    }
    var body:some View {
        VStack(alignment:.leading,spacing:17){
            if let draft=draft {
                Button{self.draft=nil}label:{Label("Torna alla ricetta",systemImage:"chevron.left").font(.subheadline.weight(.semibold)).foregroundColor(acid)}
                    .buttonStyle(.plain)
                Text("Una porzione").font(.title2.bold())
                Text("Controlla e correggi calorie e quantità prima di registrare il pasto.").font(.footnote).foregroundColor(subtle)
                MealEditor(original:draft,allowDelete:false)
            }else if let recipe=recipe{
                result(recipe)
            }else{
                form
            }
        }
        .onDisappear{task?.cancel();requestID=nil;task=nil;busy=false}
    }
    private var form:some View{
        VStack(alignment:.leading,spacing:15){
            ForgeCard(accent:true){
                VStack(alignment:.leading,spacing:8){
                    Image(systemName:"fork.knife.circle.fill").font(.system(size:36)).foregroundColor(acid)
                    Text("Cosa hai in cucina?").font(.title.bold())
                    Text("Scrivi gli ingredienti che hai già. Ti propongo una ricetta e le quantità per le tue porzioni.").font(.subheadline).foregroundColor(subtle).fixedSize(horizontal:false,vertical:true)
                }
            }
            Text("Ingredienti disponibili").font(.headline)
            TextField("Es. uova, zucchine, riso, limone…",text:$ingredients,axis:.vertical)
                .lineLimit(4...7).padding(14).background(panel,in:RoundedRectangle(cornerRadius:14))
                .overlay(RoundedRectangle(cornerRadius:14).stroke(rule,lineWidth:0.7))
                .onChange(of:ingredients){if $0.count>600{ingredients=String($0.prefix(600))}}
                .accessibilityLabel("Ingredienti disponibili").accessibilityIdentifier("recipe.ingredients")
                .disabled(busy)
            HStack{
                Text("Porzioni").font(.headline)
                Spacer()
                Button{servings=max(1,servings-1)}label:{Image(systemName:"minus").frame(width:44,height:44).background(panel,in:RoundedRectangle(cornerRadius:12))}
                    .buttonStyle(.plain).disabled(busy || servings<=1).opacity(servings<=1 ? 0.4:1).accessibilityLabel("Meno porzioni")
                Text("\(servings)").font(.title3.bold().monospacedDigit()).frame(minWidth:26).accessibilityIdentifier("recipe.servings")
                Button{servings=min(8,servings+1)}label:{Image(systemName:"plus").frame(width:44,height:44).background(panel,in:RoundedRectangle(cornerRadius:12))}
                    .buttonStyle(.plain).disabled(busy || servings>=8).opacity(servings>=8 ? 0.4:1).accessibilityLabel("Più porzioni")
            }
            targetCard
            if let issue=issue{Label(issue,systemImage:"exclamationmark.circle").font(.footnote).foregroundColor(.orange)}
            if !available {
                ForgeCard{Label("L'assistente non è disponibile al momento. Puoi comunque inserire gli ingredienti.",systemImage:"info.circle").font(.footnote).foregroundColor(subtle)}
            }
            Button{generate()}label:{
                HStack(spacing:9){
                    if busy{ProgressView().tint(.black)}
                    else{Image(systemName:"sparkles")}
                    Text(busy ? "Sto preparando la ricetta…":"Genera ricetta")
                }
            }.buttonStyle(ForgeButtonStyle(primary:true))
                .disabled(busy || input.isEmpty || !available || budget == nil)
                .opacity(busy || input.isEmpty || !available || budget == nil ? 0.65:1)
                .accessibilityIdentifier("recipe.generate")
            if busy{Button("Annulla richiesta"){task?.cancel();requestID=nil;task=nil;busy=false}.font(.footnote).foregroundColor(acid)}
            Text("Ingredienti e riferimenti nutrizionali scelti vengono inviati all’AI solo quando tocchi Genera.").font(.caption).foregroundColor(subtle)
        }
    }
    private var targetCard:some View {
        ForgeCard {
            VStack(alignment:.leading,spacing:10){
                Label("Adatta il pasto",systemImage:"target").font(.headline)
                HStack{
                    StatLabel(label:"Kcal rimanenti",value:pretty(remaining.kcal,digits:0))
                    StatLabel(label:"Proteine rimanenti",value:"\(pretty(remaining.protein,digits:0)) g")
                }
                Toggle("Usa i miei obiettivi del giorno",isOn:$useDailyTargets).tint(acid).accessibilityIdentifier("recipe.useDailyTargets")
                if useDailyTargets && remaining.kcal==0{
                    Text("Hai raggiunto il riferimento calorico del giorno. Puoi scegliere comunque una normale porzione.").font(.caption).foregroundColor(subtle)
                }
                HStack(spacing:8){
                    ForgeField(title:"Kcal desiderate · facoltativo",value:$desiredKcal,numeric:true)
                    ForgeField(title:"Proteine g · facoltativo",value:$desiredProtein,numeric:true)
                }
                .disabled(busy)
                Text(budget == nil ? "Controlla i valori del pasto." : "Indica quanto preferisci per una porzione. Se lasci vuoto, l’AI si orienta sui riferimenti del giorno e sui cibi disponibili.").font(.caption).foregroundColor(budget == nil ? .orange:subtle)
            }
        }.accessibilityIdentifier("recipe.targets").disabled(busy)
    }
    private func result(_ r:ForgeRecipe)->some View {
        VStack(alignment:.leading,spacing:17){
            ForgeCard(accent:true){
                VStack(alignment:.leading,spacing:11){
                    HStack{
                        Image(systemName:"checkmark.seal.fill").foregroundColor(acid)
                        Text("LA TUA RICETTA").font(.caption.weight(.semibold)).tracking(1).foregroundColor(subtle)
                        Spacer()
                    }
                    Text(r.title).font(.system(size:29,weight:.bold,design:.rounded)).fixedSize(horizontal:false,vertical:true)
                    HStack(spacing:15){
                        Label("\(r.minutes) min",systemImage:"clock").font(.subheadline)
                        Label("\(r.servings) porzioni",systemImage:"person.2").font(.subheadline)
                    }.foregroundColor(subtle)
                    Divider().overlay(rule)
                    HStack(alignment:.firstTextBaseline,spacing:5){
                        Text(pretty(r.nutrition.kcal,digits:0)).font(.largeTitle.bold().monospacedDigit()).foregroundColor(acid)
                        Text("kcal per porzione").font(.footnote).foregroundColor(subtle)
                    }
                    HStack{
                        StatLabel(label:"Proteine",value:"\(pretty(r.nutrition.protein)) g")
                        StatLabel(label:"Carboidrati",value:"\(pretty(r.nutrition.carbs)) g")
                        StatLabel(label:"Grassi",value:"\(pretty(r.nutrition.fat)) g")
                    }
                    if let target=resultBudget, let n=target.remaining {
                        Divider().overlay(rule)
                        Text("Dopo una porzione").font(.caption.weight(.semibold))
                        Text("Proteine: \(pretty(max(0,n.protein-r.nutrition.protein),digits:0)) g ancora per il riferimento del giorno").font(.caption).foregroundColor(subtle)
                        if n.kcal>0 {
                            Text(r.nutrition.kcal<=n.kcal ? "\(pretty(n.kcal-r.nutrition.kcal,digits:0)) kcal restanti (stima)" : "Questo pasto supera il riferimento giornaliero residuo.").font(.caption).foregroundColor(subtle)
                        }
                    }
                    if let kcal=resultBudget?.requestedKcal {Text("Riferimento scelto: \(pretty(kcal,digits:0)) kcal per porzione").font(.caption).foregroundColor(subtle)}
                    if let protein=resultBudget?.requestedProtein {Text("Proteine desiderate: \(pretty(protein,digits:0)) g per porzione").font(.caption).foregroundColor(subtle)}
                    Text("Valori approssimativi per una porzione.").font(.caption).foregroundColor(subtle)
                }
            }
            ForgeCard{
                VStack(alignment:.leading,spacing:11){
                    Text("Ingredienti").font(.title2.bold())
                    ForEach(Array(r.ingredients.enumerated()),id:\.offset){_,ingredient in
                        HStack(alignment:.firstTextBaseline,spacing:10){
                            Image(systemName:"circle.fill").font(.system(size:6)).foregroundColor(acid)
                            Text(ingredient.name).font(.subheadline).fixedSize(horizontal:false,vertical:true)
                            Spacer(minLength:5)
                            Text(ingredient.amount).font(.subheadline.weight(.semibold)).foregroundColor(subtle).multilineTextAlignment(.trailing)
                        }.padding(.vertical,2)
                    }
                }
            }
            ForgeCard{
                VStack(alignment:.leading,spacing:15){
                    Text("Preparazione").font(.title2.bold())
                    ForEach(Array(r.steps.enumerated()),id:\.offset){index,step in
                        HStack(alignment:.top,spacing:12){
                            Text("\(index+1)").font(.subheadline.bold()).foregroundColor(.black).frame(width:28,height:28).background(acid,in:Circle())
                            Text(step).font(.subheadline).fixedSize(horizontal:false,vertical:true)
                        }
                    }
                }
            }
            if !r.notes.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{
                ForgeCard{VStack(alignment:.leading,spacing:6){Label("Consiglio",systemImage:"lightbulb").font(.headline).foregroundColor(acid);Text(r.notes).foregroundColor(subtle).font(.footnote)}}
            }
            Text("Verifica ingredienti, conservazione, cottura ed eventuali allergeni: una ricetta AI non garantisce sicurezza alimentare.").font(.caption).foregroundColor(subtle)
            Button{
                var meal=Meal(date:day,name:String(r.title.prefix(120)),estimated:true)
                meal.nutrition=r.nutrition
                draft=meal
            }label:{Label("Registra una porzione",systemImage:"plus.circle.fill")}
                .buttonStyle(ForgeButtonStyle(primary:true)).accessibilityIdentifier("recipe.log")
            Button{
                withAnimation(reduce ? nil:.easeOut(duration:0.22)){recipe=nil;issue=nil}
            }label:{Label("Cambia ingredienti",systemImage:"arrow.counterclockwise")}
                .buttonStyle(ForgeButtonStyle())
        }.accessibilityIdentifier("recipe.result")
    }
    private func generate(){
        guard available,!busy,!input.isEmpty,let context=budget else{return}
        let request=input,amount=servings,id=UUID()
        resultBudget=context
        busy=true;issue=nil;requestID=id
        task=Task{@MainActor in
            defer{if requestID==id{busy=false;requestID=nil;task=nil}}
            do{
                let r=try await ForgePersonalAI.recipe(ingredients:request,servings:amount,budget:context)
                try Task.checkCancellation()
                guard requestID==id else{return}
                withAnimation(reduce ? nil:.easeOut(duration:0.25)){recipe=r}
            }catch is CancellationError{}catch{
                guard requestID==id else{return}
                issue=(error as? ForgeError)?.localizedDescription ?? "Non sono riuscito a generare la ricetta. Riprova."
            }
        }
    }
}

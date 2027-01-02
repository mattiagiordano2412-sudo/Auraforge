import SwiftUI

// Calm, glanceable dashboard cards, no additional datasets or online business advice.
struct ForgeCard<Content:View>:View {
    @Environment(\.forgeRuntime) private var runtime
    var accent=false;@ViewBuilder var content:()->Content
    var body:some View{content().padding(CGFloat(runtime.cardPadding)).frame(maxWidth:.infinity,alignment:.leading).background{RoundedRectangle(cornerRadius:CGFloat(runtime.cardRadius)).fill(LinearGradient(colors:accent ? [acid.opacity(0.10),panel]:[panel,Color(white:0.065)],startPoint:.topLeading,endPoint:.bottomTrailing))}.overlay{RoundedRectangle(cornerRadius:CGFloat(runtime.cardRadius)).stroke(accent ? acid.opacity(0.23):rule.opacity(0.6),lineWidth:1)}}
}
struct StatLabel:View {let label:String;let value:String;var tint:Color = .white;var body:some View{VStack(alignment:.leading,spacing:4){Text(label).font(.footnote.weight(.medium)).foregroundColor(subtle);Text(value).font(.title3.bold()).foregroundColor(tint).minimumScaleFactor(0.65).lineLimit(1)}.frame(maxWidth:.infinity,alignment:.leading)}}
@MainActor struct FinanceDashboard:View {
    @EnvironmentObject var store:ForgeStore
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Binding var sheet:ForgeSheet?
    @State private var date=startOfMonth(Date())
    @State private var category="Tutte"
    @State private var filter="Tutti"
    @State private var query=""
    var body:some View {
        let summary=monthSummary(store.data,date:date)
        let previous=Calendar.current.date(byAdding:.month,value:-1,to:date) ?? date
        let prior=monthSummary(store.data,date:previous)
        let list=summary.movements.filter{m in (category=="Tutte" || (m.category ?? "Altro")==category) && (filter=="Tutti" || (filter=="Entrate" ? m.amount>0:m.amount<0)) && (query.isEmpty || m.name.localizedCaseInsensitiveContains(query))}.sorted{$0.date>$1.date}
        VStack(alignment:.leading,spacing:CGFloat(store.runtime.homeSpacing)){
            ForEach(store.runtime.moneyOrder,id:\.self){block in
                switch block {
                case .business:
            Button{sheet = .businessIdeas}label:{
                ForgeCard(accent:true){
                    HStack(spacing:14){
                        Image(systemName:"lightbulb.max.fill").font(.title2).foregroundColor(acid)
                        VStack(alignment:.leading,spacing:4){
                            Text("Analizza un’idea").font(.headline)
                            Text("Da TikTok o da un video").font(.footnote).foregroundColor(subtle)
                        }
                        Spacer(minLength:0)
                        Image(systemName:"chevron.right").font(.footnote.weight(.semibold)).foregroundColor(subtle)
                    }
                }
            }.buttonStyle(.plain).accessibilityIdentifier("money.businessIdeas")
            case .month:
            HStack{Button{move(-1)}label:{Image(systemName:"chevron.left").frame(width:44,height:44)}.buttonStyle(.plain);Spacer();Text(monthLabel(date)).font(.headline);Spacer();Button{move(1)}label:{Image(systemName:"chevron.right").frame(width:44,height:44)}.buttonStyle(.plain).disabled(monthKey(date)>=monthKey(Date())).opacity(monthKey(date)>=monthKey(Date()) ? 0.3:1)}
            case .balance:
            ForgeCard(accent:true){VStack(alignment:.leading,spacing:8){Text("SALDO DEL MESE").font(.caption.weight(.semibold)).tracking(1).foregroundColor(subtle);Text(euro(summary.net)).font(.system(size:44,weight:.bold,design:.default)).foregroundColor(summary.net>=0 ? acid:.white).lineLimit(1).minimumScaleFactor(0.5);if !summary.movements.isEmpty{TrendGraph(values:summary.chart).id(summary.key)}else{Text("Nessun movimento in questo mese.").font(.footnote).foregroundColor(subtle).padding(.vertical,12)};HStack{StatLabel(label:"Entrate",value:euro(summary.income),tint:acid);StatLabel(label:"Uscite",value:euro(summary.expense))};if !prior.movements.isEmpty{Text("Mese precedente: saldo \(euro(prior.net))").font(.caption).foregroundColor(subtle)}}}
            case .add:
            Button{sheet = .money(Money(date:monthKey(date)==monthKey(Date()) ? dateKey():dateKey(date)))}label:{Label("Registra movimento",systemImage:"plus")}.buttonStyle(ForgeButtonStyle(primary:true))
            case .expenses:
            if !summary.expenseByCategory.isEmpty{ForgeCard{VStack(alignment:.leading,spacing:12){Text("Dove spendi").font(.headline);ForEach(summary.expenseByCategory){c in VStack(alignment:.leading,spacing:4){HStack{Text(c.name).font(.subheadline);Spacer();Text(euro(c.value)).font(.subheadline.weight(.semibold))};ProgressBar(value:c.value,total:summary.expense)}}}}}
            case .goals:
            HStack{Text("Idee e obiettivi").font(.title2.bold());Spacer();Button{sheet = .goal(Goal())}label:{Image(systemName:"plus").frame(width:44,height:44).background(panel,in:RoundedRectangle(cornerRadius:12))}.buttonStyle(.plain)}
            if store.data.ideas.isEmpty{Text("Aggiungi un obiettivo di risparmio.").foregroundColor(subtle).font(.subheadline)}
            ForEach(store.data.ideas){g in Button{sheet = .goal(g)}label:{ForgeCard{VStack(alignment:.leading,spacing:8){HStack{Image(systemName:"target").foregroundColor(acid);Text(g.name).fontWeight(.semibold);Spacer();Text("\(Int(min(999,100*g.saved/max(0.01,g.target))))%").foregroundColor(acid).font(.subheadline.bold())};ProgressBar(value:g.saved,total:g.target);HStack{Text(euro(g.saved)).font(.caption).foregroundColor(subtle);Spacer();Text(euro(g.target)).font(.caption).foregroundColor(subtle)}}}}.buttonStyle(.plain)}
            case .history:
            Text("Movimenti").font(.title2.bold());Picker("Tipo",selection:$filter){ForEach(["Tutti","Entrate","Uscite"],id:\.self){Text($0).tag($0)}}.pickerStyle(.segmented)
            HStack{TextField("Cerca un movimento",text:$query).padding(10).background(panel,in:RoundedRectangle(cornerRadius:11));Picker("Categoria",selection:$category){ForEach(["Tutte"]+moneyCategories,id:\.self){Text($0).tag($0)}}.pickerStyle(.menu)}
            if list.isEmpty{Text("Nessun movimento corrispondente.").foregroundColor(subtle).font(.subheadline)}
            LazyVStack(spacing:0){ForEach(list){m in ForgeRow(symbol:m.amount>0 ? "arrow.down.left.circle":"arrow.up.right.circle",title:m.name,subtitle:dateLabel(m.date)+" · "+(m.category ?? "Altro"),trailing:euro(m.amount),tint:m.amount>0 ? acid:.white){sheet = .money(m)}}}
                }
            }
        }
    }
    private func move(_ step:Int){guard let new=Calendar.current.date(byAdding:.month,value:step,to:date),monthKey(new)<=monthKey(Date()) else{return};withAnimation(reduce ? nil:.easeOut(duration:0.25)){date=new}}
}
struct WeekNutritionCard:View {
    let days:[NutritionDay];let target:Double
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body:some View{ForgeCard{VStack(alignment:.leading,spacing:13){HStack{Text("Ultimi 7 giorni").font(.headline);Spacer();let logged=days.filter{!$0.meals.isEmpty};Text("\(logged.count)/7 registrati").font(.caption).foregroundColor(subtle)}
        let ceiling=max(1,target,days.map{$0.total.kcal}.max() ?? 1)
        HStack(alignment:.bottom,spacing:7){ForEach(days){d in VStack(spacing:6){if !d.meals.isEmpty{Text(pretty(d.total.kcal,digits:0)).font(.caption2).minimumScaleFactor(0.65).lineLimit(1)}else{Text("–").font(.caption2).foregroundColor(subtle)};RoundedRectangle(cornerRadius:6).fill(d.meals.isEmpty ? rule:acid).frame(height:max(6,70*CGFloat(d.total.kcal/ceiling))).animation(reduce ? nil:.easeOut(duration:0.35),value:d.total.kcal);Text(parseDate(d.key).map(weekLabel) ?? "–").font(.caption).foregroundColor(subtle)}.frame(maxWidth:.infinity)}}.frame(height:108,alignment:.bottom)
        Text("Il grafico rappresenta solo i pasti registrati: un giorno vuoto non equivale a zero calorie.").font(.caption).foregroundColor(subtle)}}}
}

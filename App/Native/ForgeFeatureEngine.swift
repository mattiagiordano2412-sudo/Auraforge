import Foundation

// A small, bounded declarative interpreter. Input/update data never executes
// native code and never obtains system or network capabilities. Expressions
// run against explicit local numeric inputs and read-only aggregate metrics.
enum ForgeRuleOp: String, Codable {
    case constant, input, metric, add, subtract, multiply, divide, minimum, maximum
    case greater, less, equal, absolute, round, choose
}
struct ForgeRuleInstruction: Codable {
    let op: ForgeRuleOp
    var value: Double? = nil
    var key: String? = nil
}
struct ForgeRule: Codable {
    let instructions: [ForgeRuleInstruction]
    static let metrics: Set<String> = ["kcalRemaining","proteinRemaining","kcalConsumed","proteinConsumed","dailyKcal","dailyProtein","monthlyBalance","workoutCount"]
    static func bounded(_ value: Double) -> Bool { value.isFinite && abs(value) <= 1_000_000_000 }
    func validate(inputs: Set<String>) -> Bool {
        guard (1...64).contains(instructions.count) else { return false }
        var depth=0
        for i in instructions {
            switch i.op {
            case .constant:
                guard let v=i.value,Self.bounded(v),i.key==nil else{return false};depth+=1
            case .input:
                guard let key=i.key,inputs.contains(key),i.value==nil else{return false};depth+=1
            case .metric:
                guard let key=i.key,Self.metrics.contains(key),i.value==nil else{return false};depth+=1
            case .absolute,.round:
                guard depth>=1,i.value==nil,i.key==nil else{return false}
            case .choose:
                guard depth>=3,i.value==nil,i.key==nil else{return false};depth-=2
            default:
                guard depth>=2,i.value==nil,i.key==nil else{return false};depth-=1
            }
            guard depth<=24 else{return false}
        }
        return depth==1
    }
    func evaluate(inputs:[String:Double],metrics:[String:Double]) -> Double? {
        guard validate(inputs:Set(inputs.keys)) else{return nil}
        var stack:[Double]=[]
        for i in instructions {
            let v:Double
            switch i.op {
            case .constant:v=i.value!
            case .input:guard let x=inputs[i.key!] else{return nil};v=x
            case .metric:guard let x=metrics[i.key!] else{return nil};v=x
            case .absolute:v=abs(stack.removeLast())
            case .round:v=stack.removeLast().rounded()
            case .choose:let no=stack.removeLast(),yes=stack.removeLast(),condition=stack.removeLast();v=condition != 0 ? yes:no
            default:
                let b=stack.removeLast(),a=stack.removeLast()
                switch i.op {
                case .add:v=a+b
                case .subtract:v=a-b
                case .multiply:v=a*b
                case .divide:guard b != 0 else{return nil};v=a/b
                case .minimum:v=min(a,b)
                case .maximum:v=max(a,b)
                case .greater:v=a>b ? 1:0
                case .less:v=a<b ? 1:0
                case .equal:v=a==b ? 1:0
                default:return nil
                }
            }
            guard Self.bounded(v) else{return nil}
            stack.append(v)
        }
        return stack.last
    }
}
enum ForgeFeatureFieldKind: String, Codable {case number, toggle, text}
struct ForgeFeatureField: Codable, Identifiable {
    let id:String
    let label:String
    let kind:ForgeFeatureFieldKind
    var minimum:Double?=nil
    var maximum:Double?=nil
    var step:Double?=nil
    var initial:Double?=nil
    var valid:Bool {
        guard ForgeFeaturePage.validID(id),ForgeFeaturePage.validText(label,limit:64) else{return false}
        switch kind {
        case .number:
            guard let lo=minimum,let hi=maximum,let step=step,let initial=initial,
                  ForgeRule.bounded(lo),ForgeRule.bounded(hi),ForgeRule.bounded(step),ForgeRule.bounded(initial),
                  lo<hi,step>0,step<=hi-lo,(lo...hi).contains(initial) else{return false}
            return true
        case .toggle:return minimum==nil && maximum==nil && step==nil && (initial==0 || initial==1)
        case .text:return minimum==nil && maximum==nil && step==nil && initial==nil
        }
    }
    func sanitized(_ v:Double?) -> Double {
        let n=v ?? initial ?? 0
        switch kind {
        case .number:return n.isFinite ? min(max(n,minimum ?? 0),maximum ?? 0):initial ?? 0
        case .toggle:return n==1 ? 1:0
        case .text:return 0
        }
    }
}
enum ForgeFeatureBlockKind: String, Codable {case text, field, result, button, link}
enum ForgeFeatureAction: String, Codable {case save, reset, set, recipe, photo, workout, business}
struct ForgeFeatureBlock: Codable, Identifiable {
    let id:String
    let kind:ForgeFeatureBlockKind
    var title:String?=nil
    var field:String?=nil
    var unit:String?=nil
    var rule:ForgeRule?=nil
    var visibleWhen:ForgeRule?=nil
    var action:ForgeFeatureAction?=nil
    var destination:String?=nil
    func valid(fields:[String:ForgeFeatureField],pages:Set<String>) -> Bool {
        let inputs=Set(fields.values.filter{$0.kind != .text}.map(\.id))
        guard ForgeFeaturePage.validID(id),title.map({ForgeFeaturePage.validText($0,limit:280)}) ?? true,
              unit.map({ForgeFeaturePage.validText($0,limit:12)}) ?? true,
              visibleWhen?.validate(inputs:inputs) ?? true else{return false}
        switch kind {
        case .text:return title != nil && field==nil && unit==nil && rule==nil && action==nil && destination==nil
        case .field:return field.flatMap{fields[$0]} != nil && title==nil && unit==nil && rule==nil && action==nil && destination==nil
        case .result:return title != nil && rule?.validate(inputs:inputs)==true && field==nil && action==nil && destination==nil
        case .link:return title != nil && destination.map{pages.contains($0)}==true && field==nil && unit==nil && rule==nil && action==nil
        case .button:
            guard title != nil,let action=action,unit==nil,destination==nil else{return false}
            if action == .set{return field.map{inputs.contains($0)}==true && rule?.validate(inputs:inputs)==true}
            return field==nil && rule==nil
        }
    }
}
struct ForgeFeaturePage: Codable, Identifiable {
    let id:String
    let title:String
    let fields:[ForgeFeatureField]
    let blocks:[ForgeFeatureBlock]
    static func validID(_ value:String)->Bool {
        (1...40).contains(value.count) && value.unicodeScalars.allSatisfy{ CharacterSet(charactersIn:"abcdefghijklmnopqrstuvwxyz0123456789_-").contains($0) }
    }
    static func validText(_ value:String,limit:Int)->Bool {
        !value.isEmpty && value.count<=limit && !value.contains("://") && !value.lowercased().contains("gsk_") &&
        value.unicodeScalars.allSatisfy{!CharacterSet.controlCharacters.contains($0)}
    }
    func valid(pages:Set<String>)->Bool {
        guard Self.validID(id),Self.validText(title,limit:64),fields.count<=16,(1...32).contains(blocks.count),
              Set(fields.map(\.id)).count==fields.count,Set(blocks.map(\.id)).count==blocks.count,
              fields.allSatisfy({$0.valid}) else{return false}
        let lookup=Dictionary(uniqueKeysWithValues:fields.map{($0.id,$0)})
        return blocks.allSatisfy{$0.valid(fields:lookup,pages:pages)}
    }
}
struct ForgeFeaturePack: Codable {
    let pages:[ForgeFeaturePage]
    var valid:Bool {
        guard pages.count<=12,Set(pages.map(\.id)).count==pages.count else{return false}
        let ids=Set(pages.map(\.id))
        return pages.allSatisfy{$0.valid(pages:ids)}
    }
}

#if os(iOS)
import SwiftUI

@MainActor struct ForgeFeatureHub: View {
    @EnvironmentObject private var store:ForgeStore
    let pages:[ForgeFeaturePage]
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            ForEach(pages){page in
                NavigationLink {ForgeFeatureScreen(page:page,pages:pages)} label: {
                    ForgeCard {HStack{Image(systemName:"square.grid.2x2").foregroundColor(acid);Text(page.title).font(.headline);Spacer();Image(systemName:"chevron.right").foregroundColor(subtle)}}
                }.buttonStyle(.plain)
            }
        }
        .navigationTitle("Strumenti")
    }
}
@MainActor struct ForgeFeatureScreen:View {
    @EnvironmentObject private var store:ForgeStore
    let page:ForgeFeaturePage
    let pages:[ForgeFeaturePage]
    @State private var numbers:[String:Double]=[:]
    @State private var texts:[String:String]=[:]
    @State private var initialized=false
    @State private var notice=""
    @State private var native:ForgeSheet?
    private var metrics:[String:Double] {
        let t=store.data.targets,d=store.data.totals(dateKey())
        return ["kcalRemaining":t.kcal-d.kcal,"proteinRemaining":t.protein-d.protein,"kcalConsumed":d.kcal,"proteinConsumed":d.protein,"dailyKcal":t.kcal,"dailyProtein":t.protein,"monthlyBalance":monthSummary(store.data).net,"workoutCount":Double(store.data.workouts.count)]
    }
    private var key:String {"ForgeFeatures.local."+page.id}
    private struct Saved:Codable {let numbers:[String:Double];let texts:[String:String]}
    private func restore(){
        var saved:Saved?
        if let data=UserDefaults.standard.data(forKey:key),data.count<=32_000 {
            saved=try? JSONDecoder().decode(Saved.self,from:data)
        }
        for f in page.fields {
            if f.kind == .text{texts[f.id]=String((saved?.texts[f.id] ?? "").prefix(500))}
            else{numbers[f.id]=f.sanitized(saved?.numbers[f.id])}
        }
        initialized=true
    }
    private func evaluate(_ expression:ForgeRule?)->Double? {expression?.evaluate(inputs:numbers,metrics:metrics)}
    private func visible(_ block:ForgeFeatureBlock)->Bool {
        guard let rule=block.visibleWhen else{return true}
        return (evaluate(rule) ?? 0) != 0
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14){
                ForEach(page.blocks){b in if visible(b){block(b)}}
                if !notice.isEmpty{Text(notice).font(.footnote).foregroundColor(subtle)}
            }.padding(20)
        }
        .navigationTitle(page.title).background(obsidian.ignoresSafeArea())
        .onAppear{if !initialized{restore()}}
        .sheet(item:$native){item in SheetHost(item:item,onStart:{routine,p in _=store.start(routine,estimate:p);native=nil}).environmentObject(store)}
    }
    @ViewBuilder private func block(_ b:ForgeFeatureBlock)->some View {
        switch b.kind {
        case .text:Text(verbatim:b.title ?? "").foregroundColor(subtle).fixedSize(horizontal:false,vertical:true)
        case .result:
            ForgeCard{VStack(alignment:.leading,spacing:5){Text(verbatim:b.title ?? "").font(.subheadline);if let value=evaluate(b.rule){Text(pretty(value,digits:1)+(b.unit.map{" "+$0} ?? "")).font(.largeTitle.bold().monospacedDigit()).foregroundColor(acid)}else{Text("—").foregroundColor(subtle)}}}
        case .field:
            if let f=page.fields.first(where:{$0.id==b.field}){input(f)}
        case .button:
            Button(b.title ?? "Continua"){perform(b)}.buttonStyle(ForgeButtonStyle(primary:true))
        case .link:
            if let target=pages.first(where:{$0.id==b.destination}){
                NavigationLink{AnyView(ForgeFeatureScreen(page:target,pages:pages))}label:{Label(b.title ?? target.title,systemImage:"arrow.right")}.buttonStyle(ForgeButtonStyle())
            }
        }
    }
    @ViewBuilder private func input(_ f:ForgeFeatureField)->some View {
        switch f.kind {
        case .number:
            let value=Binding<Double>(get:{f.sanitized(numbers[f.id])},set:{numbers[f.id]=f.sanitized($0)})
            ForgeCard{VStack(alignment:.leading){Text(verbatim:f.label).font(.subheadline);Text(pretty(value.wrappedValue,digits:1)).font(.title2.bold().monospacedDigit());Slider(value:value,in:(f.minimum ?? 0)...(f.maximum ?? 1),step:f.step ?? 1).tint(acid)}}
        case .toggle:
            Toggle(f.label,isOn:Binding(get:{numbers[f.id]==1},set:{numbers[f.id]=$0 ? 1:0})).tint(acid)
        case .text:
            VStack(alignment:.leading,spacing:6){Text(verbatim:f.label).font(.subheadline);TextField(f.label,text:Binding(get:{texts[f.id] ?? ""},set:{texts[f.id]=String($0.prefix(500))}),axis:.vertical).lineLimit(2...5).padding(10).background(panel,in:RoundedRectangle(cornerRadius:12))}
        }
    }
    private func perform(_ block:ForgeFeatureBlock){
        guard let action=block.action else{return}
        switch action {
        case .save:
            if let data=try? JSONEncoder().encode(Saved(numbers:numbers,texts:texts)),data.count<=32_000{UserDefaults.standard.set(data,forKey:key);notice="Salvato su questo dispositivo."}
        case .reset:
            for f in page.fields{if f.kind == .text{texts[f.id]=""}else{numbers[f.id]=f.sanitized(nil)}};notice=""
        case .set:
            if let f=page.fields.first(where:{$0.id==block.field}),let result=evaluate(block.rule){numbers[f.id]=f.sanitized(result)}
        case .recipe:native = .recipe(dateKey())
        case .photo:native = .photoMeal(dateKey())
        case .workout:native = .aiWorkout
        case .business:native = .businessIdeas
        }
    }
}
#endif

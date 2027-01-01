import SwiftUI

/// The energy target is chosen by the user. Adjusting it redistributes the same
/// macro proportions immediately; manually changing grams is still supported.
@MainActor struct CalorieTargetFields:View {
    @Binding var kcal:String
    @Binding var protein:String
    @Binding var carbs:String
    @Binding var fat:String
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var anchor:Nutrition?
    private var current:Nutrition? { readNutrition(kcal,protein,carbs,fat) }
    private var selected:Double {
        let v=asDouble(kcal) ?? Nutrition().kcal
        return v.isFinite ? min(ForgeDailyTargets.calories.upperBound,max(ForgeDailyTargets.calories.lowerBound,v)):Nutrition().kcal
    }
    private var slider:Binding<Double> {
        Binding(get:{selected},set:{setEnergy($0,updateText:true)})
    }
    private var energyText:Binding<String> {
        Binding(get:{kcal},set:{value in
            kcal=value
            if let parsed=asDouble(value),ForgeDailyTargets.calories.contains(parsed) {
                setEnergy(parsed,updateText:false)
            }
        })
    }
    var body:some View {
        VStack(alignment:.leading,spacing:15){
            ForgeCard(accent:true){
                VStack(alignment:.leading,spacing:12){
                    HStack{
                        Text("LIMITE GIORNALIERO").font(.caption.weight(.semibold)).tracking(1).foregroundColor(subtle)
                        Spacer()
                        Image(systemName:"flame.fill").foregroundColor(acid)
                    }
                    HStack(alignment:.firstTextBaseline,spacing:6){
                        if #available(iOS 17.0,*) {
                            Text((asDouble(kcal).map{ $0.isFinite ? pretty($0,digits:0):"—" }) ?? "—")
                                .contentTransition(.numericText())
                                .font(.system(size:43,weight:.bold,design:.rounded)).monospacedDigit()
                        } else {
                            Text((asDouble(kcal).map{ $0.isFinite ? pretty($0,digits:0):"—" }) ?? "—")
                                .font(.system(size:43,weight:.bold,design:.rounded)).monospacedDigit()
                        }
                        Text("kcal").font(.headline).foregroundColor(subtle)
                    }.accessibilityLabel("Limite calorico \(pretty(selected,digits:0)) calorie")
                    Slider(value:slider,in:ForgeDailyTargets.calories,step:25)
                        .tint(acid).accessibilityLabel("Limite giornaliero calorie")
                        .accessibilityValue("\(pretty(selected,digits:0)) calorie").accessibilityIdentifier("target.calories.slider")
                    HStack{
                        Text(pretty(ForgeDailyTargets.calories.lowerBound,digits:0))
                        Spacer()
                        Text(pretty(ForgeDailyTargets.calories.upperBound,digits:0))
                    }.font(.caption.monospacedDigit()).foregroundColor(subtle)
                    ForgeField(title:"Energia · kcal",value:energyText,numeric:true)
                }
            }
            HStack{
                Text("I tuoi macro").font(.headline)
                Spacer(minLength:4)
                Button("Allinea"){setEnergy(selected,updateText:true)}.font(.footnote.weight(.semibold)).foregroundColor(acid)
            }
            macroDistribution
            LazyVGrid(columns:dynamicType.isAccessibilitySize ? [GridItem(.flexible())]:[GridItem(.flexible()),GridItem(.flexible()),GridItem(.flexible())],spacing:9){
                ForgeField(title:"Proteine · g",value:manualMacro($protein),numeric:true)
                ForgeField(title:"Carboidrati · g",value:manualMacro($carbs),numeric:true)
                ForgeField(title:"Grassi · g",value:manualMacro($fat),numeric:true)
            }
            if let n=current {
                let implied=ForgeDailyTargets.macroEnergy(n)
                Text("Energia dai macro: \(pretty(implied,digits:0)) kcal")
                    .font(.footnote.weight(.medium)).foregroundColor(abs(implied-n.kcal)>20 ? .orange:subtle)
                    .accessibilityIdentifier("target.macroEnergy")
                if abs(implied-n.kcal)>20 {
                    Text("Hai un limite diverso dalla somma dei macro. Tocca Allinea per farli coincidere mantenendo le proporzioni.").font(.caption).foregroundColor(subtle)
                }
            }
            if let v=asDouble(kcal),!ForgeDailyTargets.calories.contains(v) {
                Text("Per modificare il limite, inserisci un valore compreso fra 1.200 e 6.000 kcal.").foregroundColor(.orange).font(.caption)
            }
        }
        // Capture existing user macros from the first interaction, not from stale view initialization.
        .onDisappear{anchor=nil}
    }
    private var macroDistribution:some View {
        let n=current ?? .zero
        let p=max(0,n.protein*4),c=max(0,n.carbs*4),f=max(0,n.fat*9)
        let total=max(1,p+c+f)
        return GeometryReader{g in
            let w=max(0,g.size.width-6)
            HStack(spacing:3){
                Capsule().fill(acid).frame(width:w*CGFloat(p/total))
                Capsule().fill(Color(red:0.43,green:0.66,blue:1)).frame(width:w*CGFloat(c/total))
                Capsule().fill(Color(red:1,green:0.66,blue:0.34)).frame(width:w*CGFloat(f/total))
            }.animation(reduce ? nil:.easeOut(duration:0.24),value:n)
        }.frame(height:8).accessibilityHidden(true)
    }
    private func manualMacro(_ value:Binding<String>)->Binding<String>{
        Binding(get:{value.wrappedValue},set:{v in
            value.wrappedValue=v
            if let n=current,ForgeDailyTargets.macroEnergy(n)>0 {anchor=n}
            else {anchor=nil}
        })
    }
    private func setEnergy(_ value:Double,updateText:Bool){
        let ref=anchor ?? current ?? Nutrition()
        guard let n=ForgeDailyTargets.rebalanced(calories:value,preserving:ref) else{return}
        if anchor==nil {anchor=ref}
        withAnimation(reduce ? nil:.easeOut(duration:0.22)){
            if updateText{kcal=inputNumber(n.kcal,digits:0)}
            protein=inputNumber(n.protein,digits:1)
            carbs=inputNumber(n.carbs,digits:1)
            fat=inputNumber(n.fat,digits:1)
        }
    }
}

/// Status, not a settings affordance. No credentials or provider controls.
@MainActor struct AIAvailabilityRow:View {
    private var ready:Bool {ForgePersonalAI.isConfigured || ForgeConnection.active() != nil}
    var body:some View{
        HStack(spacing:11){
            Image(systemName:"sparkles").font(.title3).foregroundColor(ready ? acid:subtle)
            VStack(alignment:.leading,spacing:3){
                Text("Assistente AI").font(.subheadline.weight(.semibold))
                Text(ready ? "Pronto all’uso":"Non disponibile al momento").font(.caption).foregroundColor(subtle)
            }
            Spacer()
            Image(systemName:ready ? "checkmark.circle.fill":"circle.dotted").foregroundColor(ready ? acid:subtle)
        }.padding(.vertical,9).accessibilityElement(children:.combine).accessibilityIdentifier("ai.availability")
    }
}

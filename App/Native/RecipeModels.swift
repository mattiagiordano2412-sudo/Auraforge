import Foundation

enum KitchenAppliance:String,CaseIterable,Identifiable,Hashable {
    case stove="Fornelli", oven="Forno", microwave="Microonde", airFryer="Friggitrice ad aria", blender="Frullatore", grill="Piastra", steam="Vaporiera", none="Nessuna cottura"
    var id:String{rawValue}
    var icon:String{switch self{case .stove:return "flame";case .oven:return "oven";case .microwave:return "microwave";case .airFryer:return "fan";case .blender:return "circle.grid.cross";case .grill:return "rectangle.grid.1x2";case .steam:return "humidity";case .none:return "leaf"}}
    static func valid(_ selected:Set<Self>)->Bool{!selected.isEmpty && (!selected.contains(.none) || selected.count==1)}
    static func toggling(_ option:Self, in selected:Set<Self>)->Set<Self>{
        var result=selected
        if result.contains(option){result.remove(option)}
        else if option == .none{result=[.none]}
        else{result.remove(.none);result.insert(option)}
        return result
    }
}
struct RecipeIngredient:Codable,Equatable,Identifiable {
    let name:String
    let amount:String
    var id:String{name+"|"+amount}
    var valid:Bool{!name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && name.count<=100 && !amount.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && amount.count<=100 && ![name,amount].contains{$0.lowercased().contains("gsk_")}}
}
struct ForgeRecipe:Codable,Equatable {
    let title:String
    let servings:Int
    let minutes:Int
    let ingredients:[RecipeIngredient]
    let steps:[String]
    let nutrition:Nutrition
    let notes:String
    var valid:Bool {
        !title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && title.count<=100 &&
        (1...8).contains(servings) && (1...240).contains(minutes) &&
        (1...24).contains(ingredients.count) && ingredients.allSatisfy(\.valid) &&
        (1...12).contains(steps.count) && steps.allSatisfy{!$0.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && $0.count<=500} &&
        nutrition.valid && nutrition.kcal<=3000 && nutrition.protein<=250 && nutrition.carbs<=500 && nutrition.fat<=250 &&
        notes.count<=500 && !([title,notes]+steps).contains{$0.lowercased().contains("gsk_")}
    }
}

/// A meal planning reference derived only from user-entered targets and totals.
/// A reached daily target is not a prohibition on eating or a requirement to restrict.
struct RecipeBudget:Equatable {
    let remaining:Nutrition?
    let requestedKcal:Double?
    let requestedProtein:Double?
    static func remaining(target:Nutrition,consumed:Nutrition)->Nutrition {
        .init(kcal:max(0,target.kcal-consumed.kcal),protein:max(0,target.protein-consumed.protein),carbs:max(0,target.carbs-consumed.carbs),fat:max(0,target.fat-consumed.fat))
    }
    var valid:Bool {
        (remaining?.valid ?? true) &&
        (requestedKcal.map{$0.isFinite && (1...3000).contains($0)} ?? true) &&
        (requestedProtein.map{$0.isFinite && (0...250).contains($0)} ?? true)
    }
    var payload:[String:Any] {
        var result:[String:Any]=[:]
        if let n=remaining {
            if n.kcal>0 {result["kcal_rimanenti_giornaliere"]=n.kcal.rounded()}
            if n.protein>0 {result["proteine_rimanenti_g"]=n.protein.rounded()}
            if n.carbs>0 {result["carboidrati_rimanenti_g"]=n.carbs.rounded()}
            if n.fat>0 {result["grassi_rimanenti_g"]=n.fat.rounded()}
        }
        if let n=requestedKcal {result["kcal_desiderate_per_porzione"]=n}
        if let n=requestedProtein {result["proteine_desiderate_per_porzione_g"]=n}
        return result
    }
}

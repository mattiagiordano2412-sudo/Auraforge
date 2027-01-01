import Foundation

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

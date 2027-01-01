import Foundation
@main struct PersonalAIChecks {
    static func main() async throws {
        let refs=try Data(contentsOf:URL(fileURLWithPath:"App/NutritionData/nutrition_reference.json"))
        let index=try Data(contentsOf:URL(fileURLWithPath:"App/NutritionData/nutrition_index.json"))
        let labels=try Data(contentsOf:URL(fileURLWithPath:"App/NutritionData/official_labels.json"))
        func check(_ condition:Bool,_ message:String){precondition(condition,message)}
        check(!ForgePersonalAI.isConfigured,"No API key in public CI bundle")
        let generic="""
        {"items":[{"name":"Mela","reference":"Apples, raw, with skin","grams":182,"low_grams":120,"high_grams":240,"kcal":52,"protein":0.3,"carbs":13.8,"fat":0.2,"brand":"","product":"","product_type":"generic","units":1,"portion_hint":"whole_medium"}],"notes":"Stima"}
        """
        let apple=try await PersonalNutrition.review(data:Data(generic.utf8),totalGrams:154,plateCM:nil,referenceData:refs,indexData:index,labelData:labels,allowOnline:false)
        check(apple.valid && apple.items[0].grams==154 && apple.items[0].source.hasPrefix("USDA"),"Measured mass and USDA match")
        check(abs(apple.totals.kcal-80.08)<0.3,"Reference calories")
        let food="""
        {"items":[{"name":"Big Mac","reference":"","grams":230,"low_grams":150,"high_grams":260,"kcal":500,"protein":30,"carbs":40,"fat":20,"brand":"McDonalds","product":"Big Mac","product_type":"fastfood","units":1,"portion_hint":"unknown"}],"notes":"Stima"}
        """
        let mac=try await PersonalNutrition.review(data:Data(food.utf8),totalGrams:nil,plateCM:nil,referenceData:refs,indexData:index,labelData:labels,allowOnline:false)
        check(mac.valid && mac.totals.kcal==544 && mac.totals.protein==27 && mac.items[0].selected_match?.basis=="serving","Official Big Mac per serving")
        let packaged="""
        {"items":[{"name":"Nutella","reference":"","grams":15,"low_grams":10,"high_grams":25,"kcal":520,"protein":6,"carbs":50,"fat":30,"brand":"Ferrero","product":"Nutella","product_type":"packaged","units":1,"portion_hint":"unknown"}],"notes":"Stima"}
        """
        let jar=try await PersonalNutrition.review(data:Data(packaged.utf8),totalGrams:nil,plateCM:nil,referenceData:refs,indexData:index,labelData:labels,allowOnline:false)
        check(jar.valid && jar.items[0].per100.kcal==539 && abs(jar.totals.kcal-80.85)<0.01,"Manufacturer Nutella label")
        let rawLabels=try JSONDecoder().decode(PersonalNutrition.Labels.self,from:labels)
        let row=rawLabels.fastfood.first{$0.match.name=="Big Mac"}!
        let html="<h1>Big Mac</h1><p>Per porzione Per 100 gr</p><p>Calorie kJ 2100 Calorie kcal 544 kcal Proteine 27 g Carboidrati 42 g Grassi 29 g</p><p>Calorie kJ 900 Calorie kcal 231 kcal Proteine 12 g Carboidrati 18 g Grassi 12 g</p><p>Di seguito l’elenco degli allergeni</p>"
        check(PersonalNutrition.parseFastFood(html,row:row)?.0.nutrition.kcal==544,"Strict official HTML parse")
        check(PersonalNutrition.parseFastFood(html.replacingOccurrences(of:"Big Mac",with:"McChicken"),row:row)==nil,"Reject wrong label")
        check(PersonalNutrition.number(true,range:0...100)==nil,"Reject boolean number")
        check(PersonalNutrition.validGTIN("4006381333931") && !PersonalNutrition.validGTIN("4006381333932") && !PersonalNutrition.validGTIN("00000000"),"GTIN checksum validation")
        do{_ = try await PersonalNutrition.review(data:Data("{\"error\":\"no_food\"}".utf8),totalGrams:nil,plateCM:nil,referenceData:refs,indexData:index,labelData:labels,allowOnline:false);fatalError("Expected no food rejection")}catch PersonalPhotoError.noFood{}
        let recipeJSON = #"{"title":"Pasta con tonno e pomodoro","servings":2,"minutes":20,"ingredients":[{"name":"pasta","amount":"200g"},{"name":"pomodori","amount":"200g"},{"name":"tonno in scatola","amount":"120g"},{"name":"olio d'oliva","amount":"15ml"},{"name":"acqua","amount":"q.b."},{"name":"sale","amount":"q.b."}],"steps":["Cuocere la pasta in abbondante acqua salata per 10-12 minuti, scolandola al dente.","Nel frattempo, scaldare l'olio in una padella e aggiungere i pomodori a cubetti, cuocendo per 3-4 minuti fino a che si ammorbidiscano.","Aggiungere il tonno sgocciolato, mescolare bene, salare a piacere e lasciare insaporire per un minuto.","Scolare la pasta e unirla al condimento, mescolando per amalgamare i sapori. Servire caldo."],"nutrition":{"kcal":510,"protein":28,"carbs":80.5,"fat":8.5},"notes":"Può essere servito con una spolverata di pepe nero o prezzemolo tritato se disponibile. Se il tonno non è in scatola, utilizzare tonno fresco e cuocerlo brevemente nella padella con i pomodori. Assicurarsi che la pasta sia ben scolata per evitare un piatto troppo liquido."}"#
        let recipe=try JSONDecoder().decode(ForgeRecipe.self,from:Data(recipeJSON.utf8))
        check(recipe.valid && recipe.servings==2 && !recipe.steps.isEmpty,"Live recipe response decode")
        let leftover=RecipeBudget.remaining(target:Nutrition(kcal:2100,protein:140,carbs:230,fat:70),consumed:Nutrition(kcal:1500,protein:80,carbs:190,fat:60))
        check(leftover.kcal==600 && leftover.protein==60,"Daily remaining calories and protein")
        let goal=RecipeBudget(remaining:leftover,requestedKcal:500,requestedProtein:40)
        check(goal.valid && goal.payload["kcal_desiderate_per_porzione"] as? Double==500 && goal.payload["proteine_rimanenti_g"] as? Double==60,"Recipe planning payload")
        let reached=RecipeBudget(remaining:.zero,requestedKcal:nil,requestedProtein:nil)
        check(reached.payload.isEmpty,"No restrictive zero-calorie cap")
        check(!RecipeBudget(remaining:nil,requestedKcal:-1,requestedProtein:5).valid,"Reject invalid target")
        print("Personal AI checks passed: measured portions, USDA, exact Italian brands, official page parser and validation")
    }
}

import Foundation

func forgeID() -> String { UUID().uuidString }
func dateKey(_ date: Date = Date()) -> String {
    let c = Calendar(identifier: .gregorian).dateComponents(in: .current, from: date)
    return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
}
func parseDate(_ key: String) -> Date? {
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.dateFormat = "yyyy-MM-dd"; f.isLenient = false
    guard let d = f.date(from: key), dateKey(d) == key else { return nil }; return d
}
func dateLabel(_ key: String) -> String {
    if key == dateKey() { return "Oggi" }
    guard let d = parseDate(key) else { return key }
    let f=DateFormatter();f.locale=Locale(identifier:"it_IT");f.dateFormat="dd MMM yyyy";return f.string(from:d)
}
func pretty(_ x: Double, digits: Int = 1) -> String {
    let f=NumberFormatter();f.locale=Locale(identifier:"it_IT");f.numberStyle = .decimal;f.maximumFractionDigits=digits;f.minimumFractionDigits=0;return f.string(from:NSNumber(value:x)) ?? String(x)
}
func weekLabel(_ date:Date)->String { let f=DateFormatter();f.locale=Locale(identifier:"it_IT");f.dateFormat="EEEEE";return f.string(from:date).uppercased() }
func euro(_ x: Double) -> String { pretty(x, digits: 2) + " €" }
func inputNumber(_ x: Double, digits: Int = 2) -> String { let f=NumberFormatter();f.locale=Locale(identifier:"it_IT");f.numberStyle = .decimal;f.usesGroupingSeparator=false;f.maximumFractionDigits=digits;f.minimumFractionDigits=0;return f.string(from:NSNumber(value:x)) ?? String(x) }
func asDouble(_ value: String) -> Double? { Double(value.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")) }

struct Nutrition: Codable, Equatable {
    var kcal: Double = 1850, protein: Double = 180, carbs: Double = 220, fat: Double = 70
    static let zero = Nutrition(kcal: 0, protein: 0, carbs: 0, fat: 0)
    static func + (l: Self, r: Self) -> Self { .init(kcal: l.kcal+r.kcal, protein: l.protein+r.protein, carbs: l.carbs+r.carbs, fat: l.fat+r.fat) }
    func scaled(_ ratio: Double) -> Self { .init(kcal: kcal*ratio, protein: protein*ratio, carbs: carbs*ratio, fat: fat*ratio) }
    var valid: Bool { [kcal,protein,carbs,fat].allSatisfy{ $0.isFinite && $0 >= 0 && $0 <= 100000 } }
}
/// UI limits for the user's own manually chosen energy target, not a medical recommendation.
enum ForgeDailyTargets {
    static let calories = 1200.0...6000.0
    static func macroEnergy(_ n:Nutrition)->Double { n.protein*4+n.carbs*4+n.fat*9 }
    static func rebalanced(calories target:Double, preserving reference:Nutrition)->Nutrition? {
        guard target.isFinite,calories.contains(target) else{return nil}
        // Retain the user's proportions; if they are empty/invalid, retain the app's original
        // macro balance as a neutral starting point. Never infer a calorie deficit from a goal.
        let ref=reference.valid && macroEnergy(reference)>0 ? reference : Nutrition()
        let ratio=target/macroEnergy(ref)
        let protein=(ref.protein*ratio*10).rounded()/10
        let carbs=(ref.carbs*ratio*10).rounded()/10
        // Correct rounding against the user's energy limit, with no negative macro.
        let remaining=max(0,target-protein*4-carbs*4)
        let fat=(remaining/9*10).rounded()/10
        return Nutrition(kcal:target,protein:protein,carbs:carbs,fat:fat)
    }
}
struct NutritionMatch:Codable,Equatable,Identifiable {
    var name:String;var brand:String?;var source:String;var source_url:String;var basis:String;var serving_grams:Double?;var serving_units:Double?;var nutrition:Nutrition;var country:String?;var source_date:String?
    var id:String { source_url+name+basis }
    var valid:Bool { !name.isEmpty && name.count<=160 && source.count<=120 && (basis=="100g" || basis=="serving") && URL(string:source_url)?.scheme=="https" && nutrition.valid && nutrition.kcal<10000 && (serving_grams.map{$0.isFinite && $0>0 && $0<=5000} ?? true) }
}
struct MealComponent:Codable,Equatable {
    var name:String;var grams:Double;var low_grams:Double;var high_grams:Double;var per100:Nutrition;var source:String;var reference:String
    var brand:String?=nil;var product:String?=nil;var product_type:String?=nil;var suggested_units:Double?=nil;var online_matches:[NutritionMatch]?=nil;var lookup_status:String?=nil;var selected_match:NutritionMatch?=nil;var unit_count:Double?=nil;var visual_per100:Nutrition?=nil;var visual_source:String?=nil;var visual_reference:String?=nil;var portion_anchor:String?=nil
    var nutrition:Nutrition { if let match=selected_match,match.basis=="serving",let units=unit_count{return match.nutrition.scaled(units)};return per100.scaled(grams/100) }
    var valid:Bool { !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && name.count<=80 && !name.lowercased().contains("gsk_") && [grams,low_grams,high_grams].allSatisfy{$0.isFinite && $0>=1 && $0<=5000} && low_grams<=high_grams && per100.valid && per100.kcal<=1000 && [per100.protein,per100.carbs,per100.fat].allSatisfy{$0<=100} && per100.protein+per100.carbs+per100.fat<=110 && source.count<=80 && reference.count<=250 && !source.lowercased().contains("gsk_") && !reference.lowercased().contains("gsk_") && (online_matches.map{$0.count<=4 && $0.allSatisfy(\.valid)} ?? true) && (selected_match?.valid ?? true) && (unit_count.map{$0.isFinite && $0>0 && $0<=20} ?? true) }
}
// Recalibrate a visually estimated multi-ingredient dish to a measured total.
// The total can be exact to 0.1 g; proportions remain estimates. Do not mix
// manufacturer per-serving labels into this gram-based adjustment.
func calibratedPortions(_ grams:[Double], measured:Double)->[Double]? {
    guard !grams.isEmpty,grams.count<=12,measured.isFinite,(1...5000).contains(measured),
          grams.allSatisfy({$0.isFinite && (1...5000).contains($0)}) else{return nil}
    let units=Int((measured*10).rounded())
    guard units>=grams.count*10 else{return nil}
    let sum=grams.reduce(0,+)
    // Allocate tenths of a gram proportionally, then use largest remainders.
    let raw=grams.map{$0/sum*Double(units)}
    var allocated=raw.map{max(10,Int($0.rounded(.down)))}
    var remaining=units-allocated.reduce(0,+)
    if remaining>0 {
        let rank=raw.indices.sorted{a,b in let ra=raw[a]-Double(allocated[a]),rb=raw[b]-Double(allocated[b]);return ra==rb ? a<b:ra>rb}
        var index=0
        while remaining>0 {allocated[rank[index%rank.count]] += 1;index += 1;remaining -= 1}
    } else if remaining<0 {
        while remaining<0{
            guard let index=allocated.indices.filter({allocated[$0]>10}).max(by:{allocated[$0]<allocated[$1]}) else{return nil}
            allocated[index]-=1;remaining+=1
        }
    }
    return allocated.map{Double($0)/10}
}
struct PhotoMealProposal:Codable,Equatable {
    let items:[MealComponent];let notes:String;let totals:Nutrition
    var valid:Bool { (1...12).contains(items.count) && items.allSatisfy(\.valid) && items.allSatisfy{$0.low_grams<=$0.grams && $0.grams<=$0.high_grams} && notes.count<=500 && !notes.lowercased().contains("gsk_") && totals.valid && items.reduce(0){$0+$1.grams}<=5000 }
}
struct Meal: Codable, Identifiable, Equatable {
    var id = forgeID(); var date = dateKey(); var name = ""; var kcal: Double = 0, protein: Double = 0, carbs: Double = 0, fat: Double = 0
    var grams: Double? = 0; var time: String? = nil; var estimated: Bool? = false; var components:[MealComponent]?=nil
    var nutrition: Nutrition { get { .init(kcal: kcal, protein: protein, carbs: carbs, fat: fat) } set { kcal=newValue.kcal; protein=newValue.protein; carbs=newValue.carbs; fat=newValue.fat } }
}
struct Money: Codable, Identifiable, Equatable { var id = forgeID(); var date = dateKey(); var name = ""; var amount: Double = 0; var category:String?=nil }
struct Goal: Codable, Identifiable, Equatable { var id = forgeID(); var date = dateKey(); var name = ""; var target: Double = 1; var saved: Double = 0 }
struct Weight: Codable, Identifiable, Equatable { var id = forgeID(); var date = dateKey(); var weight: Double = 0 }
struct TrainingSet: Codable, Equatable {
    var exercise: String = ""; var weight: Double = 0; var reps: Double = 0; var timed: Bool? = false; var muscles: [String] = []; var plannedID:String?=nil
    var volume: Double { timed == true ? 0 : weight*reps }
}
struct PlannedExercise: Codable, Identifiable, Equatable {
    var id=forgeID(); var name:String; var asset:String?; var muscles:[String]; var sets:Int=3; var reps:Int=10; var rest:Int=90
    init(id:String=forgeID(),name:String,asset:String?=nil,muscles:[String],sets:Int=3,reps:Int=10,rest:Int=90){self.id=id;self.name=name;self.asset=asset;self.muscles=muscles;self.sets=sets;self.reps=reps;self.rest=rest}
    var valid:Bool { !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && name.count<=120 && !name.lowercased().contains("gsk_") && !muscles.isEmpty && muscles.allSatisfy{ group in SwiftMuscleGroups.contains(group) } && (1...12).contains(sets) && (1...100).contains(reps) && (15...600).contains(rest) && (asset.map{ a in catalogue.contains{$0.asset==a} } ?? true) }
}
struct CustomPlan: Codable, Identifiable, Equatable {
    var id=forgeID();var name:String;var exercises:[PlannedExercise];var valid:Bool { !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && name.count<=50 && !name.lowercased().contains("gsk_") && !planNames.contains(where:{$0.caseInsensitiveCompare(name) == .orderedSame}) && !exercises.isEmpty && exercises.count<=40 && Set(exercises.map(\.id)).count==exercises.count && exercises.allSatisfy(\.valid) }
}
private var SwiftMuscleGroups:[String] { muscles }
func defaultExercises(_ routine:String,sets:Int=3,reps:Int=10)->[PlannedExercise] { (plans[routine] ?? []).map{ index in let c=catalogue[index];return PlannedExercise(id:c.asset,name:c.name,asset:c.asset,muscles:c.active,sets:sets,reps:reps,rest:90) } }
struct Workout: Codable, Identifiable, Equatable {
    var id = forgeID(); var date = dateKey(); var routine: String = "Push"; var sets: [TrainingSet] = []
    var minutes: Double? = 0; var started: Double? = 0; var estimated: Bool? = false; var goalSets: Int? = 0; var goalReps: Int? = 0
    var exerciseSnapshot:[PlannedExercise]?=nil; var restEndsAt:Double?=nil; var selectedExerciseID:String?=nil
    var exercises:[PlannedExercise] { if let snapshot=exerciseSnapshot,!snapshot.isEmpty{return snapshot};return defaultExercises(routine,sets:(goalSets ?? 0)>0 ? (goalSets ?? 3):3,reps:(goalReps ?? 0)>0 ? (goalReps ?? 10):10) }
    var remainingRest:Int { max(0,Int(ceil((restEndsAt ?? 0)-Date().timeIntervalSince1970))) }
    var volume: Double { sets.reduce(0) { $0 + $1.volume } }
}
enum ForgeFocus:String,Codable,CaseIterable,Identifiable {
    case balanced="Tutto", fitness="Palestra", nutrition="Alimentazione", finance="Soldi"
    var id:String { rawValue }
    var symbol:String { switch self {case .balanced:return "square.grid.2x2";case .fitness:return "dumbbell";case .nutrition:return "fork.knife";case .finance:return "eurosign.circle"} }
}
enum ForgeTrainingGoal:String,Codable,CaseIterable,Identifiable {
    case strength="Forza", muscle="Massa muscolare", weightLoss="Dimagrimento", wellbeing="Benessere", other="Nessuno specifico"
    var id:String { rawValue }
}
struct ForgePreferences:Codable,Equatable {
    var focus:ForgeFocus = .balanced
    var trainingGoal:ForgeTrainingGoal = .other
    var preferredPlan:String = "Push"
    var valid:Bool { planNames.contains(preferredPlan) }
}
struct ForgeState: Codable, Equatable {
    var schema = 3; var targets = Nutrition(); var meals: [Meal] = []; var workouts: [Workout] = []; var money: [Money] = []; var ideas: [Goal] = []; var weights: [Weight] = []; var draft: Workout? = nil; var customPlans:[CustomPlan]?=nil; var preferences:ForgePreferences?=nil
    var availablePlans:[String] { planNames+(customPlans ?? []).map(\.name) }
    func planExercises(_ routine:String)->[PlannedExercise] { (customPlans ?? []).first(where:{$0.name==routine})?.exercises ?? defaultExercises(routine) }
    func planFocus(_ routine:String)->Set<String> { Set(planExercises(routine).flatMap(\.muscles)) }
    func totals(_ day: String) -> Nutrition { meals.filter{$0.date == day}.reduce(.zero) { $0 + $1.nutrition } }
    var monthMoney: [Money] { money.filter{$0.date.prefix(7) == dateKey().prefix(7)} }
    var balance: Double { monthMoney.reduce(0) {$0+$1.amount} }
    var allSets: [TrainingSet] { workouts.flatMap(\.sets) }
    var monthChart: [Double] {
        let month = String(dateKey().prefix(7)); let days = Calendar.current.component(.day, from:Date()); var result = [0.0]; var total = 0.0
        for i in 1...max(1,days) { let key = month+String(format:"-%02d",i); total += monthMoney.filter{$0.date==key}.reduce(0){$0+$1.amount}; result.append(total) }; return result
    }
    func validate() throws {
        func validName(_ s: String) -> Bool { !s.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && s.count <= 120 && !s.lowercased().contains("gsk_") }
        func validDate(_ s: String) -> Bool { parseDate(s) != nil && s <= dateKey() }
        func unique<T:Identifiable>(_ a:[T]) -> Bool where T.ID:Hashable { Set(a.map(\.id)).count == a.count }
        func finite(_ n:Double,_ lo:Double,_ hi:Double)->Bool { n.isFinite && n >= lo && n <= hi }
        func workoutOK(_ w:Workout)->Bool { validName(w.routine) && validDate(w.date) && finite(w.minutes ?? 0,0,1e6) && finite(w.started ?? 0,0,1e14) && (0...6).contains(w.goalSets ?? 0) && (0...25).contains(w.goalReps ?? 0) && finite(w.restEndsAt ?? 0,0,1e12) && (w.exerciseSnapshot.map{ es in !es.isEmpty && es.count<=40 && Set(es.map(\.id)).count==es.count && es.allSatisfy(\.valid) } ?? true) && (w.selectedExerciseID.map{id in w.exercises.contains{$0.id==id}} ?? true) && w.sets.allSatisfy{ validName($0.exercise) && finite($0.weight,0,5000) && finite($0.reps,0,86400) && $0.muscles.allSatisfy{ muscles.contains($0) } && ($0.plannedID.map{id in w.exercises.contains{$0.id==id}} ?? true) } }
        guard schema==3, targets.valid, targets.kcal>0, preferences?.valid ?? true,
              unique(meals), unique(money), unique(ideas), unique(weights), unique(workouts),
              meals.allSatisfy({ validName($0.name) && validDate($0.date) && $0.nutrition.valid && finite($0.grams ?? 0,0,5000) && ($0.components.map{ (1...12).contains($0.count) && $0.allSatisfy(\.valid) && $0.reduce(0){$0+$1.grams}<=5000 } ?? true) }),
              money.allSatisfy({ validName($0.name) && validDate($0.date) && finite($0.amount,-1e9,1e9) && ($0.category.map{ moneyCategories.contains($0) } ?? true) }),
              ideas.allSatisfy({ validName($0.name) && validDate($0.date) && finite($0.target,0.01,1e9) && finite($0.saved,0,1e9) }),
              weights.allSatisfy({ validDate($0.date) && finite($0.weight,1,1000) }),
              unique(customPlans ?? []), (customPlans ?? []).count<=50, (customPlans ?? []).allSatisfy(\.valid), Set((customPlans ?? []).map{$0.name.lowercased()}).count==(customPlans ?? []).count, workouts.allSatisfy(workoutOK), draft.map(workoutOK) ?? true, draft.map({ !$0.exercises.isEmpty }) ?? true else { throw ForgeError.invalid }
    }
}
enum ForgeError: LocalizedError { case invalid, archive, unconfigured, unavailable, limit
    var errorDescription: String? { switch self { case .invalid: return "Controlla i valori inseriti."; case .archive: return "Archivio non leggibile. Nessun dato è stato sovrascritto."; case .unconfigured: return "Servizio AI non configurato."; case .unavailable: return "AI non disponibile. Riprova o inserisci i dati manualmente."; case .limit: return "Limite raggiunto. Riprova più tardi." } }
}
let muscles = ["Petto","Schiena","Spalle","Bicipiti","Tricipiti","Addominali","Quadricipiti","Femorali","Glutei","Polpacci"]
struct Exercise: Identifiable { let name:String, asset:String, groups:[Int]; var id:String { asset }; var active:[String] { groups.map{ muscles[$0] } } }
let catalogue: [Exercise] = [
    .init(name:"Panca piana bilanciere",asset:"panca_piana_bilanciere",groups:[0,4,2]),.init(name:"Lat machine",asset:"lat_machine",groups:[1,3]),.init(name:"Shoulder press",asset:"shoulder_press_manubri",groups:[2,4]),.init(name:"Curl manubri",asset:"curl_manubri",groups:[3]),.init(name:"Alzate laterali",asset:"alzate_laterali",groups:[2]),.init(name:"Piegamenti",asset:"piegamenti",groups:[0,4]),.init(name:"Rematore cavo",asset:"rematore_cavo",groups:[1,3]),.init(name:"Curl cavo",asset:"curl_cavo",groups:[3]),.init(name:"Leg press",asset:"leg_press",groups:[6,8]),.init(name:"Leg curl",asset:"leg_curl_seduto",groups:[7]),.init(name:"Goblet squat",asset:"goblet_squat",groups:[6,8]),.init(name:"Leg extension",asset:"leg_extension",groups:[6])]
// Storage identifiers remain stable for migration, backups, history and AI proposals.
let planNames=["Upper","Push","Pull","Legs"]
func routineTitle(_ id:String)->String {
    switch id {
    case "Upper":return "Parte superiore"
    case "Push":return "Petto, spalle e tricipiti"
    case "Pull":return "Schiena e bicipiti"
    case "Legs":return "Gambe"
    default:return id
    }
}
func routineSymbol(_ id:String)->String {
    switch id {
    case "Upper":return "figure.strengthtraining.traditional"
    case "Push":return "dumbbell"
    case "Pull":return "figure.rower"
    case "Legs":return "figure.run"
    default:return "list.bullet.rectangle"
    }
}

let plans=["Upper":[0,1,2,3],"Push":[0,2,4,5],"Pull":[1,6,3,7],"Legs":[8,9,10,11]]
func focus(_ p:String)->Set<String> { Set((plans[p] ?? []).flatMap{catalogue[$0].active}) }
struct Food: Identifiable { let name:String; let value:Nutrition; var id:String{name}; init(_ n:String,_ k:Double,_ p:Double,_ c:Double,_ f:Double){name=n;value=Nutrition(kcal:k,protein:p,carbs:c,fat:f)} }
let foods:[Food] = [.init("Riso cotto",130,2.7,28,0.3),.init("Pollo alla griglia",165,31,0,3.6),.init("Uova",143,13,0.7,9.5),.init("Pasta secca",355,13,72,1.5),.init("Salmone",208,20,0,13),.init("Yogurt greco 0%",59,10,3.6,0.4),.init("Mandorle",579,21,22,50),.init("Avena",379,13,68,6.5),.init("Mela",52,0.3,14,0.2),.init("Banana",89,1.1,23,0.3),.init("Pane",265,9,49,3),.init("Olio di oliva",884,0,0,100),.init("Patate bollite",87,1.9,20,0.1),.init("Lenticchie cotte",116,9,20,0.4),.init("Tonno al naturale",116,26,0,1),.init("Broccoli",34,2.8,7,0.4),.init("Latte intero",61,3.2,4.8,3.3)] + [
    .init("Arancia",47,0.94,11.75,0.12),
    .init("Pera",57,0.36,15.23,0.14),
    .init("Mela verde",58,0.44,13.61,0.19),
    .init("Mela Fuji",63,0.2,15.22,0.18),
    .init("Fragole",32,0.67,7.68,0.3),
    .init("Mirtilli",57,0.74,14.49,0.33),
    .init("Lamponi",52,1.2,11.94,0.65),
    .init("More",43,1.39,9.61,0.49),
    .init("Anguria",30,0.61,7.55,0.15),
    .init("Melone",34,0.84,8.16,0.19),
    .init("Pesca",39,0.91,9.54,0.25),
    .init("Albicocche",48,1.4,11.12,0.39),
    .init("Ciliegie",63,1.06,16.01,0.2),
    .init("Uva",69,0.72,18.1,0.16),
    .init("Kiwi",61,1.14,14.66,0.52),
    .init("Mango",60,0.82,14.98,0.38),
    .init("Ananas",50,0.54,13.12,0.12),
    .init("Avocado",160,2,8.53,14.66),
    .init("Mandarini",53,0.81,13.34,0.31),
    .init("Pompelmo rosa",30,0.55,7.5,0.1),
    .init("Limone",29,1.1,9.32,0.3),
    .init("Prugne",46,0.7,11.42,0.28),
    .init("Fichi",74,0.75,19.18,0.3),
    .init("Datteri Medjool",277,1.81,74.97,0.15),
    .init("Cocco fresco",354,3.33,15.23,33.49),
    .init("Carote crude",41,0.93,9.58,0.24),
    .init("Pomodori",18,0.88,3.89,0.2),
    .init("Zucchine crude",17,1.21,3.11,0.32),
    .init("Zucchine bollite",15,1.14,2.69,0.36),
    .init("Spinaci crudi",23,2.86,3.63,0.39),
    .init("Spinaci cotti",23,2.97,3.75,0.26),
    .init("Broccoli bolliti",35,2.38,7.18,0.41),
    .init("Cavolfiore crudo",25,1.92,4.97,0.28),
    .init("Cavolfiore bollito",23,1.84,4.11,0.45),
    .init("Peperoni rossi",26,0.99,6.03,0.3),
    .init("Peperoni verdi",20,0.86,4.64,0.17),
    .init("Cipolla cruda",40,1.1,9.34,0.1),
    .init("Aglio",149,6.36,33.06,0.5),
    .init("Lattuga romana",17,1.23,3.29,0.3),
    .init("Lattuga iceberg",14,0.9,2.97,0.14),
    .init("Rucola",25,2.58,3.65,0.66),
    .init("Cetrioli",15,0.65,3.63,0.11),
    .init("Melanzane cotte",35,0.83,8.73,0.23),
    .init("Melanzane crude",25,0.98,5.88,0.18),
    .init("Asparagi",20,2.2,3.88,0.12),
    .init("Finocchio",31,1.24,7.3,0.2),
    .init("Sedano",14,0.69,2.97,0.17),
    .init("Funghi champignon",22,3.09,3.26,0.34),
    .init("Cavolo cappuccio",25,1.28,5.8,0.1),
    .init("Cavolo rosso",31,1.43,7.37,0.16),
    .init("Piselli cotti",84,5.36,15.63,0.22),
    .init("Mais cotto",96,3.41,20.98,1.5),
    .init("Patate dolci al forno",90,2.01,20.71,0.15),
    .init("Zucca cotta",20,0.72,4.9,0.07),
    .init("Pomodori in scatola",16,0.79,3.47,0.25),
    .init("Ceci bolliti",164,8.86,27.42,2.59),
    .init("Ceci in scatola",139,7.05,22.53,2.77),
    .init("Fagioli neri cotti",132,8.86,23.71,0.54),
    .init("Fagioli rossi cotti",127,8.67,22.8,0.5),
    .init("Fagioli bianchi cotti",139,9.73,25.09,0.35),
    .init("Lenticchie secche",352,24.63,63.35,1.06),
    .init("Fave bollite",110,7.6,19.65,0.4),
    .init("Edamame",121,11.91,8.91,5.2),
    .init("Tofu compatto",144,17.27,2.78,8.72),
    .init("Tempeh",195,19.91,7.62,11.38),
    .init("Pasta cotta",158,5.8,30.86,0.93),
    .init("Riso bianco secco",365,7.13,79.95,0.66),
    .init("Riso integrale cotto",123,2.74,25.58,0.97),
    .init("Quinoa cotta",120,4.4,21.3,1.92),
    .init("Quinoa secca",368,14.12,64.16,6.07),
    .init("Couscous cotto",112,3.79,23.22,0.16),
    .init("Bulgur cotto",83,3.08,18.58,0.24),
    .init("Orzo perlato cotto",123,2.26,28.22,0.44),
    .init("Grano saraceno cotto",92,3.38,19.94,0.62),
    .init("Fiocchi d’avena secchi",379,13.15,67.7,6.52),
    .init("Porridge in acqua",71,2.54,12,1.52),
    .init("Pane integrale",252,12.45,42.71,3.5),
    .init("Pane di segale",259,8.5,48.3,3.3),
    .init("Pane bianco",290,9,54.5,4),
    .init("Tortilla di mais",218,5.7,44.64,2.85),
    .init("Crackers salati",393,10.5,82.3,1.6),
    .init("Fette biscottate",426,10.1,74.2,9.7),
    .init("Semolino secco",360,12.68,72.83,1.05),
    .init("Farina di frumento",364,10.33,76.31,0.98),
    .init("Pollo petto cotto",165,31.02,0,3.57),
    .init("Pollo coscia cotta",179,24.76,0,8.15),
    .init("Tacchino petto arrosto",127,26.97,0,2.08),
    .init("Manzo macinato 90% cotto",204,25.21,0,10.68),
    .init("Manzo macinato 90% crudo",176,20,0,10),
    .init("Maiale filetto arrosto",143,26.17,0,3.51),
    .init("Prosciutto cotto",164,16.6,3.63,8.8),
    .init("Uovo sodo",155,12.58,1.12,10.61),
    .init("Albume crudo",52,10.9,0.73,0.17),
    .init("Tuorlo crudo",322,15.86,3.59,26.54),
    .init("Salmone selvaggio cotto",182,25.44,0,8.13),
    .init("Salmone allevato cotto",206,22.1,0,12.35),
    .init("Tonno in olio sgocciolato",198,29.13,0,8.21),
    .init("Merluzzo cotto",105,22.83,0,0.86),
    .init("Sardine in scatola",208,24.62,0,11.45),
    .init("Sgombro cotto",262,23.85,0,17.81),
    .init("Gamberi cotti",99,23.98,0.2,0.28),
    .init("Calamari crudi",92,15.58,3.08,1.38),
    .init("Cozze cotte",172,23.8,7.39,4.48),
    .init("Trota cotta",168,23.8,0,7.38),
    .init("Latte scremato",34,3.37,4.96,0.08),
    .init("Latte 2%",50,3.3,4.8,1.98),
    .init("Yogurt greco 2% naturale",73,9.95,3.94,1.92),
    .init("Yogurt greco intero",97,9,3.98,5),
    .init("Yogurt naturale intero",61,3.47,4.66,3.25),
    .init("Mozzarella intera",299,22.17,2.4,22.14),
    .init("Mozzarella parzialmente scremata",254,24.26,2.77,15.92),
    .init("Parmigiano duro (tipo parmesan)",392,35.75,3.22,25),
    .init("Ricotta vaccina intera",150,7.54,7.27,10.18),
    .init("Fiocchi di latte 2%",81,10.45,4.76,2.27),
    .init("Feta",265,14.21,3.88,21.49),
    .init("Cheddar",410,24.25,2.13,33.82),
    .init("Burro",717,0.85,0.06,81.11),
    .init("Panna da montare",340,2.84,2.84,36.08),
    .init("Noci",654,15.23,13.71,65.21),
    .init("Nocciole",628,14.95,16.7,60.75),
    .init("Pistacchi",560,20.16,27.17,45.32),
    .init("Anacardi",553,18.22,30.19,43.85),
    .init("Arachidi tostate",587,24.35,21.26,49.66),
    .init("Burro di arachidi",598,22.21,22.31,51.36),
    .init("Semi di chia",486,16.54,42.12,30.74),
    .init("Semi di lino",534,18.29,28.88,42.16),
    .init("Semi di girasole",584,20.78,20,51.46),
    .init("Semi di zucca",559,30.23,10.71,49.05),
    .init("Sesamo",573,17.73,23.45,49.67),
    .init("Tahina",595,17,21.19,53.76),
    .init("Cioccolato fondente 70–85%",598,7.79,45.9,42.63),
    .init("Miele",304,0.3,82.4,0),
    .init("Marmellata",278,0.37,68.86,0.07),
    .init("Zucchero",387,0,99.98,0),
    .init("Cacao amaro",228,19.6,57.9,13.7),
    .init("Olio di cocco",892,0,0,99.06),
    .init("Olio di girasole",884,0,0,100),
    .init("Succo d’arancia",45,0.7,10.4,0.2),
    .init("Caffè senza zucchero",1,0.12,0,0.02),
    .init("Tè senza zucchero",1,0,0.3,0),
    .init("Acqua",0,0,0,0)
]

// Schema 3 is shared by the previous 67–69 versions. Schema 1 migration is explicitly field-limited to exclude legacy credentials.
func decodeArchive(_ data:Data)throws->ForgeState {
    guard data.count < 50_000_000, let root=try JSONSerialization.jsonObject(with:data) as? [String:Any] else { throw ForgeError.invalid }
    let raw=(root["state"] as? [String:Any]) ?? root
    if raw["schema"] as? Int == 3 {
        let clean=raw.filter { ["schema","targets","meals","workouts","money","ideas","weights","draft","customPlans","preferences"].contains($0.key) }
        let state=try JSONDecoder().decode(ForgeState.self,from:JSONSerialization.data(withJSONObject:clean));try state.validate();return state
    }
    guard raw["schema"] as? Int == 1, let t=raw["targets"] as? [String:Any] else { throw ForgeError.invalid }
    var legacy=ForgeState(); legacy.targets=try JSONDecoder().decode(Nutrition.self,from:JSONSerialization.data(withJSONObject:t))
    var days=(raw["archive"] as? [[String:Any]] ?? []); if let day=raw["date"] as? String { days.append(["date":day,"meals":raw["meals"] ?? []]) }
    for d in days { guard let dt=d["date"] as? String, let rows=d["meals"] as? [[String:Any]] else { throw ForgeError.invalid };for m in rows { var clean=m.filter{["name","kcal","protein","carbs","fat","time","grams","estimated"].contains($0.key)};clean["id"]=forgeID();clean["date"]=dt;legacy.meals.append(try JSONDecoder().decode(Meal.self,from:JSONSerialization.data(withJSONObject:clean))) } }
    for w in raw["workoutArchive"] as? [[String:Any]] ?? [] { let dt=String(((w["localDate"] as? String) ?? (w["savedAt"] as? String) ?? "").prefix(10)); let sets=(w["setsLogged"] as? [[String:Any]] ?? []).map { row -> [String:Any] in var v=row.filter{["exercise","weight","reps","timed","muscles"].contains($0.key)};v["weight"]=v["weight"] ?? 0;v["muscles"]=(v["muscles"] as? [String] ?? []).filter{muscles.contains($0)}; return v };let clean:[String:Any]=["id":forgeID(),"date":dt,"routine":w["routine"] ?? w["name"] ?? "Sessione","sets":sets,"minutes":w["minutes"] ?? 0];legacy.workouts.append(try JSONDecoder().decode(Workout.self,from:JSONSerialization.data(withJSONObject:clean))) }
    for w in raw["weights"] as? [[String:Any]] ?? [] { let clean:[String:Any]=["id":forgeID(),"date":w["date"] ?? "","weight":w["weight"] ?? 0];legacy.weights.append(try JSONDecoder().decode(Weight.self,from:JSONSerialization.data(withJSONObject:clean))) }
    try legacy.validate();return legacy
}

// Native and core test use the same validated atomic archive writer.
struct ForgeArchive {
    let folder:URL
    var current:URL { folder.appendingPathComponent("obsidian-v3.json") }
    var legacy:URL { folder.appendingPathComponent("state.json") }
    func save(_ value:ForgeState)throws {
        try value.validate();try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let bytes=try JSONEncoder().encode(value)
        #if os(iOS)
        try bytes.write(to:current,options:[.atomic,.completeFileProtection])
        #else
        try bytes.write(to:current,options:[.atomic])
        #endif
    }
    func load()throws->ForgeState {
        let fm=FileManager.default
        if fm.fileExists(atPath:current.path){return try decodeArchive(Data(contentsOf:current))}
        if fm.fileExists(atPath:legacy.path){let value=try decodeArchive(Data(contentsOf:legacy));try save(value);return value}
        return ForgeState()
    }
}

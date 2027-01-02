import Foundation

let moneyCategories=["Alimentari","Trasporti","Palestra","Casa","Scuola","Svago","Shopping","Tecnologia","Abbonamenti","Lavoro","Altro"]
struct MonthSummary {
    let key:String;let movements:[Money];let days:Int
    var income:Double { movements.filter{$0.amount>0}.reduce(0){$0+$1.amount} }
    var expense:Double { -movements.filter{$0.amount<0}.reduce(0){$0+$1.amount} }
    var net:Double { income-expense }
    var chart:[Double] { var value=0.0; return [0]+(1...max(1,days)).map{i in let date=key+String(format:"-%02d",i);value += movements.filter{$0.date==date}.reduce(0){$0+$1.amount};return value} }
    var expenseByCategory:[CategoryAmount] {
        let groups=Dictionary(grouping:movements.filter{$0.amount<0}){$0.category ?? "Altro"}
        return groups.map{CategoryAmount(name:$0.key,value: -$0.value.reduce(0){$0+$1.amount})}.sorted{$0.value==$1.value ? $0.name<$1.name:$0.value>$1.value}
    }
}
struct CategoryAmount:Identifiable,Equatable {let name:String;let value:Double;var id:String{name}}
func monthKey(_ date:Date)->String{String(dateKey(date).prefix(7))}
func monthLabel(_ date:Date)->String{let f=DateFormatter();f.locale=Locale(identifier:"it_IT");f.dateFormat="MMMM yyyy";return f.string(from:date).capitalized}
func startOfMonth(_ date:Date)->Date{let cal=Calendar(identifier:.gregorian);return cal.dateInterval(of:.month,for:date)?.start ?? date}
func monthSummary(_ data:ForgeState,date:Date=Date(),now:Date=Date())->MonthSummary{
    let cal=Calendar(identifier:.gregorian);let key=monthKey(date);let days=key==monthKey(now) ? cal.component(.day,from:now):(cal.range(of:.day,in:.month,for:date)?.count ?? 31)
    return .init(key:key,movements:data.money.filter{$0.date.hasPrefix(key+"-")},days:days)
}
struct NutritionDay:Identifiable { let key:String;let meals:[Meal];var id:String{key};var total:Nutrition{meals.reduce(.zero){$0+$1.nutrition}} }
func nutritionDays(_ data:ForgeState,query:String="")->[NutritionDay] {
    let trimmed=query.trimmingCharacters(in:.whitespacesAndNewlines)
    let records=data.meals.filter{trimmed.isEmpty || $0.name.localizedCaseInsensitiveContains(trimmed) || ($0.components ?? []).contains{$0.name.localizedCaseInsensitiveContains(trimmed)}}
    let grouped=Dictionary(grouping:records,by:\.date)
    return grouped.keys.sorted(by:>).map{k in .init(key:k,meals:(grouped[k] ?? []).sorted{($0.time ?? "")>($1.time ?? "")})}
}
func nutritionWeek(_ data:ForgeState,ending date:Date=Date())->[NutritionDay] {
    let cal=Calendar(identifier:.gregorian);return (0..<7).reversed().compactMap{cal.date(byAdding:.day,value: -$0,to:date)}.map{d in let k=dateKey(d);return NutritionDay(key:k,meals:data.meals.filter{$0.date==k})}
}
func recentMeals(_ data:ForgeState,limit:Int=6)->[Meal] {
    var seen=Set<String>();return Array(data.meals.sorted{($0.date+($0.time ?? ""))>($1.date+($1.time ?? ""))}.filter{ m in let key=m.name.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"it_IT"));return seen.insert(key).inserted }.prefix(max(0,limit)))
}
func repeatMeal(_ meal:Meal,day:String,time:Date=Date())->Meal { var m=meal;m.id=forgeID();m.date=day;let f=DateFormatter();f.dateFormat="HH:mm";m.time=f.string(from:time);return m }

extension Workout {
    func completed(_ exercise:PlannedExercise)->Int {
        let matches=exercises.filter{$0.name==exercise.name}
        // Previous app versions had no slot ID. Assign legacy sets by name only if the exercise is unambiguous.
        return sets.filter{ s in s.plannedID==exercise.id || (s.plannedID==nil && matches.count==1 && s.exercise==exercise.name) }.count
    }
    var totalReps: Double { sets.filter{$0.timed != true}.reduce(0){$0+$1.reps} }
    // Preserve the planned slot and every completed set; changing equipment does not rewrite history.
    func alternatives(for exercise:PlannedExercise)->[PlannedExercise] {
        let options:[String:[String]]=[
            "panca_piana_bilanciere":["piegamenti","panca_manubri"],
            "lat_machine":["rematore_cavo","rematore_manubrio"],
            "shoulder_press_manubri":["shoulder_press_macchina","pike_pushup"],
            "shoulder_press_macchina":["shoulder_press_manubri","pike_pushup"],
            "curl_manubri":["curl_cavo","curl_bilanciere"],
            "alzate_laterali":["alzate_cavo","alzate_laterali_elastico"],
            "piegamenti":["panca_piana_bilanciere","panca_manubri"],
            "rematore_cavo":["rematore_manubrio","lat_machine"],
            "curl_cavo":["curl_manubri","curl_bilanciere"],
            "leg_press":["goblet_squat","squat_corpo_libero"],
            "leg_curl_seduto":["stacco_rumeno_manubri","leg_curl_sdraiato"],
            "goblet_squat":["leg_press","squat_corpo_libero"],
            "leg_extension":["goblet_squat","step_up"],
            "squat_corpo_libero":["goblet_squat","leg_press"],
            "panca_manubri":["panca_piana_bilanciere","piegamenti"],
            "rematore_manubrio":["rematore_cavo","lat_machine"],
            "stacco_rumeno_manubri":["leg_curl_seduto","leg_curl_sdraiato"]]
        let supplemental:[String:(String,[String])]=[
            "panca_manubri":("Panca con manubri",["Petto","Tricipiti","Spalle"]),
            "rematore_manubrio":("Rematore con manubrio",["Schiena","Bicipiti"]),
            "shoulder_press_macchina":("Shoulder press macchina",["Spalle","Tricipiti"]),
            "pike_pushup":("Piegamenti a V",["Spalle","Tricipiti"]),
            "curl_bilanciere":("Curl con bilanciere",["Bicipiti"]),
            "alzate_cavo":("Alzate laterali al cavo",["Spalle"]),
            "alzate_laterali_elastico":("Alzate laterali con elastico",["Spalle"]),
            "squat_corpo_libero":("Squat a corpo libero",["Quadricipiti","Glutei"]),
            "stacco_rumeno_manubri":("Stacco rumeno con manubri",["Femorali","Glutei"]),
            "leg_curl_sdraiato":("Leg curl sdraiato",["Femorali"]),
            "step_up":("Step-up",["Quadricipiti","Glutei"])]
        let originalKey=exercise.asset ?? supplemental.first(where:{$0.value.0==exercise.name})?.key ?? ""
        let keys=options[originalKey] ?? catalogue.filter{$0.name != exercise.name && $0.active.first==exercise.muscles.first}.map(\.asset)
        return keys.compactMap{key in
            if let c=catalogue.first(where:{$0.asset==key}){return PlannedExercise(id:key,name:c.name,asset:c.asset,muscles:c.active,sets:exercise.sets,reps:exercise.reps,rest:exercise.rest)}
            if let c=supplemental[key]{return PlannedExercise(id:key,name:c.0,muscles:c.1,sets:exercise.sets,reps:exercise.reps,rest:exercise.rest)}
            return nil
        }.filter{$0.name != exercise.name}
    }
    func substituting(_ id:String,with alternative:PlannedExercise)->Workout? {
        guard let index=exercises.firstIndex(where:{$0.id==id}) else{return nil}
        let old=exercises[index]
        guard alternatives(for:old).contains(where:{$0.name==alternative.name && $0.asset==alternative.asset && $0.muscles==alternative.muscles}) else{return nil}
        var next=self, snapshot=exercises, replacement=alternative
        replacement.id=old.id;replacement.sets=old.sets;replacement.reps=old.reps;replacement.rest=old.rest
        guard replacement.valid else{return nil}
        if exercises.filter({$0.name==old.name}).count==1{for i in next.sets.indices where next.sets[i].plannedID==nil && next.sets[i].exercise==old.name{next.sets[i].plannedID=id}}
        snapshot[index]=replacement;next.exerciseSnapshot=snapshot;next.selectedExerciseID=id
        return next
    }
    var plannedTotal:Int {exercises.reduce(0){$0+$1.sets}}
    var plannedCompleted:Int {exercises.reduce(0){$0+min($1.sets,completed($1))}}
    var nextIncomplete:PlannedExercise? {exercises.first{completed($0)<$0.sets}}
    var activeExercise:PlannedExercise? {exercises.first{$0.id==selectedExerciseID} ?? nextIncomplete ?? exercises.first}
}
struct BestSet:Equatable {let weight:Double;let reps:Double;var volume:Double{weight*reps}}
func personalBest(_ sets:[TrainingSet],exercise:String)->BestSet? {
    sets.filter{$0.exercise==exercise && $0.timed != true}.max{a,b in a.weight==b.weight ? a.reps<b.reps:a.weight<b.weight}.map{BestSet(weight:$0.weight,reps:$0.reps)}
}
func isNewBest(_ current:TrainingSet,previous:[TrainingSet])->Bool { guard current.timed != true,current.reps>0 else{return false};guard let best=personalBest(previous,exercise:current.exercise) else{return false};return current.weight>best.weight || (current.weight==best.weight && current.reps>best.reps) }

// Display-only decimation preserves extrema, time order, and endpoints. All totals and PRs use full history.
func graphSample(_ values:[Double],limit:Int=160)->[(index:Int,value:Double)] {
    let bound=max(4,limit);guard values.count>bound else{return values.enumerated().map{($0.offset,$0.element)}}
    let buckets=max(1,(bound-2)/2),inside=values.count-2;var out:[(index:Int,value:Double)]=[(0,values[0])]
    for bucket in 0..<buckets {
        let lo=1+bucket*inside/buckets,hi=1+(bucket+1)*inside/buckets
        if lo>=hi{continue};var low=lo,high=lo;for i in lo..<hi{if values[i]<values[low]{low=i};if values[i]>values[high]{high=i}}
        for i in [low,high].sorted() where out.last?.index != i {out.append((i,values[i]))}
    };out.append((values.count-1,values[values.count-1]));return out
}

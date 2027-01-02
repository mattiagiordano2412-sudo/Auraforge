import Foundation
@main struct B81Checks {
 static func main() throws {
    var w=Workout(routine:"Upper")
    let before=w.exercises[0]
    w.sets=[TrainingSet(exercise:before.name,weight:10,reps:10,muscles:before.muscles,plannedID:before.id)]
    precondition(w.totalReps==10 && w.volume==100 && w.plannedCompleted==1)
    let options=w.alternatives(for:before)
    precondition(options.contains{$0.name=="Piegamenti"})
    let x=w.substituting(before.id,with:options[0])!
    precondition(x.sets==w.sets && x.exercises[0].id==before.id && x.plannedCompleted==1 && x.plannedTotal==w.plannedTotal && x.activeExercise?.name==options[0].name)
    var legacy=w;legacy.sets[0].plannedID=nil
    let migrated=legacy.substituting(before.id,with:options[0])!
    precondition(migrated.sets[0].plannedID==before.id && migrated.plannedCompleted==1)
    var data=ForgeState();data.draft=x;try data.validate()
    let encoded=try JSONEncoder().encode(data);let new=try JSONDecoder().decode(ForgeState.self,from:encoded);precondition(new==data)
    for r in planNames{let q=Workout(routine:r);for e in q.exercises{let alts=q.alternatives(for:e);precondition(!alts.isEmpty);for alt in alts{precondition(q.substituting(e.id,with:alt) != nil)}}}
    precondition(!KitchenAppliance.valid([]))
    let selected=KitchenAppliance.toggling(.oven,in:[.stove]);precondition(selected==[.stove,.oven] && KitchenAppliance.valid(selected))
    let noCook=KitchenAppliance.toggling(.none,in:selected);precondition(noCook==[.none] && KitchenAppliance.valid(noCook))
    precondition(KitchenAppliance.toggling(.microwave,in:noCook)==[.microwave])
    precondition(!KitchenAppliance.valid([.none,.stove]))
    print("B81: repetitions, equipment swaps, historical sets, archive round-trip, appliance selection OK")
 }
}
